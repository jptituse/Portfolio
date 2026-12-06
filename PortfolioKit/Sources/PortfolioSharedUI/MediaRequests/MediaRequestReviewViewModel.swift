import CoreGraphics
import Foundation
import Observation
import PortfolioShared

/// One request, open to be approved or declined, as a full-screen card shows an item: what it asks for,
/// with Approve and Decline in place of Play and the other actions, and who asked and when beside them.
/// Declining asks first (`isConfirmingDecline`). Its status changes in place, and the list it opened from
/// hears of it (`onDecided`). As it opens, it asks where the request has got to, since someone may have
/// approved or declined it elsewhere since the list loaded; approving or declining lets go of that ask if
/// it hasn't come back, since what it finds is from before them. Its asks belong to it, not to the view's
/// task, which SwiftUI can cancel.
@MainActor
@Observable
public final class MediaRequestReviewViewModel: Identifiable {
    /// What it asks for, as a full-screen card shows it.
    public let card: MediaCardViewModel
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
        card = MediaCardViewModel(item: request.cardItem, images: service.images, requestUpdates: service.updates)
        // It says where the request has got to in words, beside its actions. Marked as well, shrinking back
        // it landed on its poster with the indicator the list's posters leave out.
        card.marksRequestStatus = false
        // Its details show once it fills the screen.
        card.showsLabels = false
        // Its backdrop is drawn under its poster, to cross-fade into as it grows.
        card.isWarm = true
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

    public func approve() {
        guard canDecide else { return }
        decide(.approving)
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

    private func decide(_ decision: Decision) {
        // Asked before this, it would come back saying it's still waiting, and undo it.
        refreshing?.cancel()
        self.decision = decision
        note = nil
        deciding = Task { [weak self] in
            await self?.send(decision)
            self?.decision = nil
            self?.deciding = nil
        }
    }

    private func send(_ decision: Decision) async {
        do {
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

    private func performRefresh() async {
        guard let status = try? await service.status(request), !Task.isCancelled, decision == nil, status != request.status else { return }
        update(status)
    }

    private func update(_ status: MediaRequest.Status) {
        request = request.with(status: status)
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
        if decision == .approving { return String(localized: "Approving…") }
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

    /// Who asked for it, when, and what: "Requested by Alex · 3 days ago · Seasons 1–2".
    public var requestedLine: String? {
        let asked = [request.requestedBy.map { String(localized: "Requested by \($0)") }, request.requestedAtLabel(now: now())].compactMap { $0 }
        let parts = [asked.isEmpty ? nil : asked.joined(separator: " "), request.askedForLabel].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Under who asked: why the last try failed, else where the request has got to, in words.
    public var statusMessage: String? {
        if let note { return note }
        return switch request.status {
        case .requested: String(localized: "Waiting for approval. Approved, it’s added to \(serverName).")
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
