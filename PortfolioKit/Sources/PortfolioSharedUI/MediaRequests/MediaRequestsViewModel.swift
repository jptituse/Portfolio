import CoreGraphics
import Foundation
import Observation
import PortfolioShared
import SwiftUI

/// The Requests section, for a profile who runs Seerr: everyone's requests, newest first, filtered as
/// Seerr's own Requests page filters them (Pending to start, then Approved, Declined and All), each a
/// poster with what it asks for, who asked and when, whose card can approve or decline it
/// (`MediaRequestReviewViewModel`). Approving or declining one changes it in place, and once its card
/// closes, one that has left the filter showing, as an approved one leaves Pending, goes from it.
///
/// It's listed in the sidebar (`isListed`) only while the profile can manage requests: Seerr connected
/// for their server, signed in, on for them, and an admin there or allowed to manage requests. From
/// `start()`, it follows signing in and out, Seerr being turned on and off, and connecting and
/// disconnecting it, asking Seerr afresh for each sign-in; and again each time the section shows, as
/// someone who runs Seerr can change what the profile may do.
///
/// The list follows focus on the filters once it rests on one, or at once on Select, and loads a page at
/// a time as it's scrolled. Each filter's first page loads again as it's chosen, each time the section
/// shows and as the app comes back from the background, what's showing staying until it has; meanwhile,
/// a card open over the list keeps it as it is (`holdsRequests`).
@MainActor
@Observable
public final class MediaRequestsViewModel {
    /// Whether the sidebar lists the section: whether the profile can manage requests, as far as known.
    public private(set) var isListed = false
    public let filters = MediaRequestFilter.allCases
    /// The filter chosen last: the one showing, or the one about to once it has loaded.
    public private(set) var chosenFilter = MediaRequestFilter.pending
    /// The filter whose requests are showing.
    public private(set) var shownFilter = MediaRequestFilter.pending
    /// Why the requests couldn't be loaded.
    public private(set) var failure: String?
    /// The card open over the list, to approve or decline its request, while one is.
    public private(set) var review: MediaRequestReviewViewModel?

    /// Each filter's requests loaded so far, and where its next page starts.
    private var loaded: [MediaRequestFilter: LoadedRequests] = [:]

    @ObservationIgnored private let service: MediaRequestService
    @ObservationIgnored private let serverName: String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let settleDelay: Duration
    /// Following the profile's sign-in, from `start()`.
    @ObservationIgnored private var following: Task<Void, Never>?
    /// The sign-in last followed.
    @ObservationIgnored private var signIn: String?
    /// Asking whether the profile can manage requests.
    @ObservationIgnored private var checking: Task<Void, Never>?
    /// Each filter's first page while it loads.
    @ObservationIgnored private var firstPageLoads: [MediaRequestFilter: Task<Void, Never>] = [:]
    /// The next page while it loads, numbered so one that's been replaced doesn't clear its replacement.
    @ObservationIgnored private var nextPageLoad: (number: Int, task: Task<Void, Never>)?
    @ObservationIgnored private var loadNumber = 0
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var cards: [MediaRequest.ID: MediaCardViewModel] = [:]
    /// The sizes artwork is fetched at, in pixels: a poster in the list, the screen, and a full-screen
    /// card's logo.
    @ObservationIgnored private var artworkSizes: (poster: CGSize, screen: CGSize, logo: CGSize)?
    @ObservationIgnored private var backgroundReturn = BackgroundReturn()
    /// Whether the list stays as it is for now: while a card is open over it, which shrinks back onto its
    /// poster. A first page loaded meanwhile waits, and shows once the list is free.
    @ObservationIgnored public var holdsRequests = false {
        didSet {
            guard !holdsRequests else { return }
            let held = heldFirstPages
            heldFirstPages = [:]
            for (filter, firstPage) in held { take(firstPage, for: filter) }
        }
    }
    @ObservationIgnored private var heldFirstPages: [MediaRequestFilter: LoadedRequests] = [:]

    private struct LoadedRequests: Equatable {
        var requests: [MediaRequest]
        var next: Int?
    }

    /// Where focus goes once a card has closed and its request has left the filter showing: the poster
    /// that took its place, or the one before it at the end, else the filters.
    public enum Landing: Hashable {
        case request(MediaRequest.ID)
        case filters
    }

    /// - Parameter serverName: the server what's asked for would be added to, for what cards say.
    init(
        service: MediaRequestService,
        serverName: String,
        now: @escaping () -> Date = { .now },
        pageSize: Int = 20,
        settleDelay: Duration = .milliseconds(100)
    ) {
        self.service = service
        self.serverName = serverName
        self.now = now
        self.pageSize = pageSize
        self.settleDelay = settleDelay
    }

    isolated deinit {
        following?.cancel()
        checking?.cancel()
    }

    // MARK: Whether it's listed

    /// Follows the profile's sign-in from now on, asking whether they can manage requests for each. It
    /// starts once; asking again does nothing.
    public func start() {
        guard following == nil else { return }
        let signIns = Observations { @MainActor [service] in
            service.signIn()
        }
        following = Task { [weak self] in
            for await signIn in signIns {
                guard let self else { return }
                signInChanged(to: signIn)
            }
        }
    }

    /// Without a sign-in, it's unlisted at once; with a new one, it stays as it was until Seerr says,
    /// since signing in again, as happens once Seerr lets a sign-in go, changes nothing.
    private func signInChanged(to signIn: String?) {
        guard signIn != self.signIn else { return }
        self.signIn = signIn
        guard signIn != nil else {
            checking?.cancel()
            checking = nil
            isListed = false
            return
        }
        checkPermission()
    }

    /// Asks whether the profile can manage requests, unless that's being asked already. If Seerr can't
    /// say, it stays as it was.
    private func checkPermission() {
        guard checking == nil, service.signIn() != nil else { return }
        checking = Task { [weak self] in
            guard let self else { return }
            let canManage = try? await service.canManageRequests()
            checking = nil
            guard let canManage, service.signIn() != nil, canManage != isListed else { return }
            isListed = canManage
        }
    }

    // MARK: Loading

    /// Loads the chosen filter's first page, and asks again whether the profile can manage requests, each
    /// time the section shows. Returns once the page has loaded or failed.
    public func load() async {
        checkPermission()
        await loadFirstPage(of: chosenFilter).value
    }

    /// The app's scene went to `phase`. Back from the background, the section loads again if it's
    /// showing, and returns once it has. A section that isn't showing loads as it's next shown.
    public func scenePhaseChanged(to phase: ScenePhase, isShowing: Bool) async {
        guard backgroundReturn.phaseChanged(to: phase), isShowing else { return }
        await load()
    }

    /// Focus moved to a filter: the list follows once focus rests there.
    public func filterFocused(_ filter: MediaRequestFilter) {
        settling?.cancel()
        settling = Task { [settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            choose(filter)
        }
    }

    /// A filter was selected: it's chosen at once, without waiting for focus to rest.
    public func filterSelected(_ filter: MediaRequestFilter) {
        settling?.cancel()
        choose(filter)
    }

    /// A request came on screen. Nearing the end of what's loaded, the next page loads.
    public func requestAppeared(_ request: MediaRequest) {
        let filter = shownFilter
        guard nextPageLoad == nil,
            let current = loaded[filter], let next = current.next,
            let index = current.requests.firstIndex(where: { $0.id == request.id }),
            index >= current.requests.count - Self.prefetchDistance else {
            return
        }
        let count = current.requests.count
        loadNumber += 1
        let number = loadNumber
        let task = Task {
            defer { if nextPageLoad?.number == number { nextPageLoad = nil } }
            guard let page = try? await service.requests(filter.status, next, pageSize),
                // Unless the filter has started over meanwhile.
                var updated = loaded[filter], updated.requests.count == count else {
                return
            }
            let known = Set(updated.requests.map(\.id))
            updated.requests += page.requests.filter { !known.contains($0.id) }
            updated.next = page.next
            loaded[filter] = updated
        }
        nextPageLoad = (number, task)
    }

    private func choose(_ filter: MediaRequestFilter) {
        guard filter != chosenFilter else { return }
        chosenFilter = filter
        nextPageLoad?.task.cancel()
        nextPageLoad = nil
        if loaded[filter] != nil { show(filter) }
        // Its first page loads again either way, for what's changed since, such as a request approved
        // in another filter.
        _ = loadFirstPage(of: filter)
    }

    private func show(_ filter: MediaRequestFilter) {
        shownFilter = filter
        failure = nil
    }

    private func loadFirstPage(of filter: MediaRequestFilter) -> Task<Void, Never> {
        if let load = firstPageLoads[filter] { return load }
        let load = Task {
            await performFirstPageLoad(of: filter)
            firstPageLoads[filter] = nil
        }
        firstPageLoads[filter] = load
        return load
    }

    private func performFirstPageLoad(of filter: MediaRequestFilter) async {
        do {
            let page = try await service.requests(filter.status, 0, pageSize)
            let fresh = LoadedRequests(requests: page.requests, next: page.next)
            if holdsRequests, loaded[filter] != nil {
                heldFirstPages[filter] = fresh
            } else {
                heldFirstPages[filter] = nil
                take(fresh, for: filter)
            }
            if filter == chosenFilter { show(filter) }
        } catch is CancellationError {
        } catch {
            // A filter already loaded keeps what it has.
            guard filter == chosenFilter, loaded[filter] == nil else { return }
            shownFilter = filter
            failure = SeerrFailure.message(for: error, activity: "loading requests")
        }
    }

    /// Takes a filter's first page, loaded again. The same requests as before, perhaps changed, are
    /// brought up to date in place, keeping the pages loaded after it; anything else starts the filter
    /// over from that page.
    private func take(_ firstPage: LoadedRequests, for filter: MediaRequestFilter) {
        if var updated = loaded[filter], !firstPage.requests.isEmpty, firstPage.next != nil,
            updated.requests.prefix(firstPage.requests.count).map(\.id) == firstPage.requests.map(\.id) {
            updated.requests.replaceSubrange(0..<firstPage.requests.count, with: firstPage.requests)
            if updated != loaded[filter] { loaded[filter] = updated }
        } else if loaded[filter] != firstPage {
            loaded[filter] = firstPage
        }
        for request in firstPage.requests {
            if let card = cards[request.id], card.item != request.cardItem { card.item = request.cardItem }
        }
    }

    // MARK: What it shows

    /// The requests of the filter showing, as far as they've loaded.
    public var requests: [MediaRequest] {
        loaded[shownFilter]?.requests ?? []
    }

    /// Whether it's waiting for its first requests, with nothing to show yet.
    public var isLoading: Bool {
        loaded[shownFilter] == nil && failure == nil
    }

    /// Why there are no requests showing, if there aren't.
    public var message: String? {
        if let failure { return failure }
        guard let shown = loaded[shownFilter], shown.requests.isEmpty else { return nil }
        return switch shownFilter {
        case .pending: String(localized: "No requests are waiting for approval.")
        case .approved: String(localized: "No requests have been approved.")
        case .declined: String(localized: "No requests have been declined.")
        case .all: String(localized: "No one has requested anything yet.")
        }
    }

    /// What a request asks for, by name, under its poster.
    public func title(of request: MediaRequest) -> String {
        request.title
    }

    /// The seasons asked for and whether it's for 4K, under its title: "Seasons 1–2 · 4K".
    public func askedFor(in request: MediaRequest) -> String? {
        request.askedForLabel
    }

    /// Who asked and when: "Alex · 3 days ago".
    public func requester(of request: MediaRequest) -> String? {
        request.requesterLabel(now: now())
    }

    /// Where a request has got to, where the filter showing doesn't say already: in All, and once one
    /// has been approved or declined here, until it leaves its filter.
    public func status(of request: MediaRequest) -> String? {
        shownFilter.status == request.status ? nil : request.statusName
    }

    // MARK: Cards

    /// Sets the sizes artwork is fetched at: a poster as the list draws it, and the screen, where a
    /// card's backdrop goes, in points, at `scale`; a card's logo at the size its details draw it.
    public func setArtworkSizes(poster: CGSize, screen: CGSize, scale: CGFloat) {
        artworkSizes = (
            RemoteImageViewModel.requestSize(for: poster, scale: scale),
            RemoteImageViewModel.requestSize(for: screen, scale: scale),
            RemoteImageViewModel.requestSize(for: MediaCardView.Metrics.detailsLogoSize, scale: scale)
        )
        cards.values.forEach(setArtworkSizes)
    }

    /// A request's poster in the list: only its artwork, since its request indicator would mark every
    /// one (`marksRequestStatus`). Getting focus, it finds the logo of what's asked for on
    /// TMDb (`MediaRequestUpdates`), which the card that grows out of it then shows from its first frame.
    public func card(for request: MediaRequest) -> MediaCardViewModel {
        if let card = cards[request.id] { return card }
        let card = MediaCardViewModel(item: request.cardItem, images: service.images, requestUpdates: service.updates)
        card.marksRequestStatus = false
        setArtworkSizes(of: card)
        cards[request.id] = card
        return card
    }

    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        card.posterArtworkSize = artworkSizes.poster
        card.landscapeArtworkSize = artworkSizes.screen
    }

    /// A poster got focus: its card loads its backdrop and draws it, unseen, under its poster, so it's
    /// there for the card that grows out of it to cross-fade into. Only the focused one's is kept.
    public func posterFocused(_ request: MediaRequest) {
        let focused = card(for: request)
        for card in cards.values where card.isWarm && card !== focused {
            card.isWarm = false
        }
        if !focused.isWarm { focused.isWarm = true }
    }

    /// Opens the card of `request`, to approve or decline it, asking where it has got to as it does.
    /// What becomes of it changes it here too. The list stays as it is while it's open.
    public func openReview(of request: MediaRequest) -> MediaRequestReviewViewModel {
        let review = MediaRequestReviewViewModel(request: request, service: service, serverName: serverName, now: now) { [weak self] decided in
            self?.changed(decided)
        }
        if let artworkSizes { review.setArtworkSizes(poster: artworkSizes.poster, screen: artworkSizes.screen, logo: artworkSizes.logo) }
        self.review = review
        holdsRequests = true
        review.refresh()
        return review
    }

    /// A request approved or declined, here or elsewhere, changes in place wherever it's listed.
    private func changed(_ request: MediaRequest) {
        for (filter, list) in loaded {
            guard let index = list.requests.firstIndex(where: { $0.id == request.id }), list.requests[index] != request else { continue }
            loaded[filter]?.requests[index] = request
        }
    }

    /// The card open has closed, back onto its poster, and the list is free again. If its request has
    /// left the filter showing, such as one approved in Pending, it goes from it, and focus goes to the
    /// poster that took its place (`Landing`); otherwise nil, and focus stays.
    public func reviewClosed() -> Landing? {
        let closed = review?.request.id
        review = nil
        defer { holdsRequests = false }
        let filter = shownFilter
        guard let closed, var list = loaded[filter], let index = list.requests.firstIndex(where: { $0.id == closed }),
            !filter.includes(list.requests[index].status) else {
            return nil
        }
        list.requests.remove(at: index)
        // Seerr lists one fewer for the filter now, so its next page starts one sooner. Declined ones are
        // found among all of them, which haven't changed.
        if filter != .declined, let next = list.next { list.next = max(0, next - 1) }
        loaded[filter] = list
        cards[closed] = nil
        if list.requests.indices.contains(index) { return .request(list.requests[index].id) }
        return list.requests.last.map { .request($0.id) } ?? .filters
    }

    /// How close to the end of what's loaded a request comes on screen before the next page loads.
    static let prefetchDistance = 6
}
