import CoreGraphics
import Foundation
import Observation
import PortfolioShared

/// A person's page, as the TV app's: who they are, then what they're in on their server, a row of their
/// movies and a row of their shows, each left out while it's empty.
///
/// Their name and picture show at once, from whoever opened the page. What the server knows of them and
/// what they're in are asked for together as the page is built, and each shows as it comes. The loads
/// belong to the page, not to the view's task, which SwiftUI can cancel.
///
/// A filmography can run long, so a row draws only its first posters, and always `postersDrawnAhead`
/// past the furthest one focus has reached (`isDrawn(_:in:)`), as Home's rows do: the rest are space of
/// their size, and their artwork isn't asked for until they're drawn.
@MainActor
@Observable
public final class PersonDetailViewModel: Identifiable {
    /// Who the page is about, as whoever opened it knew them.
    public let person: Person
    public let id = UUID()

    /// What the server knows of who they are, once it has said.
    public private(set) var details: PersonDetails?
    /// Cards of their movies and their shows, newest first, once the server has said which.
    public private(set) var movies: [MediaCardViewModel] = []
    public private(set) var shows: [MediaCardViewModel] = []
    /// Whether the server has answered for both their movies and their shows, either way.
    public private(set) var hasLoadedCredits = false
    /// Why what they're in couldn't all be loaded, if it couldn't.
    public private(set) var failure: String?
    /// How many of each row's posters are drawn, from its start.
    private var drawnPosterCounts: [Row: Int] = [:]

    @ObservationIgnored private let loadDetails: @MainActor () async throws -> PersonDetails
    @ObservationIgnored private let loadMovies: @MainActor () async throws -> [MediaItem]
    @ObservationIgnored private let loadShows: @MainActor () async throws -> [MediaItem]
    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The sizes posters' artwork is fetched at, in pixels: as the rows draw them, and their full-screen
    /// cards' landscape art and logos.
    @ObservationIgnored private var artworkSizes: (poster: CGSize, screen: CGSize, logo: CGSize)?

    /// - Parameters:
    ///   - person: who it's about.
    ///   - loadDetails: finds what's known of who they are, such as by asking their server.
    ///   - loadMovies: finds the movies they're in, newest first.
    ///   - loadShows: finds the shows they're in, newest first.
    ///   - images: where their picture and the posters' artwork are.
    ///   - userDataUpdates: where the user got to in what they've played here, for the cards.
    public init(
        person: Person,
        loadDetails: @escaping @MainActor () async throws -> PersonDetails,
        loadMovies: @escaping @MainActor () async throws -> [MediaItem],
        loadShows: @escaping @MainActor () async throws -> [MediaItem],
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil
    ) {
        self.person = person
        self.loadDetails = loadDetails
        self.loadMovies = loadMovies
        self.loadShows = loadShows
        self.images = images
        self.userDataUpdates = userDataUpdates
    }

    /// Asks for who they are and what they're in together, once, showing each as it comes.
    public func load() async {
        if loading == nil {
            loading = Task { [weak self, loadDetails, loadMovies, loadShows] in
                await withTaskGroup(of: Answer.self) { group in
                    group.addTask { .details(await Self.attempt(loadDetails)) }
                    group.addTask { .movies(await Self.attempt(loadMovies)) }
                    group.addTask { .shows(await Self.attempt(loadShows)) }
                    for await answer in group {
                        self?.show(answer)
                    }
                }
            }
        }
        await loading?.value
    }

    /// Shows `answer` as it comes.
    private func show(_ answer: Answer) {
        switch answer {
        case .details(let found):
            details = try? found.get()
        case .movies(let found):
            movies = cards(for: found)
            creditsAnswered += 1
        case .shows(let found):
            shows = cards(for: found)
            creditsAnswered += 1
        }
        if creditsAnswered == 2 { hasLoadedCredits = true }
    }

    /// How many of their movies and their shows the server has answered for.
    @ObservationIgnored private var creditsAnswered = 0

    /// One of the answers the page waits for.
    private enum Answer: Sendable {
        case details(Result<PersonDetails, any Error>)
        case movies(Result<[MediaItem], any Error>)
        case shows(Result<[MediaItem], any Error>)
    }

    private static func attempt<Value>(_ load: @MainActor () async throws -> Value) async -> Result<Value, any Error> {
        do {
            return .success(try await load())
        } catch {
            return .failure(error)
        }
    }

    /// The cards of what was found, or none if it couldn't be, which the page then says.
    private func cards(for found: Result<[MediaItem], any Error>) -> [MediaCardViewModel] {
        switch found {
        case .success(let items):
            let cards = items.map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates) }
            cards.forEach(setArtworkSizes)
            return cards
        case .failure:
            failure = String(localized: "Couldn't load everything \(person.name) is in.")
            return []
        }
    }

    // MARK: Who they are

    public var name: String { person.name }

    /// Where their picture is, covering `pixelSize`, or nil without one.
    public func pictureURL(pixelSize: CGSize) -> URL? {
        images?.url(for: person, pixelSize: pixelSize)
    }

    public var biography: String? { details?.biography }

    /// When and where they were born, and when they died, as the page's header and its panel list them:
    /// "Born" and "February 14, 1931, in Brest, France". Days, which the server gives as midnight UTC,
    /// are formatted in UTC.
    public var facts: [MediaDetailViewModel.Fact] {
        guard let details else { return [] }
        let day = Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)
        var facts: [MediaDetailViewModel.Fact] = []
        let birthday = details.birthDate?.formatted(day)
        let birthplace = details.birthplace.map { String(localized: "in \($0)") }
        let born = [birthday, birthplace].compactMap(\.self).joined(separator: ", ")
        if !born.isEmpty { facts.append(MediaDetailViewModel.Fact(label: String(localized: "Born"), value: born)) }
        if let died = details.deathDate?.formatted(day) {
            facts.append(MediaDetailViewModel.Fact(label: String(localized: "Died"), value: died))
        }
        return facts
    }

    /// Their facts on one line, under their name in the biography's panel: "Born February 14, 1931, in
    /// Brest, France · Died September 3, 2019".
    public var factsLine: String? {
        let facts = facts
        return facts.isEmpty ? nil : facts.map { "\($0.label) \($0.value)" }.joined(separator: " · ")
    }

    // MARK: What they're in

    /// A row of what they're in.
    public enum Row: Hashable, Sendable {
        case movies
        case shows
    }

    /// The rows with anything in them: their movies, then their shows.
    public var rows: [Row] {
        [Row.movies, .shows].filter { !cards(in: $0).isEmpty }
    }

    public func cards(in row: Row) -> [MediaCardViewModel] {
        switch row {
        case .movies: movies
        case .shows: shows
        }
    }

    /// The row `item`'s poster is in.
    public func row(of item: MediaItem.ID) -> Row? {
        [Row.movies, .shows].first { row in cards(in: row).contains { $0.item.id == item } }
    }

    public func title(of row: Row) -> String {
        switch row {
        case .movies: String(localized: "Movies")
        case .shows: String(localized: "TV Shows")
        }
    }

    /// What the page says below who they are, if anything: that what they're in couldn't all be loaded,
    /// or that there's nothing with them on the server.
    public var message: String? {
        if let failure { return failure }
        guard hasLoadedCredits, movies.isEmpty, shows.isEmpty else { return nil }
        return String(localized: "\(person.name) isn't in anything on this server.")
    }

    /// How many posters a row draws past the furthest one focus has reached, and from its start: more than
    /// fit on the screen beside it, as Home's rows do, so it never shows one that isn't drawn.
    public static let postersDrawnAhead = 8

    /// Whether the poster at `index` in `row` is drawn, rather than space of its size.
    public func isDrawn(_ index: Int, in row: Row) -> Bool {
        index < drawnPosterCounts[row, default: Self.postersDrawnAhead]
    }

    /// A poster got focus: its row draws `postersDrawnAhead` past it, before it can scroll them into
    /// view, and its card loads its landscape art and draws it, unseen, under its poster, so it's there
    /// to cross-fade into as the card grows to full screen. Only the focused card's is kept, so one
    /// screen-sized image is in memory.
    public func posterFocused(_ item: MediaItem.ID) {
        if let row = row(of: item), let index = cards(in: row).firstIndex(where: { $0.item.id == item }) {
            let count = index + 1 + Self.postersDrawnAhead
            if count > drawnPosterCounts[row, default: Self.postersDrawnAhead] { drawnPosterCounts[row] = count }
        }
        for card in movies + shows {
            let isFocused = card.item.id == item
            if card.isWarm != isFocused { card.isWarm = isFocused }
        }
    }

    /// Sets the sizes, in points, posters are drawn at in the rows, and their full-screen cards' landscape
    /// art (the screen) and logos at, on a `scale` screen.
    public func setArtworkSizes(poster: CGSize, screen: CGSize, logo: CGSize, scale: CGFloat) {
        artworkSizes = (
            RemoteImageViewModel.requestSize(for: poster, scale: scale),
            RemoteImageViewModel.requestSize(for: screen, scale: scale),
            RemoteImageViewModel.requestSize(for: logo, scale: scale)
        )
        (movies + shows).forEach(setArtworkSizes)
    }

    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        // Only what changed, so a card isn't drawn again for nothing.
        if card.posterArtworkSize != artworkSizes.poster { card.posterArtworkSize = artworkSizes.poster }
        if card.landscapeArtworkSize != artworkSizes.screen { card.landscapeArtworkSize = artworkSizes.screen }
        if card.logoArtworkSize != artworkSizes.logo { card.logoArtworkSize = artworkSizes.logo }
    }
}
