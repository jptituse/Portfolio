import CoreGraphics
import Foundation
import Observation
import PortfolioShared
import PortfolioSharedSeerrClient

/// One request, open to be approved or declined, as a full-screen card shows an item: what it asks for,
/// with Approve and Decline in place of Play and the other actions, and below it, the page a title
/// beyond the server has (`page`), from Seerr, with the same Approve and Decline at its top. Its details
/// have a part of their own saying who asked and when, what for, and the quality profile and a show's
/// language it gets once approved (`MediaDetailInfoViewModel.requestLines`), the owner's ask. Approve opens
/// a panel of where it goes, its server, quality profile, root folder and a show's language profile, as
/// Seerr's own window does for a manager approving one (`approveOptions`, the owner's ask), and approves
/// it from there, changing those first if anything was changed. Declining asks first
/// (`isConfirmingDecline`). Its status changes in place, and the list it opened from
/// hears of it (`onDecided`). As it opens, it asks where the request has got to, since someone may have
/// approved or declined it elsewhere since the list loaded; approving or declining lets go of that ask if
/// it hasn't come back, since what it finds is from before them. Its asks belong to it, not to the view's
/// task, which SwiftUI can cancel.
@MainActor
@Observable
public final class MediaRequestReviewViewModel: Identifiable {
    /// What it asks for, as a full-screen card shows it.
    public let card: MediaCardViewModel
    /// The page below its card, filled from Seerr as a title's beyond the server is, its card keeping
    /// the request's identity. Nil where there's none, without a service to describe what it asks for.
    public let page: MediaDetailViewModel?
    /// Where it goes once approved, by name, once Seerr has said.
    public private(set) var destination: MediaRequestDestination?
    /// Approve's panel of where it goes, while it's open.
    public private(set) var approveOptions: MovieRequestOptionsViewModel?
    /// Whether Approve is waiting for what its panel offers, which is asked as the card opens.
    public private(set) var isFindingChoices = false
    /// The request as it is now.
    public private(set) var request: MediaRequest
    /// Approving or declining, while that's on its way.
    public private(set) var decision: Decision?
    /// Why the last try failed, or that someone else approved or declined it first, until the next try.
    public private(set) var note: String?
    /// Whether Decline is asking first.
    public var isConfirmingDecline = false

    public enum Decision: Hashable, Sendable {
        case approving
        case declining
    }

    @ObservationIgnored private let service: MediaRequestService
    @ObservationIgnored private let serverName: String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let onDecided: (MediaRequest) -> Void
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var deciding: Task<Void, Never>?
    /// What approving it offers to choose, once the service has said, and the ask for it meanwhile.
    @ObservationIgnored private var choices: MediaRequestChoices?
    @ObservationIgnored private var findingChoices: Task<Void, Never>?

    /// - Parameters:
    ///   - serverName: the server it would be added to, for what it says.
    ///   - onDecided: hears of it as its status changes.
    init(request: MediaRequest, service: MediaRequestService, serverName: String, now: @escaping () -> Date = { .now }, onDecided: @escaping (MediaRequest) -> Void) {
        self.request = request
        self.service = service
        self.serverName = serverName
        self.now = now
        self.onDecided = onDecided
        // With its logo from TMDb, found as its poster had focus, else as it grows.
        let card = MediaCardViewModel(item: request.cardItem, images: service.images, requestUpdates: service.updates)
        // It says where the request has got to in words, beside its actions. Marked as well, shrinking back
        // it landed on its poster with the indicator the list's posters leave out.
        card.marksRequestStatus = false
        // Its details show once it fills the screen.
        card.showsLabels = false
        // Its backdrop is drawn under its poster, to cross-fade into as it grows.
        card.isWarm = true
        self.card = card
        page = service.makePage(card)
        showRequestLines()
        findDestination()
    }

    /// Asks what approving it offers to choose, and from that, where it goes once approved, by name, for
    /// its details. It's the view model's own, so the view going doesn't cut it short.
    private func findDestination() {
        findingChoices = Task { [weak self, service, request] in
            let choices = await service.choices(request)
            guard let self else { return }
            self.choices = choices
            findingChoices = nil
            if let destination = choices?.destination(of: self.request) {
                self.destination = destination
                showRequestLines()
            }
        }
    }

    /// Puts who asked and when, what for, and where it goes in its card's details.
    private func showRequestLines() {
        card.detailInfo.requestLines = requestLines
    }

    /// The sizes its artwork is fetched at, in pixels: the poster as the list draws it, so it shows the
    /// very image the poster did, the backdrop at the screen's, and the logo as its details draw it.
    func setArtworkSizes(poster: CGSize, screen: CGSize, logo: CGSize) {
        card.posterArtworkSize = poster
        card.landscapeArtworkSize = screen
        card.logoArtworkSize = logo
    }

    // MARK: Approving and declining

    /// Whether it can be approved or declined: it's waiting for approval, and neither is on its way.
    public var canDecide: Bool {
        decision == nil && request.status == .requested
    }

    /// Asks where the request has got to now, unless approving or declining it is under way.
    public func refresh() {
        guard refreshing == nil, decision == nil else { return }
        refreshing = Task { [weak self] in
            await self?.performRefresh()
            self?.refreshing = nil
        }
    }

    /// Whether what approving it offers to choose is known, or the service couldn't say.
    var hasFoundChoices: Bool {
        findingChoices == nil
    }

    /// Whether it's asking where the request has got to.
    var isRefreshing: Bool {
        refreshing != nil
    }

    /// Approve: opens its panel of where it goes, once the service has said what it offers, and approves
    /// it at once where it offers nothing to choose.
    public func approve() {
        guard canDecide, approveOptions == nil, !isFindingChoices else { return }
        guard let finding = findingChoices else { return openApproval() }
        isFindingChoices = true
        Task { [weak self] in
            await finding.value
            guard let self else { return }
            isFindingChoices = false
            openApproval()
        }
    }

    private func openApproval() {
        guard canDecide else { return }
        guard let choices, choices.offer.offersAdvanced(is4K: request.is4K) else { return decide(.approving) }
        approveOptions = MovieRequestOptionsViewModel(
            approving: request,
            offer: choices.offer,
            isAnime: choices.isAnime,
            onApprove: { [weak self] edit in
                self?.approveOptions = nil
                self?.decide(.approving, editing: edit)
            },
            onClose: { [weak self] in self?.approveOptions = nil }
        )
    }

    /// Asks before declining it.
    public func confirmDecline() {
        guard canDecide else { return }
        isConfirmingDecline = true
    }

    public func decline() {
        isConfirmingDecline = false
        guard canDecide else { return }
        decide(.declining)
    }

    /// Approves or declines it, approving it with where it goes changed first to `edit`, if given.
    private func decide(_ decision: Decision, editing edit: MovieRequestOptions? = nil) {
        // Asked before this, it would come back saying it's still waiting, and undo it.
        refreshing?.cancel()
        self.decision = decision
        note = nil
        deciding = Task { [weak self] in
            await self?.send(decision, editing: edit)
            self?.decision = nil
            self?.deciding = nil
        }
    }

    private func send(_ decision: Decision, editing edit: MovieRequestOptions?) async {
        do {
            if let edit, try await service.edit(request, edit) {
                changeDestination(to: edit)
            }
            let status = switch decision {
            case .approving: try await service.approve(request)
            case .declining: try await service.decline(request)
            }
            update(status)
            // Approved or declined by someone else, before this got there.
            let wanted: MediaRequest.Status = decision == .approving ? .approved : .declined
            if status != wanted {
                note = switch status {
                case .approved, .downloading: String(localized: "Someone approved it first.")
                case .declined: String(localized: "Someone declined it first.")
                case .notRequested, .requested, .partiallyAvailable, .available: nil
                }
            }
        } catch is CancellationError {
        } catch {
            note = SeerrFailure.message(for: error, activity: decision == .approving ? "approving it" : "declining it")
        }
    }

    /// Where it goes now it's been changed, for its details.
    private func changeDestination(to edit: MovieRequestOptions) {
        request = request.with(destination: MediaRequest.Destination(
            serverID: edit.serverID,
            qualityProfileID: edit.profileID,
            rootFolder: edit.rootFolder,
            languageProfileID: edit.languageProfileID,
            tags: request.destination.tags
        ))
        destination = choices?.destination(of: request)
        showRequestLines()
    }

    private func performRefresh() async {
        guard let status = try? await service.status(request), !Task.isCancelled, decision == nil, status != request.status else { return }
        update(status)
    }

    private func update(_ status: MediaRequest.Status) {
        request = request.with(status: status)
        showRequestLines()
        onDecided(request)
    }

    // MARK: What it says

    /// Whether Approve shows: while it can be approved, and once it has been, saying so.
    public var showsApprove: Bool {
        request.status != .declined
    }

    /// Whether Decline shows: while it can be declined, and once it has been, saying so.
    public var showsDecline: Bool {
        request.status == .requested || request.status == .declined
    }

    /// What Approve says: what it does, or where the request has got to.
    public var approveTitle: String {
        if decision == .approving || isFindingChoices { return String(localized: "Approving…") }
        return switch request.status {
        case .approved, .downloading: String(localized: "Approved")
        case .partiallyAvailable, .available: String(localized: "Available")
        case .notRequested, .requested, .declined: String(localized: "Approve")
        }
    }

    public var approveSymbol: String {
        switch request.status {
        case .partiallyAvailable, .available: "checkmark.circle"
        case .notRequested, .requested, .approved, .downloading, .declined: "checkmark"
        }
    }

    /// What Decline says: what it does, or that it's declined.
    public var declineTitle: String {
        if decision == .declining { return String(localized: "Declining…") }
        return request.status == .declined ? String(localized: "Declined") : String(localized: "Decline")
    }

    public var declineSymbol: String { "xmark" }

    /// Its part of its card's details: who asked and when ("Requested by" "Alex · 3 days ago"), who
    /// approved or declined it, if Seerr said, the seasons asked for and the version, then, once Seerr
    /// has said, the quality profile and a show's language. Not the server and folder (the owner's call):
    /// Approve's panel shows them.
    var requestLines: [MediaDetailInfoViewModel.CreditLine] {
        typealias Line = MediaDetailInfoViewModel.CreditLine
        var lines: [Line] = []
        let asked = [request.requestedBy, request.requestedAtLabel(now: now())].compactMap { $0 }
        if !asked.isEmpty {
            lines.append(Line(label: request.requestedBy == nil ? String(localized: "Requested") : String(localized: "Requested by"), names: asked.joined(separator: " · ")))
        }
        if let decider = request.decidedBy {
            switch request.status {
            case .approved, .downloading, .partiallyAvailable, .available: lines.append(Line(label: String(localized: "Approved by"), names: decider))
            case .declined: lines.append(Line(label: String(localized: "Declined by"), names: decider))
            case .notRequested, .requested: break
            }
        }
        if !request.seasons.isEmpty, let seasons = request.seasonsLabel {
            lines.append(Line(label: String(localized: "For"), names: seasons))
        }
        let version = request.is4K ? String(localized: "4K") : nil
        if let profile = destination?.qualityProfile {
            lines.append(Line(label: String(localized: "Quality Profile"), names: [profile, version].compactMap { $0 }.joined(separator: " · ")))
        } else if let version {
            lines.append(Line(label: String(localized: "Version"), names: version))
        }
        if let destination {
            if let language = destination.languageProfile {
                lines.append(Line(label: String(localized: "Language"), names: language))
            }
        }
        return lines
    }

    /// Under who asked: why the last try failed, else where the request has got to, in words.
    public var statusMessage: String? {
        if let note { return note }
        return switch request.status {
        // Approve and Decline say it already (the owner's call).
        case .requested: nil
        case .approved: String(localized: "Approved. It’s on its way to \(serverName).")
        case .downloading(let progress):
            String(localized: "Approved, and downloading to \(serverName): \(progress.formatted(.percent.precision(.fractionLength(0)))) there.")
        case .declined: String(localized: "Declined. \(request.requestedBy ?? String(localized: "Whoever asked")) can ask for it again.")
        case .partiallyAvailable: String(localized: "Some of it is on \(serverName) now.")
        case .available: String(localized: "It’s on \(serverName) now.")
        case .notRequested: nil
        }
    }

    /// What Decline asks first.
    public var declineConfirmationTitle: String {
        String(localized: "Decline This Request?")
    }

    public var declineConfirmationMessage: String {
        let asker = request.requestedBy.map { String(localized: "\($0)’s request") } ?? String(localized: "The request")
        return String(localized: "\(asker) for \(request.title) is declined. They can ask for it again.")
    }
}
