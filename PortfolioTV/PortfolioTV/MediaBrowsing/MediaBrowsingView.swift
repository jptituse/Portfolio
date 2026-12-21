import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Poster rows that open the way the Apple TV app's do:
///
/// 1. **Select a poster:** every poster in its row grows, together, into a platter. The selected one
///    is inset in the middle and runs to the bottom of the screen; its neighbors sit to the sides.
///    Left and Right move between them.
/// 2. **Select or Down on a platter:** it grows to fill the screen, pushing its neighbors off the sides.
/// 3. **Menu** reverses each step, shrinking the cards back onto their posters at the end.
///
/// Each group is drawn by `RelatedMediaGroupPosterView` at rest and by `RelatedMediaGroupCarouselView`
/// once it's open. `MediaBrowsingViewModel` moves the cards between layers, and everything in this view
/// inherits the layer it's in as its `ViewState`.
struct MediaBrowsingView<Header: View>: View {
    let groups: [RelatedMediaGroup]
    let header: Header
    let topPadding: CGFloat
    let scrollToTopRequests: Int
    let firstRowTop: CGFloat?
    let showsRows: Bool
    let canScroll: Bool
    let isShowing: Bool
    let backdrop: BrowsingBackdropViewModel?
    let onOpenChange: ((Bool) -> Void)?
    let onRowFocus: ((RelatedMediaGroup.ID) -> Void)?

    @State private var viewModel: MediaBrowsingViewModel
    @FocusState private var focus: BrowsingFocus?
    /// Goes up each time focus comes down into the first row from the header, which scrolls the row up
    /// to `firstRowTop`: a request each time, as `scrollToTopRequests`.
    @State private var firstRowRequests = 0
    /// Asks the page to scroll a special section's posters to the screen's middle, as focus comes into
    /// it: a request each time, as `firstRowRequests`.
    @State private var specialSectionRequest = SpecialSectionRequest()
    /// Where the scroll view is, which says how to scroll to the screen's middle. Changes only as its
    /// frame does, never as it scrolls.
    @State private var scrollSpan = BrowsingScrollSpan()
    /// The row focus is in, or was in last.
    @State private var focusedRow = 0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.isPlayerUp) private var isPlayerUp
    @Environment(\.preparePlayback) private var preparePlayback

    /// - Parameters:
    ///   - groups: the groups browsed, a row each. Groups added after them join the rows showing, each
    ///     row keeping its state. Rows replaced should start the browsing view over, with a new
    ///     identity: what it remembers of them, such as the poster focus left in each, is out of date.
    ///   - images: where the items' artwork comes from. Without it, cards show a placeholder.
    ///   - userDataUpdates: where the user got to in what they've played since the items loaded, which
    ///     cards show over what the items loaded with.
    ///   - requestUpdates: where asking for movies beyond the server has got to since they loaded, which
    ///     their posters show over what they loaded with.
    ///   - trailers: where the items' trailers play: in a poster once it has widened, and in a row's open
    ///     card. Without it, none do.
    ///   - topPadding: room above the header, inside the safe area. A header that reaches the top of
    ///     the screen, such as Home's banner, has none, and draws past the safe area itself: nothing
    ///     here clips it.
    ///   - scrollToTopRequests: goes up each time the view should scroll back to its top. It's a request
    ///     each time rather than a position kept: a scroll position held for the scroll view puts it
    ///     back there whenever the view updates, such as while a row opens or closes.
    ///   - firstRowTop: where the first row's top (its title) goes as focus comes down into it from the
    ///     header, below the view's top, where the header starts: further up than tvOS's own focus scroll
    ///     takes it, which only brings the focused poster into view. Without it, tvOS's own.
    ///   - showsRows: whether the rows show, under the header. They fade with the change.
    ///   - canScroll: whether the view scrolls, including to show what gets focus.
    ///   - isShowing: whether its section is the one on screen. As another is chosen, an open row closes
    ///     at once, so coming back shows the rows at rest.
    ///   - backdrop: the backdrop behind the view, which follows the poster or platter focus rests on.
    ///   - onPlay: plays an item, as its card's actions ask, and resuming from Continue Watching.
    ///     Without it, nothing plays, as on the sample rows.
    ///   - onOpenChange: told whether a row is open, from a poster's selection until its cards have
    ///     closed back onto it, a card at full screen and the pages over it included: new rows then would
    ///     build the view again around them.
    ///   - onRowFocus: told which row focus came into, from another row or from outside the rows, such
    ///     as Home's banner: Home loads rows ahead of it.
    init(
        groups: [RelatedMediaGroup],
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil,
        trailers: TrailerPreviews? = nil,
        topPadding: CGFloat = Metrics.verticalPadding,
        scrollToTopRequests: Int = 0,
        firstRowTop: CGFloat? = nil,
        showsRows: Bool = true,
        canScroll: Bool = true,
        isShowing: Bool = true,
        backdrop: BrowsingBackdropViewModel? = nil,
        onPlay: PlayAction? = nil,
        onOpenChange: ((Bool) -> Void)? = nil,
        onRowFocus: ((RelatedMediaGroup.ID) -> Void)? = nil,
        @ViewBuilder header: () -> Header
    ) {
        _viewModel = State(initialValue: MediaBrowsingViewModel(
            groups: groups,
            images: images,
            userDataUpdates: userDataUpdates,
            requestUpdates: requestUpdates,
            trailers: trailers,
            onPlay: onPlay
        ))
        self.groups = groups
        self.topPadding = topPadding
        self.scrollToTopRequests = scrollToTopRequests
        self.firstRowTop = firstRowTop
        self.showsRows = showsRows
        self.canScroll = canScroll
        self.isShowing = isShowing
        self.backdrop = backdrop
        self.onOpenChange = onOpenChange
        self.onRowFocus = onRowFocus
        self.header = header()
    }

    var body: some View {
        let openGroup = viewModel.openGroup
        ZStack {
            browsing
                .disabled(viewModel.cardsHoldFocus)
                // Once the cards give up focus it falls back here, onto the poster they closed on.
                .defaultFocus($focus, viewModel.posterToReturnTo, priority: .userInitiated)

            // Dims the other rows behind the open one.
            Color.black
                .opacity(viewModel.viewState == .preview ? Metrics.backdropOpacity : 0)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            GeometryReader { proxy in
                if let openGroup {
                    RelatedMediaGroupCarouselView(
                        viewModel: openGroup,
                        globalFrame: proxy.frame(in: .global),
                        focus: $focus,
                        onExpand: { viewModel.expand($0, focus: $focus) },
                        onPlay: viewModel.playsFromCards
                    )
                    // The cards appear exactly on top of their posters, so they must not fade in.
                    .transition(.identity)
                    .onAppear { viewModel.growIntoPreview(focus: $focus) }
                }
            }
            .ignoresSafeArea()
            .onGeometryChange(for: CGSize.self, of: \.screenSize) { size in
                viewModel.setScreen(scale: displayScale, size: size)
                scrollSpan.screenHeight = size.height
            }
        }
        .environment(\.viewState, viewModel.viewState)
        .onExitCommand(perform: viewModel.canStepBack ? { viewModel.stepBack(focus: $focus) } : nil)
        .onChange(of: focus) { oldValue, newValue in
            // Down from the header into the first row, the page scrolls on, past where tvOS's own focus
            // scroll stops, until the row is at `firstRowTop`; up from the next row, it stops there too.
            let scrollsToFirstRow = firstRowTop != nil && viewModel.scrollsToFirstRow(from: oldValue, to: newValue)
            // Into a Top 10 or a collection's row, the page scrolls on until its posters are in the
            // screen's middle, so a collection's section fills the screen.
            if let row = viewModel.specialSectionEntered(from: oldValue, to: newValue) {
                specialSectionRequest = SpecialSectionRequest(row: row, number: specialSectionRequest.number + 1)
            } else if scrollsToFirstRow {
                firstRowRequests += 1
            }
            viewModel.focusMoved(to: newValue)
            // The backdrop follows the card focus is on, once it rests there: its art, which it has
            // loaded to grow into.
            if let card = viewModel.card(at: newValue) { backdrop?.focusMoved(toArtworkAt: card.landscapeArtworkURL) }
            // A poster that plays when selected, as in Continue Watching, starts sooner for having asked
            // where it plays from while it had focus.
            if let item = viewModel.itemPlayedOnSelect(at: newValue) { preparePlayback(item) }
            if let row = viewModel.rowEntered(from: oldValue, to: newValue) { onRowFocus?(row) }
            if case .poster(_, let group) = newValue, let index = viewModel.groups.firstIndex(where: { $0.id == group }), index != focusedRow {
                focusedRow = index
            }
        }
        // Rows added after the ones showing join them, each row keeping its state.
        .onChange(of: groups) { _, groups in viewModel.setGroups(groups) }
        // Played from Continue Watching, its row opened on the full-screen card behind the player as it
        // closed, but focus couldn't move there until the player had gone.
        .onChange(of: isPlayerUp) { _, isPlayerUp in
            if !isPlayerUp, let target = viewModel.fullScreenActions { focus = target }
        }
        .onChange(of: isShowing) { _, isShowing in
            if !isShowing { viewModel.closeAtOnce() }
        }
        .onChange(of: openGroup == nil) { _, isClosed in
            if isClosed { viewModel.groupDidClose() }
            onOpenChange?(!isClosed)
        }
        .onDisappear { onOpenChange?(false) }
    }

    /// Whether the posters in the row at `index` lift with focus (`hoverEffect`): only in the row focus
    /// is in, or was last, the rows either side, and the first rows, which focus comes down into from the
    /// header. Each poster whose lift is on costs SwiftUI work on every frame the page scrolls, much of it
    /// the highlight's glass, wherever the poster is. Focus moves only to the row next to the one it's in,
    /// so it always comes to posters that lift.
    private func liftsPosters(inRow index: Int) -> Bool {
        abs(index - focusedRow) <= Metrics.liftingRowReach || index <= Metrics.liftingRowReach
    }

    /// Whether the row at `index` draws its posters: only within `drawingRowReach` of the row focus is
    /// in, or was last, and the first rows, as for `liftsPosters(inRow:)`. That's further than the screen
    /// shows around focus, so a row has its posters before it comes into view. Every poster drawn costs
    /// SwiftUI work on every frame the page scrolls, and Home keeps every row it has loaded: with all of
    /// them drawn, each move between rows cost more the further down Home focus went.
    private func drawsPosters(inRow index: Int) -> Bool {
        abs(index - focusedRow) <= Metrics.drawingRowReach || index <= Metrics.drawingRowReach
    }

    private var browsing: some View {
        ScrollViewReader { scroller in
            rows
                .onChange(of: scrollToTopRequests) {
                    viewModel.scrolledToTop()
                    withAnimation(Metrics.scrollToTop) { scroller.scrollTo(Metrics.topID, anchor: .top) }
                }
                // In the update focus moves in, so it takes over tvOS's own focus scroll from its first
                // frame, as one motion: a frame later, tvOS's showed first.
                .onChange(of: firstRowRequests) {
                    withAnimation(Metrics.scrollToFirstRow) { scroller.scrollTo(Metrics.firstRowID, anchor: .top) }
                }
                // A special section's posters go to the screen's middle, whatever the safe area. A
                // collection's are in the middle of its section, as tall as the screen, which fills it.
                .onChange(of: specialSectionRequest) { _, request in
                    guard let row = request.row else { return }
                    withAnimation(Metrics.scrollToFirstRow) {
                        scroller.scrollTo(RelatedMediaGroupPosterView.Metrics.postersID(row), anchor: scrollSpan.screenMiddle)
                    }
                }
        }
    }

    private var rows: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                header
                    .id(Metrics.topID)
                    // The first row starts a row's spacing below the header's end.
                    .overlay(alignment: .bottom) {
                        if let firstRowTop { firstRowMark(firstRowTop - Metrics.rowSpacing) }
                    }
                ForEach(Array(viewModel.groups.enumerated()), id: \.element.id) { index, group in
                    RelatedMediaGroupPosterView(
                        viewModel: group,
                        isOpen: viewModel.isOpen(group),
                        focus: $focus,
                        browsing: viewModel,
                        liftsPosters: liftsPosters(inRow: index),
                        drawsPosters: drawsPosters(inRow: index)
                    )
                    .equatable()
                    .id(Metrics.rowID(group.id))
                    // Coming back from the next row, or from above, lands on the poster focus left.
                    .defaultFocus($focus, viewModel.posterToComeBack(to: group), priority: .userInitiated)
                    .opacity(showsRows ? 1 : 0)
                    // Hidden rows still overlap what's above them, such as Home's banner, and a row's
                    // focus section, enabled, caught moves there even with nothing in it to focus.
                    .disabled(!showsRows)
                }
            }
            .padding(.top, topPadding)
            .padding(.bottom, Metrics.verticalPadding)
        }
        // Content scrolls on past the safe area, up to the screen's edges.
        .scrollClipDisabled()
        .scrollDisabled(!canScroll)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { scrollSpan.frame = $0 }
    }

    /// What the page scrolls to the top as focus comes down into the first row from the header: unseen,
    /// at the header's end, and running up from there by `height`. Scrolled to the top, it leaves the
    /// header's end `height` below the view's top. (An alignment guide lifting a mark above the first
    /// row, in its background, was ignored: the mark stayed on the row.)
    private func firstRowMark(_ height: CGFloat) -> some View {
        Color.clear
            .frame(width: 0, height: max(0, height))
            .id(Metrics.firstRowID)
            .accessibilityHidden(true)
    }
}

extension MediaBrowsingView {
    /// A request to scroll a special section's posters to the screen's middle.
    struct SpecialSectionRequest: Equatable {
        var row: RelatedMediaGroup.ID?
        var number = 0
    }

    struct Metrics {
        static var rowSpacing: CGFloat { 56 }
        static var verticalPadding: CGFloat { 40 }
        static var backdropOpacity: Double { 0.85 }
        static var scrollToTop: Animation { .smooth(duration: 0.4) }
        /// Scrolling on to the first row from the header, over tvOS's own focus scroll, which it takes
        /// over from as it starts.
        static var scrollToFirstRow: Animation { .smooth(duration: 0.5) }
        static var topID: String { "browsing.top" }
        static var firstRowID: String { "browsing.firstRow" }
        static func rowID(_ row: RelatedMediaGroup.ID) -> String { "browsing.row.\(row)" }
        /// How many rows each side of the one focus is in have posters that lift with focus.
        static var liftingRowReach: Int { 1 }
        /// How many rows each side of the one focus is in draw their posters.
        static var drawingRowReach: Int { 3 }
    }
}

#Preview {
    NavigationStack {
        MediaBrowsingView(groups: [.sample]) {
            Text("Home").font(.title)
        }
    }
}
