import PortfolioSharedUI
import SwiftUI

/// A movie beyond the server's actions, in place of a card's (`MediaDetailActionsView`), drawn and placed
/// as those are, on its full-screen card, its page's top and its platter: Request in Play's place, with
/// the indicator its posters have in their corner (a plus, binoculars while it waits for approval, the
/// ring once it's approved), then Information. A movie that isn't on the server has nothing to play, rate
/// or start again.
///
/// Request says "Request for" the server while it can be asked for. Once it's asked for it says
/// "Requested", its indicator showing how far it has got, and can't be selected or take focus until it's
/// there, so focus starts on Information then, and goes there from Request once Seerr has it. Nothing
/// beside them says more (the owner's call): a request that fails says why in a system alert, with
/// Seerr's words, as Settings says what went wrong, and focus goes back to Request once it's dismissed.
/// Each knows which has focus (`onFocusChange`), so the page knows focus is on its card, as with a card's
/// actions.
///
/// On a full-screen card, as a card's actions do, they make what they need as they come into use: the
/// card's Request (`MovieRequestViewModel`), and once the card is full screen and settled, its page from
/// Seerr, built ahead, hidden, which Information opens at its facts and Down on its first row. The page
/// draws them at its top with the same Request (`request`), so nothing changes as it takes over.
///
/// For someone Seerr lets choose anything, Request opens its panel of choices over them
/// (`MovieRequestOptionsView`), as the rating's panel opens over a card's star: drawn over the actions,
/// not in Request's overlay, since a disabled glass button takes the presses of what's drawn in it.
/// Request keeps focus until focus moves into the panel, then can't take it, nor can Information, so it
/// stays there. The panel can't keep focus as it closes, so focus goes back to Request as it starts
/// shrinking, or once it has asked, to Information, since Request is about to say "Requested".
///
/// A platter draws them too, under its details, as a platter of an item on the server draws a card's
/// (`isActive` false): shown, but taking no focus, saying what the card's will.
struct MovieRequestActionsView<Focus: Hashable>: View {
    let card: MediaCardViewModel
    /// On its page, its full-screen card's Request, whose page it is. Elsewhere nil: a full-screen card
    /// makes its own as it comes into use.
    var request: MovieRequestViewModel?
    var focus: FocusState<Focus?>.Binding
    /// What focus is on the first action that can take it: Request, else Information.
    let focusValue: Focus
    /// Whether they're in use: they take focus, and accessibility sees them. Otherwise they're only
    /// shown, as on a platter, and accessibility sees them as one element saying what Request says.
    var isActive = true
    /// What Information does on its page, which draws these at its top: scrolls to its facts. Elsewhere,
    /// it opens the page.
    var onInformation: (() -> Void)?
    /// Told which action has focus as it moves among them, and nil once it leaves them.
    var onFocusChange: (MediaDetailAction?) -> Void = { _ in }
    /// The action focus starts on, on its page: the one the card had, so nothing changes as the page
    /// takes over.
    var initialFocus: MediaDetailAction?
    /// Whether to ask Seerr for its details, so its card has them by the time it's full screen: as a
    /// row's platter is highlighted, say. Unless told, while they're in use.
    var preparesDetails: Bool?

    /// The full-screen card's own Request, made as it comes into use.
    @State private var ownRequest: MovieRequestViewModel?
    /// Whether focus coming to them lands on Information rather than Request, which can't take it once
    /// it's asked for. Settled as they come into use, and again only while focus isn't on them, so
    /// neither button is built again as Request turns to "Requested" with focus on them: only one is
    /// bound to `focus`, since bound to both, focus went to Information.
    @State private var startsOnInformation: Bool?
    @FocusState private var focusedAction: MediaDetailAction?
    /// The panel of choices showing: open, or once it's closed, until it has shrunk back into Request.
    @State private var shownOptions: MovieRequestOptionsViewModel?
    /// Where Request's top is among the actions, and how tall they are, to open the panel above it.
    @State private var requestTop: CGFloat = 0
    @State private var height: CGFloat = 0
    /// Whether Request was pressed here, and Seerr hasn't taken the request since, so a failure is told
    /// here: the full-screen card's actions and its page's share one Request, and only one may show it.
    @State private var asksHere = false

    @Environment(\.requestsServerName) private var serverName
    @Environment(\.detailPages) private var detailPages
    @Environment(\.prepareDetails) private var prepareDetails

    var body: some View {
        // Read as they're drawn, so only they're drawn again as where asking has got to changes, not the
        // page or the row around them.
        let model = self.model
        let actions = model?.actions ?? card.requestActions(serverName: serverName)
        let options = model?.requestOptions
        let isChoosing = options != nil
        let informationIsFirst = startsOnInformation ?? !actions.isEnabled
        HStack(spacing: Metrics.spacing) {
            Group {
                Button {
                    asksHere = true
                    model?.request()
                } label: {
                    Label {
                        Text(actions.title)
                    } icon: {
                        icon(for: actions)
                    }
                }
                // Once it's asked for, there's nothing to press; and once focus has moved into the panel,
                // so focus stays there.
                .disabled(!actions.isEnabled || isChoosing && focusedAction != .request)
                .focused(focus, equals: focusValue, isFirst: !informationIsFirst)
                .focused($focusedAction, equals: .request)
                .accessibilityIdentifier(isActive ? "request.button" : "platter.request")
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { requestTop = $0 }
                Button("Information", systemImage: "info.circle", action: information)
                    .labelStyle(.iconOnly)
                    .disabled(isChoosing)
                    // Focus coming to the actions lands here while Request can't take it.
                    .focused(focus, equals: focusValue, isFirst: informationIsFirst)
                    .focused($focusedAction, equals: .information)
            }
            .disabled(!isActive)
        }
        .buttonStyle(.glass)
        .overlay(alignment: .bottomLeading) {
            if let shown = shownOptions {
                MovieRequestOptionsView(viewModel: shown, isClosing: options !== shown) {
                    if shownOptions === shown { shownOptions = nil }
                }
                // Its bottom above Request, its leading edge on Request's.
                .padding(.bottom, height - requestTop + MovieRequestOptionsView.Metrics.buttonSpacing)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onChange(of: focusedAction) { _, action in onFocusChange(action) }
        .onChange(of: options?.id) { _, _ in
            if let options {
                shownOptions = options
            } else {
                // Closed without asking: nothing asked here to fail.
                if self.model?.isRequesting != true { asksHere = false }
                // Closing, the panel can't keep focus: Request takes it back as the panel starts shrinking
                // into it, as the rating's star does, unless it has just asked, when Information does,
                // since Request is about to say "Requested" and can't keep it.
                Task { focusedAction = self.model?.isRequesting == true || self.model?.actions.isEnabled == false ? .information : .request }
            }
        }
        // Asked for without choices, Request can't keep focus once Seerr has it, and Information takes it,
        // before tvOS picks something itself.
        .onChange(of: actions.isEnabled) { _, enabled in
            if !enabled, focusedAction == .request { focusedAction = .information }
            // Seerr has it: a failure, if Request is pressed again elsewhere, is told there.
            if !enabled { asksHere = false }
        }
        // Why asking failed, in Seerr's words; once it's dismissed, Request can ask again, so focus goes
        // back to it, once the alert has gone.
        .alert(
            model?.failureTitle ?? "",
            isPresented: Binding { asksHere && model?.failure != nil } set: { shown in
                guard !shown else { return }
                asksHere = false
                model?.dismissFailure()
                Task { focusedAction = .request }
            },
            presenting: model?.failure
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure)
        }
        .modifier(InitialFocus(focusedAction: $focusedAction, action: initialFocus.map { $0 == .request && !actions.isEnabled ? .information : $0 }))
        // Which takes focus is settled again only while focus isn't on them, such as once it has gone down
        // into the page after asking for it at its top, so Back up to them lands on Information.
        .onChange(of: focusedAction == nil ? !actions.isEnabled : nil) { _, startsOnInformation in
            if isActive, let startsOnInformation { self.startsOnInformation = startsOnInformation }
        }
        // A full-screen card makes its Request as it comes into use, and lets go of it as it goes back to
        // a platter, so it asks Seerr afresh each time.
        .onChange(of: isActive, initial: true) { _, active in
            startsOnInformation = active ? !actions.isEnabled : nil
            guard request == nil else { return }
            if !active {
                ownRequest = nil
            } else if ownRequest == nil {
                ownRequest = detailPages.makeRequest(for: card)
            }
        }
        .onChange(of: preparesDetails ?? isActive, initial: true) { _, prepares in
            if prepares { prepareDetails(card) }
        }
        // Its page is built once the card has stopped growing, as a card's is. Only a card builds its
        // page: the page's own, at its top, leave it be.
        .task(id: isActive) {
            guard onInformation == nil else { return }
            guard isActive else {
                detailPages.discard(card)
                return
            }
            try? await Task.sleep(for: MediaDetailActionsView<Focus, EmptyView>.Metrics.pageBuildDelay)
            guard !Task.isCancelled, let ownRequest else { return }
            detailPages.prepare(card, request: ownRequest)
        }
        // Gone with its card, as one grown out of a grid shrinks back, its page built ahead goes too, and
        // with it the Request asking after a download.
        .onDisappear {
            if onInformation == nil { detailPages.discard(card) }
        }
        // Down from a full-screen card goes on to its page, as from an item's.
        .onMoveCommand { direction in
            if direction == .down, opensPage { showDetails(at: .sections) }
        }
        // Inactive, as on a platter, hidden from accessibility, as a card's actions are there, which
        // speaks the platter's request label instead. UI tests still find them by their identifiers:
        // XCUITest on tvOS lists what's hidden.
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isActive)
        .accessibilityIdentifier(isActive ? "request.actions" : "platter.requestActions")
    }

    /// Its Request: its page's, or its full-screen card's own.
    private var model: MovieRequestViewModel? {
        request ?? ownRequest
    }

    /// Whether Down opens its page: on its full-screen card, while the panel of choices isn't open, not
    /// on the page that draws them at its top.
    private var opensPage: Bool {
        isActive && onInformation == nil && model != nil && model?.requestOptions == nil
    }

    /// Information: on its page, scrolls to its facts; on its card, opens its page there.
    private func information() {
        if let onInformation {
            onInformation()
        } else {
            showDetails(at: .facts)
        }
    }

    /// Opens its page from Seerr at `destination`, over what's showing, as an item's opens below its
    /// card.
    private func showDetails(at destination: MediaDetailDestination) {
        guard let model else { return }
        detailPages.open(card, at: destination, from: focusedAction, request: model) { [$focusedAction] action in
            // On Request if it came back to it and Request can still take focus, else on Information:
            // asked for on the page, Request can't.
            $focusedAction.wrappedValue = action == .request && model.actions.isEnabled ? .request : .information
        }
    }

    /// The actions' own coordinates, where Request's frame is measured.
    private static var space: String { "requestActions" }

    /// Request's icon: where asking has got to, drawn as on the movie's posters
    /// (`MediaRequestIndicatorView`), in the button's own color, so it darkens with focus as the title
    /// does; or once it's on the server, a checkmark, drawn the same way. It takes the place of a symbol
    /// beside the title, at its size, and every state is drawn in it: a symbol left to the label drew its
    /// circle a sixth smaller than the ring. A download's ring fills smoothly as Seerr says more has
    /// arrived.
    private func icon(for actions: MovieRequestActions) -> some View {
        Image(systemName: "circle")
            .hidden()
            .overlay {
                if let indicator = actions.indicator {
                    MediaRequestIndicatorView(indicator)
                        .animation(Metrics.progressChange, value: indicator)
                } else {
                    MediaRequestIndicatorView.symbol(actions.symbol)
                }
            }
    }
}

extension MovieRequestActionsView {
    // Computed: a generic type's nested types can't have stored static properties.
    struct Metrics {
        /// As far apart as a card's actions.
        static var spacing: CGFloat { 32 }
        /// A download's ring filling to where Seerr says it has got to, or the icon changing.
        static var progressChange: Animation { .easeInOut(duration: 0.6) }
    }
}
