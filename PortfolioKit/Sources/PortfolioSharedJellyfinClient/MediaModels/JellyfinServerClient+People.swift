import Foundation
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// What `person`'s server knows of who they are, from their own item: their biography, and when and
    /// where they were born, and when they died.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func details(of person: Person, session: UserSession) async throws -> PersonDetails {
        let dto = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItem(itemID: person.id, userID: session.user.id)).value
        }
        return PersonDetails(dto)
    }

    /// The Movie Database's ID for the person the server knows by `name`, from their own item
    /// (`/Persons/{name}`, which names them exactly, as Jellyfin's recommendations name a director or an
    /// actor): for a request service such as Seerr, which knows people by it. Nil if the server knows no
    /// one by that name, or no TMDb ID for them.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func personTMDbID(named name: String, session: UserSession) async throws -> Int? {
        var request = Paths.getPerson(name: name, userID: session.user.id)
        // The SDK puts the name in the path as it is, and its client encodes the path again on the way
        // ("Denis%2520Villeneuve"), so the whole address goes in place of the path, the name encoded once.
        request.url = session.server.url.appending(components: "Persons", name)
        do {
            let person = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
            }
            return tmdbProviderID(in: person.providerIDs)
        } catch JellyfinError.serverError(statusCode: 404) {
            return nil
        }
    }

    /// Every movie on the user's server that `person` is credited on, newest first (`newestFirst(_:)`):
    /// all of them, asked `pageSize` at a time, and only those the user can see.
    ///
    /// - Throws: as `details(of:session:)`.
    public func movies(featuring person: Person, session: UserSession, pageSize: Int = 100) async throws -> [MediaItem] {
        let movies = try await everyPage(of: cardParameters(.movie, featuring: person, session: session), pageSize: pageSize, session: session)
        return Self.newestFirst(movies.compactMap(MediaItem.init))
    }

    /// Every show on the user's server that `person` is in, newest first (`newestFirst(_:)`), each once:
    /// those they're credited on as a whole, and those they're credited on only for some episodes, such
    /// as a guest role, found through those episodes. Jellyfin credits someone on a show as a whole only
    /// for its main cast and crew, so a guest is found only that way. All of them, asked `pageSize` at a
    /// time, and only those the user can see.
    ///
    /// - Throws: as `details(of:session:)`.
    public func shows(featuring person: Person, session: UserSession, pageSize: Int = 100) async throws -> [MediaItem] {
        // Only which show each episode is in.
        var episodeParameters = creditParameters(.episode, featuring: person, session: session)
        episodeParameters.enableImages = false
        episodeParameters.enableUserData = false
        async let creditedShows = everyPage(of: cardParameters(.series, featuring: person, session: session), pageSize: pageSize, session: session)
        async let appearances = everyPage(of: episodeParameters, pageSize: pageSize, session: session)
        let credited = try await creditedShows
        var listed = Set(credited.compactMap(\.id))
        var others: [String] = []
        for episode in try await appearances {
            guard let show = episode.seriesID, listed.insert(show).inserted else { continue }
            others.append(show)
        }
        let found = try await credited + shows(withIDs: others, session: session)
        return Self.newestFirst(found.compactMap(MediaItem.init))
    }

    /// `items` newest first, by when each came out, a show by when it first aired: its premiere date, or
    /// else the start of its production year, those with neither last, and those that came out together
    /// by name.
    static func newestFirst(_ items: [MediaItem]) -> [MediaItem] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func released(_ item: MediaItem) -> Date? {
            item.premiereDate ?? item.productionYear.flatMap { calendar.date(from: DateComponents(year: $0)) }
        }
        return items.map { (item: $0, released: released($0)) }
            .sorted { first, second in
                switch (first.released, second.released) {
                case let (one?, other?) where one != other: one > other
                case (.some, nil): true
                case (nil, .some): false
                default: first.item.name.localizedStandardCompare(second.item.name) == .orderedAscending
                }
            }
            .map(\.item)
    }

    /// How many shows are asked for by their identifiers at once, which go in the request's address.
    static let showsAskedTogether = 50

    /// The items of `type` that `person` is credited on, among what the user can see, in a stable order,
    /// so nothing moves from one page to another.
    private func creditParameters(_ type: BaseItemKind, featuring person: Person, session: UserSession) -> Paths.GetItemsParameters {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.personIDs = [person.id]
        parameters.includeItemTypes = [type]
        parameters.isRecursive = true
        parameters.sortBy = [.sortName]
        parameters.sortOrder = [.ascending]
        return parameters
    }

    /// As `creditParameters(_:featuring:session:)`, with what cards show.
    private func cardParameters(_ type: BaseItemKind, featuring person: Person, session: UserSession) -> Paths.GetItemsParameters {
        var parameters = creditParameters(type, featuring: person, session: session)
        parameters.fields = Self.cardFields
        parameters.enableImages = true
        parameters.imageTypeLimit = 1
        parameters.enableImageTypes = Self.cardImageTypes
        parameters.enableUserData = true
        return parameters
    }

    /// Everything `parameters` ask `/Items` for, `pageSize` at a time, one page after another until
    /// there are as many as the server says it has, each item once.
    private func everyPage(of parameters: Paths.GetItemsParameters, pageSize: Int, session: UserSession) async throws -> [BaseItemDto] {
        var parameters = parameters
        parameters.limit = pageSize
        parameters.enableTotalRecordCount = true
        var found: [BaseItemDto] = []
        var seen: Set<String> = []
        var received = 0
        while true {
            parameters.startIndex = received
            let page = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken)
                    .send(Paths.getItems(parameters: parameters)).value
            }
            let items = page.items ?? []
            received += items.count
            for item in items where item.id.map({ seen.insert($0).inserted }) == true {
                found.append(item)
            }
            // A server that doesn't say how many it has is done once a page comes back short.
            let total = page.totalRecordCount ?? (items.count < pageSize ? received : .max)
            guard !items.isEmpty, received < total else { return found }
        }
    }

    /// The shows with `ids` the user can see, as cards show them, `showsAskedTogether` at a time.
    private func shows(withIDs ids: [String], session: UserSession) async throws -> [BaseItemDto] {
        var found: [BaseItemDto] = []
        for start in stride(from: 0, to: ids.count, by: Self.showsAskedTogether) {
            var parameters = Paths.GetItemsParameters()
            parameters.userID = session.user.id
            parameters.ids = Array(ids[start..<min(ids.count, start + Self.showsAskedTogether)])
            parameters.fields = Self.cardFields
            parameters.enableImages = true
            parameters.imageTypeLimit = 1
            parameters.enableImageTypes = Self.cardImageTypes
            parameters.enableUserData = true
            let result = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken)
                    .send(Paths.getItems(parameters: parameters)).value
            }
            found += result.items ?? []
        }
        return found
    }
}
