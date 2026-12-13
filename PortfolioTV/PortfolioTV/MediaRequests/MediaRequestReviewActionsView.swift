import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request's actions, in place of a card's (`MediaDetailActionsView`), drawn and placed as those are,
/// on its full-screen card and its page's top: Approve and Decline, then Information, with where the
/// request has got to beside them, in words. The button that approved or declined it stays, saying so,
/// and keeps focus; the other goes, since Seerr decides a request only once. Declining asks first, in a
/// system alert, as Settings' confirmations do, shown only where Decline was pressed: the card's actions
/// and its page's share one review.
///
/// Approve opens a panel of where the request goes (`MovieRequestOptionsView`, as Request's choices are
/// drawn), over the actions, growing out of Approve's leading edge, with Approve at its bottom, only where
/// it was pressed. Approve keeps focus until focus moves into the panel, then can't take it, nor can the
/// others, so it stays there; closing, focus goes back to Approve as the panel starts shrinking.
///
/// On the card, as a card's actions do, they build its page ahead, hidden, once the card is full screen
/// and settled, which Information opens at its facts and Down on its first row. The page draws them at
/// its top with the same review (`onInformation` scrolling it to its facts), so nothing changes as it
/// takes over. Each knows which action has focus (`onFocusChange`), so the page and its card hand focus
/// over on the same action.
struct MediaRequestReviewActionsView<Focus: Hashable>: View {
    let review: MediaRequestReviewViewModel
    var focus: FocusState<Focus?>.Binding
    /// What focus is on the first action: Approve, or Decline once it's declined.
    let focusValue: Focus
    /// Whether they're in use: they take focus, and accessibility sees them.
    var isActive = true
    /// What Information does on its page, which draws these at its top: scrolls to its facts. Elsewhere,
    /// it opens the page.
    var onInformation: (() -> Void)?
    /// Told which action has focus as it moves among them, and nil once it leaves them.
    var onFocusChange: (MediaDetailAction?) -> Void = { _ in }
    /// The action focus starts on, on its page: the one the card had, so nothing changes as the page
    /// takes over.
    var initialFocus: MediaDetailAction?

    @FocusState private var focusedAction: MediaDetailAction?
    /// Which action is bound to `focus`, settled only while focus isn't on them, so neither button is
    /// built again as Approve goes with focus on Decline: bound to two, focus went to the last.
    @State private var settledFirst: MediaDetailAction?
    /// Whether Decline was pressed here, so its alert shows here and not on the card under the page too.
    @State private var confirmsHere = false
    /// Whether Approve was pressed here, so its panel opens here, as Decline's alert does.
    @State private var approvesHere = false
    /// Approve's panel showing: open, or once it's closed, until it has shrunk back into Approve.
    @State private var shownOptions: MovieRequestOptionsViewModel?
    /// Where Approve's top is among the actions, and how tall they are, to open the panel above it.
    @State private var approveTop: CGFloat = 0
    @State private var height: CGFloat = 0

    @Environment(\.detailPages) private var detailPages

    var body: some View {
        let first = settledFirst ?? naturalFirst
        let options = approvesHere ? review.approveOptions : nil
        let isChoosing = options != nil
        HStack(spacing: Metrics.spacing) {
            Group {
                if review.showsApprove {
                    Button(review.approveTitle, systemImage: review.approveSymbol) {
                        approvesHere = true
                        review.approve()
                    }
                    // Once focus has moved into its panel, so focus stays there.
                    .disabled(isChoosing && focusedAction != .approve)
                    .focused(focus, equals: focusValue, isFirst: first == .approve)
                    .focused($focusedAction, equals: .approve)
                    .accessibilityIdentifier("request.approve")
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { approveTop = $0 }
                }
                if review.showsDecline {
                    Button(review.declineTitle, systemImage: review.declineSymbol) {
                        confirmsHere = true
                        review.confirmDecline()
                    }
                    .disabled(isChoosing)
                    .focused(focus, equals: focusValue, isFirst: first == .decline)
                    .focused($focusedAction, equals: .decline)
                    .accessibilityIdentifier("request.decline")
                }
                if review.page != nil {
                    Button("Information", systemImage: "info.circle", action: information)
                        .labelStyle(.iconOnly)
                        .disabled(isChoosing)
                        .focused($focusedAction, equals: .information)
                }
            }
            .disabled(!isActive)

            if let message = review.statusMessage {
                Text(message)
                    .font(Metrics.messageFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: Metrics.messageWidth, alignment: .leading)
                    .transition(.opacity)
                    .accessibilityIdentifier("request.status")
            }
        }
        .buttonStyle(.glass)
        .animation(Metrics.change, value: review.statusMessage)
        // Around the actions alone: around Approve's panel too, which reaches far above them, Up from the
        // panel's Approve skipped its rows and left the card.
        .focusSection()
        .overlay(alignment: .bottomLeading) {
            if let shown = shownOptions {
                MovieRequestOptionsView(viewModel: shown, isClosing: options !== shown) {
                    if shownOptions === shown { shownOptions = nil }
                }
                // Its bottom above Approve, its leading edge on Approve's.
                .padding(.bottom, height - approveTop + MovieRequestOptionsView.Metrics.buttonSpacing)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onChange(of: options?.id) { _, _ in
            if let options {
                shownOptions = options
            } else if shownOptions != nil {
                approvesHere = false
                // Closing, the panel can't keep focus: Approve takes it back as the panel starts shrinking
                // into it, whether it approved or not, since Approve stays, saying so.
                Task { focusedAction = review.showsApprove ? .approve : naturalFirst }
            }
        }
        .alert(review.declineConfirmationTitle, isPresented: Binding { confirmsHere && review.isConfirmingDecline } set: { shown in
            guard !shown else { return }
            confirmsHere = false
            review.isConfirmingDecline = false
        }) {
            Button("Decline", role: .destructive) { review.decline() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(review.declineConfirmationMessage)
        }
        .onChange(of: focusedAction) { _, action in onFocusChange(action) }
        .onChange(of: focusedAction == nil ? naturalFirst : nil, initial: true) { _, first in
            if let first { settledFirst = first }
        }
        .modifier(InitialFocus(focusedAction: $focusedAction, action: initialFocus.map(shown)))
        // Its page is built once the card has stopped growing, as a card's is. Only the card builds its
        // page: the page's own, at its top, leave it be.
        .task(id: isActive) {
            guard onInformation == nil, review.page != nil else { return }
            guard isActive else {
                detailPages.discard(review.card)
                return
            }
            try? await Task.sleep(for: MediaDetailActionsView<Focus, EmptyView>.Metrics.pageBuildDelay)
            guard !Task.isCancelled else { return }
            detailPages.prepare(review.card, review: review)
        }
        // Gone with its card, as it shrinks back onto its poster, its page built ahead goes too.
        .onDisappear {
            if onInformation == nil { detailPages.discard(review.card) }
        }
        // Down from the full-screen card goes on to its page, as from an item's.
        .onMoveCommand { direction in
            if direction == .down, opensPage { showDetails(at: .sections) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("request.review")
    }

    /// The first action shown: Approve, or Decline once it's declined.
    private var naturalFirst: MediaDetailAction {
        review.showsApprove ? .approve : .decline
    }

    /// `action`, if it's shown, else the first that is.
    private func shown(_ action: MediaDetailAction) -> MediaDetailAction {
        switch action {
        case .approve where review.showsApprove, .decline where review.showsDecline: action
        case .information where review.page != nil: action
        default: naturalFirst
        }
    }

    /// Whether Down opens its page: on its full-screen card, while Approve's panel isn't open, not on the
    /// page that draws them at its top.
    private var opensPage: Bool {
        isActive && onInformation == nil && review.page != nil && review.approveOptions == nil
    }

    /// Information: on its page, scrolls to its facts; on its card, opens its page there.
    private func information() {
        if let onInformation {
            onInformation()
        } else {
            showDetails(at: .facts)
        }
    }

    /// Opens its page at `destination`, over what's showing, as an item's opens below its card.
    private func showDetails(at destination: MediaDetailDestination) {
        detailPages.open(review.card, at: destination, from: focusedAction, review: review) { [$focusedAction, review] action in
            // On the action the page's had, if it's still there: declined on the page, Approve has gone.
            $focusedAction.wrappedValue = switch action {
            case .approve where review.showsApprove, .decline where review.showsDecline, .information: action
            default: review.showsApprove ? .approve : .decline
            }
        }
    }
}

extension MediaRequestReviewActionsView {
    /// The actions' own coordinate space, to place Approve's panel over Approve.
    private static var space: String { "requestReviewActions" }

    // Computed: a generic type's nested types can't have stored static properties.
    struct Metrics {
        /// As far apart as a card's actions.
        static var spacing: CGFloat { 32 }
        static var messageFont: Font { .callout }
        static var messageWidth: CGFloat { 760 }
        static var change: Animation { .easeInOut(duration: 0.25) }
    }
}
