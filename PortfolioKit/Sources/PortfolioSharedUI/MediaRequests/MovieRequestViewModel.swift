import Foundation
import Observation
import PortfolioShared
import PortfolioSharedSeerrClient

/// A movie, a show or a collection of movies beyond the server that Seerr suggested (`MovieRequests`), at
/// full screen as any item's card is, and below it, its page (`page`), as an item's page is below its
/// card. The card's actions are
/// Request in place of Play and the others, then Information, and a failed request is told in an alert;
/// its page has its cast and crew, movies like it beyond the server, what it's about and its facts, all
/// from Seerr, and nothing from the server, which doesn't have it.
///
/// Request asks at once for someone with nothing to choose. For someone Seerr lets choose its 4K version,
/// or its server, quality profile and root folder, it opens a panel of choices first
/// (`requestOptions`), which it asks Seerr for as it's made, once per profile, so the panel opens at
/// once. A show's always opens, for its seasons, which its page lists with where asking for each has got
/// to (`MediaDetailViewModel.requestSeasons`). A collection's always opens too, for its movies, which its
/// page lists (`MediaDetailViewModel.collectionItems`), and asks for those picked, one request apiece
/// (`MovieRequests.request(_:options:)` for a collection's movies), telling what Seerr didn't take in
/// the same alert as a movie's failure.
///
/// One is made for the card each time the card comes to full screen, and its page asks Seerr afresh, so
/// it shows where a request has got to since, wherever it was made. Its loads and requests belong to it,
/// not to the view's task, which SwiftUI can cancel.
@MainActor
@Observable
public final class MovieRequestViewModel: Identifiable {
    /// The movie's card, grown to full screen out of its poster or platter, which shows its details from
    /// Seerr once it says.
    public let card: MediaCardViewModel
    /// Its page, the card at its top: its cast and crew from Seerr's credits, with TMDb's pictures;
    /// Seerr's suggestions like it that aren't on the server, as Related; what it's about, with Rotten
    /// Tomatoes' score where Seerr finds one; and its facts, such as its release, studios, languages and
    /// budget.
    public let page: MediaDetailViewModel
    /// Whether Request is on its way to Seerr, or finding out what there is to choose first.
    public private(set) var isRequesting = false
    /// Request's panel of choices, while it's open.
    public private(set) var requestOptions: MovieRequestOptionsViewModel?
    /// Why requesting failed, in Seerr's words, for an alert (`failureTitle`) until it's dismissed
    /// (`dismissFailure()`): nothing beside Request says it.
    public private(set) var failure: String?
    /// The alert's title where it isn't the usual (`failureTitle`): for a collection, how many of its
    /// movies Seerr didn't take.
    private var failureHeading: String?

    @ObservationIgnored private let requests: MovieRequests
    @ObservationIgnored private let serverName: String
    @ObservationIgnored private let followInterval: Duration
    @ObservationIgnored private var requesting: Task<Void, Never>?
    /// Asking Seerr where asking for it has got to, over and over while it's on its way.
    @ObservationIgnored private var following: Task<Void, Never>?
    /// What the profile may choose as they request it, once Seerr has said: nil wrapped where it couldn't,
    /// and Request then asks at once.
    @ObservationIgnored private(set) var knownOffer: MovieRequestOffer??

    /// - Parameters:
    ///   - card: the movie's card, come to full screen.
    ///   - serverName: the server it would be added to, for what it says.
    ///   - userDataUpdates: where the profile got to in what they've played here, for the cards of a
    ///     collection's movies on the server.
    ///   - followInterval: how often it asks Seerr where asking for it has got to, while it's on its way.
    init(
        card: MediaCardViewModel,
        requests: MovieRequests,
        serverName: String,
        userDataUpdates: UserDataUpdates? = nil,
        followInterval: Duration = MovieRequestViewModel.followInterval
    ) {
        self.requests = requests
        self.serverName = serverName
        self.followInterval = followInterval
        self.card = card
        page = card.item.kind == .boxSet ? requests.collectionPage(for: card, userDataUpdates: userDataUpdates) : MediaDetailViewModel(
            card: card,
            // Seerr's details say where asking for it has got to as well, which `requests.updates` takes on.
            loadDetails: { [requests] in
                if card.item.kind == .series {
                    let found = try await requests.show(card.item)
                    card.item = found.item
                    return found.details
                }
                let found = try await requests.movie(card.item)
                card.item = found.item
                var details = found.details
                // The collection it's in, as its page names it, unless it's left out as adult content:
                // where asking for its movies has got to, so its poster says where asking for the
                // collection has.
                if let collection = details.collection {
                    if requests.hides(collection) {
                        details.collection = nil
                    } else {
                        Task { _ = try? await requests.collection(collection) }
                    }
                }
                return details
            },
            loadSimilar: { [requests] in await requests.suggestions(like: card.item, limit: MovieRequestViewModel.relatedCount) },
            images: requests.images,
            requestUpdates: requests.updates,
            describe: { SeerrFailure.message(for: $0, activity: card.item.kind == .series ? "finding this show" : "finding this movie") }
        )
        follow()
        findOffer()
    }

    isolated deinit {
        following?.cancel()
    }

    /// Asks Seerr where asking for it has got to every `followInterval` while that's on its way (waiting
    /// for approval, approved or downloading), so the ring on Request moves as it downloads, and every
    /// poster of it follows (`requests.updates`). It's the view model's own, held weakly, so it ends once
    /// the page has gone; meanwhile it asks nothing while there's nothing to follow, such as before it's
    /// requested.
    private func follow() {
        following = Task { [weak self, requests, followInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: followInterval)
                guard let self, !Task.isCancelled else { return }
                guard self.isUnderway else { continue }
                try? await requests.refreshRequestStatus(of: self.card.item)
            }
        }
    }

    /// Asks Seerr what the profile may choose as they request it, as the page opens, so Request opens its
    /// panel at once. Seerr's answer is kept for the profile (`MovieRequests.requestOffer()`), so another
    /// page asks nothing.
    private func findOffer() {
        Task { [weak self, requests, isShow] in
            let offer = isShow ? await requests.showRequestOffer() : await requests.requestOffer()
            if let self, self.knownOffer == nil { self.knownOffer = .some(offer) }
        }
    }

    /// Where asking for it has got to, as Seerr last said: as the row it was suggested in had it, then as
    /// its page and a request made here find. Nil until Seerr has said.
    public var status: MediaRequest.Status? {
        requests.updates.status(for: card.item)
    }

    /// Asks Seerr to add it to the server, as the profile, unless it can't be asked for now, or for
    /// someone with anything to choose, opens the panel of choices first (`requestOptions`). Every card of
    /// it shows it's asked for once it is.
    public func request() {
        // A show's seasons, or a collection's movies, are on their way with its page: Request waits for
        // them, saying "Requesting…".
        if isShow || isCollection, page.details == nil, page.failure == nil, !isRequesting, requestOptions == nil {
            isRequesting = true
            requesting = Task { [weak self] in
                await self?.page.load()
                guard let self, !Task.isCancelled else { return }
                self.isRequesting = false
                self.requesting = nil
                self.request()
            }
            return
        }
        guard canRequest, requestOptions == nil else {
            // Seerr couldn't say where asking for it has got to, or a show's seasons or a collection's
            // movies, so there's nothing it can ask: says why.
            let isUnknown = status == nil || (isShow || isCollection) && page.details == nil
            if isUnknown, !isRequesting, requestOptions == nil, let reason = page.failure { failure = reason }
            return
        }
        failure = nil
        failureHeading = nil
        // Asked as the page opened, so it's usually known.
        if case .some(let offer) = knownOffer {
            openChoicesOrAsk(offer)
            return
        }
        isRequesting = true
        requesting = Task { [weak self, requests, isShow] in
            let offer = isShow ? await requests.showRequestOffer() : await requests.requestOffer()
            guard let self, !Task.isCancelled else { return }
            self.knownOffer = .some(offer)
            self.isRequesting = false
            self.requesting = nil
            self.openChoicesOrAsk(offer)
        }
    }

    /// Opens the panel of choices for someone with any, else asks at once. A show's always opens, for
    /// its seasons, and a collection's, for its movies.
    private func openChoicesOrAsk(_ offer: MovieRequestOffer?) {
        if isCollection {
            // Known once Request can ask.
            guard let movies = movieChoices else { return }
            requestOptions = MovieRequestOptionsViewModel(
                offer: offer ?? Self.movieOfferWithoutChoices,
                movies: movies,
                onRequest: { [weak self] options, movies in self?.ask(for: movies, with: options) },
                onClose: { [weak self] in self?.requestOptions = nil }
            )
            return
        }
        if isShow {
            requestOptions = MovieRequestOptionsViewModel(
                offer: offer ?? Self.showOfferWithoutChoices,
                seasons: seasonChoices,
                isAnime: requests.isAnime(card.item),
                onRequest: { [weak self] options in self?.ask(with: options) },
                onClose: { [weak self] in self?.requestOptions = nil }
            )
            return
        }
        guard let offer, offer.offersChoices else {
            ask(with: nil)
            return
        }
        requestOptions = MovieRequestOptionsViewModel(
            offer: offer,
            onRequest: { [weak self] options in self?.ask(with: options) },
            onClose: { [weak self] in self?.requestOptions = nil }
        )
    }

    /// Asks with `options`, what's chosen in the panel, which closes.
    private func ask(with options: MovieRequestOptions?) {
        requestOptions = nil
        isRequesting = true
        requesting = Task { [weak self] in
            await self?.send(options)
            self?.isRequesting = false
            self?.requesting = nil
        }
    }

    /// Asks for a collection's `movies`, those picked in the panel, which closes, with `options`, telling
    /// what Seerr didn't take in the alert.
    private func ask(for movies: [MediaItem], with options: MovieRequestOptions) {
        requestOptions = nil
        isRequesting = true
        requesting = Task { [weak self, requests] in
            let outcome = await requests.request(movies, options: options)
            guard let self else { return }
            if outcome.hasFailures, !Task.isCancelled {
                failureHeading = outcome.failureTitle
                failure = outcome.failureMessage
            }
            isRequesting = false
            requesting = nil
        }
    }

    private func send(_ options: MovieRequestOptions?) async {
        do {
            if isShow {
                _ = try await requests.requestShow(card.item, options: options ?? MovieRequestOptions())
            } else {
                _ = try await requests.request(card.item, options: options)
            }
        } catch SeerrError.alreadyRequested {
            // Asked for elsewhere meanwhile: shows where that's got to.
            if isShow {
                try? await requests.refreshShowRequestStatus(of: card.item)
            } else if let found = try? await requests.movie(card.item) {
                card.item = found.item
            }
        } catch is CancellationError {
        } catch {
            failure = SeerrFailure.message(for: error, activity: "requesting it")
        }
    }

    /// Whether it can be asked for: Seerr has said it isn't on its way, and isn't being asked already. A
    /// show can, once its page knows its seasons, while any of them can still be asked for, in a version
    /// the profile may ask for; a collection, once its page knows its movies, while any can.
    public var canRequest: Bool {
        guard !isRequesting else { return false }
        if isShow { return status != nil && seasonsLeft == true }
        if isCollection { return status != nil && moviesLeft == true }
        return status == .notRequested || status == .declined
    }

    /// What Request says and draws, and whether it can be selected. Its platter in a row says the same,
    /// but for a show, whose platter doesn't know its seasons.
    public var actions: MovieRequestActions {
        MovieRequestActions(
            status: shownStatus,
            kind: card.item.kind,
            serverName: serverName,
            isRequesting: isRequesting,
            canRequestMore: isShow ? seasonsLeft : isCollection ? moviesLeft : nil
        )
    }

    // MARK: Collections

    /// Whether it's a collection of movies, whose movies are asked for.
    private var isCollection: Bool {
        card.item.kind == .boxSet
    }

    /// A collection's movies, with where asking for each has got to, for its panel: nil until its page
    /// knows them. Adult content is left out while the profile hides it, as on its page.
    private var movieChoices: MovieRequestOptionsViewModel.Movies? {
        guard let movies = requests.updates.movies(ofCollection: card.item.id).map({ requests.withoutAdultContent($0) }) else { return nil }
        let statuses = Dictionary(movies.compactMap { movie in requests.updates.status(for: movie).map { (movie.id, $0) } }) { first, _ in first }
        return MovieRequestOptionsViewModel.Movies(all: movies, statuses: statuses)
    }

    /// Whether any of a collection's movies can still be asked for: nil until its page knows them.
    var moviesLeft: Bool? {
        guard isCollection else { return nil }
        return requests.requestableMovies(of: card.item).map { !$0.isEmpty }
    }

    // MARK: Shows

    /// Whether it's a show, whose seasons are asked for.
    private var isShow: Bool {
        card.item.kind == .series
    }

    /// Where asking for each of a show's seasons has got to, as Seerr last said.
    public var seasonStatuses: MediaRequest.SeasonStatuses? {
        isShow ? requests.updates.seasons(for: card.item) : nil
    }

    /// A show's seasons, with where asking for each has got to, for its panel.
    private var seasonChoices: MovieRequestOptionsViewModel.Seasons {
        MovieRequestOptionsViewModel.Seasons(all: page.details?.seasons ?? [], statuses: seasonStatuses ?? MediaRequest.SeasonStatuses())
    }

    /// Whether any of a show's seasons can still be asked for, in the standard version or, where the
    /// profile may ask for it, the 4K one: nil until its page knows its seasons.
    var seasonsLeft: Bool? {
        guard isShow, let seasons = page.details?.seasons, !seasons.isEmpty else { return nil }
        let offer = knownOffer.flatMap { $0 } ?? Self.showOfferWithoutChoices
        let choices = MovieRequestOptionsViewModel.Seasons(all: seasons, statuses: seasonStatuses ?? MediaRequest.SeasonStatuses())
        return !MovieRequestOptionsViewModel.seasonsOpen(in: choices, offer: offer, is4K: false).isEmpty
            || offer.offers4K && !MovieRequestOptionsViewModel.seasonsOpen(in: choices, offer: offer, is4K: true).isEmpty
    }

    /// Whether asking for it is on its way, for its page to follow: for a show, asking for it as a whole,
    /// or for any of its seasons, as a show some of which is there stays so while more is asked for.
    private var isUnderway: Bool {
        if status?.isUnderway == true { return true }
        if isCollection {
            let movies = requests.updates.movies(ofCollection: card.item.id) ?? []
            return movies.contains { requests.updates.status(for: $0)?.isUnderway == true }
        }
        guard let seasons = seasonStatuses else { return false }
        return (Array(seasons.standard.values) + Array(seasons.fourK.values)).contains(where: \.isUnderway)
    }

    /// Where asking for it has got to, as Request says it: for a show some of which is there with nothing
    /// left to ask for, where asking for the rest has got to while that's on its way.
    private var shownStatus: MediaRequest.Status? {
        guard isShow, status == .partiallyAvailable, seasonsLeft == false, let seasons = seasonStatuses else { return status }
        let underway = (Array(seasons.standard.values) + Array(seasons.fourK.values)).filter(\.isUnderway)
        return underway.first { if case .downloading = $0 { true } else { false } }
            ?? underway.first { $0 == .approved }
            ?? underway.first
            ?? status
    }

    /// What a show's panel offers where Seerr couldn't say what the profile may choose: its seasons alone.
    static let showOfferWithoutChoices = MovieRequestOffer(permissions: [], servers: [], isForShows: true)
    /// What a collection's panel offers where Seerr couldn't say, or the profile may choose nothing: its
    /// movies alone.
    static let movieOfferWithoutChoices = MovieRequestOffer(permissions: [], servers: [])

    /// The alert's title for why requesting failed (`failure`): "Couldn't Request" it, or for a
    /// collection, "Couldn't Request 2 of 5 Movies".
    public var failureTitle: String {
        failureHeading ?? String(localized: "Couldn't Request \(card.item.name)")
    }

    /// The alert saying why requesting failed has been dismissed.
    public func dismissFailure() {
        failure = nil
        failureHeading = nil
    }

    /// What Request says: what it does, or where asking has got to, in the words its posters use.
    public var requestTitle: String {
        actions.title
    }

    /// What Request draws beside its title (`MovieRequestActions.indicator`). Nil once it's on the
    /// server, when Request shows `requestSymbol`.
    public var requestIndicator: MediaRequestIndicator? {
        actions.indicator
    }

    /// Request's symbol once there's no `requestIndicator`: it's on the server.
    public var requestSymbol: String {
        actions.symbol
    }

    /// How many movies like it its page lists as Related, as many as an item's page lists from the
    /// server.
    static let relatedCount = 16

    /// How often its page asks Seerr where asking for it has got to while that's on its way: often
    /// enough for a download's ring to move. Seerr reads Radarr's queue about once a minute.
    public static let followInterval = Duration.seconds(10)
}
