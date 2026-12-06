import Foundation
import Observation
import PortfolioShared
import PortfolioSharedSeerrClient

/// A movie beyond the server that Seerr suggested (`MovieRequests`), at full screen as any item's card
/// is, and below it, its page (`page`), as an item's page is below its card. The card's actions are
/// Request in place of Play and the others, then Information, and a failed request is told in an alert;
/// its page has its cast and crew, movies like it beyond the server, what it's about and its facts, all
/// from Seerr, and nothing from the server, which doesn't have it.
///
/// Request asks at once for someone with nothing to choose. For someone Seerr lets choose its 4K version,
/// or its server, quality profile and root folder, it opens a panel of choices first
/// (`requestOptions`), which it asks Seerr for as it's made, once per profile, so the panel opens at
/// once.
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
    ///   - followInterval: how often it asks Seerr where asking for it has got to, while it's on its way.
    init(card: MediaCardViewModel, requests: MovieRequests, serverName: String, followInterval: Duration = MovieRequestViewModel.followInterval) {
        self.requests = requests
        self.serverName = serverName
        self.followInterval = followInterval
        self.card = card
        page = MediaDetailViewModel(
            card: card,
            // Seerr's details say where asking for it has got to as well, which `requests.updates` takes on.
            loadDetails: { [requests] in
                let found = try await requests.movie(card.item)
                card.item = found.item
                return found.details
            },
            loadSimilar: { [requests] in await requests.suggestions(like: card.item, limit: MovieRequestViewModel.relatedCount) },
            images: requests.images,
            requestUpdates: requests.updates,
            describe: { SeerrFailure.message(for: $0, activity: "finding this movie") }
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
                guard self.status?.isUnderway == true else { continue }
                try? await requests.refreshRequestStatus(of: self.card.item)
            }
        }
    }

    /// Asks Seerr what the profile may choose as they request it, as the page opens, so Request opens its
    /// panel at once. Seerr's answer is kept for the profile (`MovieRequests.requestOffer()`), so another
    /// page asks nothing.
    private func findOffer() {
        Task { [weak self, requests] in
            let offer = await requests.requestOffer()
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
        guard canRequest, requestOptions == nil else {
            // Seerr couldn't say where asking for it has got to, so there's nothing it can ask: says why.
            if status == nil, !isRequesting, requestOptions == nil, let reason = page.failure { failure = reason }
            return
        }
        failure = nil
        // Asked as the page opened, so it's usually known.
        if case .some(let offer) = knownOffer {
            openChoicesOrAsk(offer)
            return
        }
        isRequesting = true
        requesting = Task { [weak self, requests] in
            let offer = await requests.requestOffer()
            guard let self, !Task.isCancelled else { return }
            self.knownOffer = .some(offer)
            self.isRequesting = false
            self.requesting = nil
            self.openChoicesOrAsk(offer)
        }
    }

    /// Opens the panel of choices for someone with any, else asks at once.
    private func openChoicesOrAsk(_ offer: MovieRequestOffer?) {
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

    private func send(_ options: MovieRequestOptions?) async {
        do {
            _ = try await requests.request(card.item, options: options)
        } catch SeerrError.alreadyRequested {
            // Asked for elsewhere meanwhile: shows where that's got to.
            if let found = try? await requests.movie(card.item) { card.item = found.item }
        } catch is CancellationError {
        } catch {
            failure = SeerrFailure.message(for: error, activity: "requesting it")
        }
    }

    /// Whether it can be asked for: Seerr has said it isn't on its way, and isn't being asked already.
    public var canRequest: Bool {
        !isRequesting && (status == .notRequested || status == .declined)
    }

    /// What Request says and draws, and whether it can be selected. Its platter in a row says the same.
    public var actions: MovieRequestActions {
        MovieRequestActions(status: status, kind: card.item.kind, serverName: serverName, isRequesting: isRequesting)
    }

    /// The alert's title for why requesting failed (`failure`).
    public var failureTitle: String {
        String(localized: "Couldn't Request \(card.item.name)")
    }

    /// The alert saying why requesting failed has been dismissed.
    public func dismissFailure() {
        failure = nil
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
