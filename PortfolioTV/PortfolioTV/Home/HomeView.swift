import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The open profile's Home: a banner filling the screen that goes through what was added most
/// recently, then Continue Watching, overlapping the banner's bottom, movies recommended to the profile,
/// and the latest of each library, over the frosted art of the item focus rests on (`BrowsingBackdropView`),
/// which shows once the banner's artwork has moved up out of the way.
/// The banner's Info makes it the item's full-screen detail view. Movies beyond the server that Seerr
/// suggests, among the recommendations, open their row and grow to full screen as any poster does, with
/// Request in place of a card's actions.
/// Home loads again each time it's shown, and as the app comes back from the background, once nothing is
/// open over it, and loads the rows below a few ahead of focus as it comes down into them.
struct HomeView: View {
    let viewModel: HomeViewModel
    /// Whether Home is the section on screen. Sections stay alive while another one shows.
    let isShowing: Bool
    /// Plays an item, from the beginning or resuming.
    let onPlay: PlayAction

    @State private var banner: HomeBannerViewModel
    @State private var safeArea = EdgeInsets()
    @State private var screen = CGSize(width: 1920, height: 1080)
    /// Goes up each time focus comes up into the banner, which scrolls back to the top, so the whole
    /// banner shows.
    @State private var scrollToTopRequests = 0
    /// Whether a row is open, a card at full screen and the pages over it included.
    @State private var isRowOpen = false
    /// Behind everything: the art of the item focus rests on, frosted, which shows under the banner's
    /// artwork once Home has scrolled down from it.
    @State private var backdrop = BrowsingBackdropViewModel()
    @FocusState private var focus: HomeFocus?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.isPlayerUp) private var isPlayerUp
    @Environment(\.preparePlayback) private var preparePlayback
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.trailerPreviews) private var trailers

    init(viewModel: HomeViewModel, isShowing: Bool, onPlay: @escaping PlayAction) {
        self.viewModel = viewModel
        self.isShowing = isShowing
        self.onPlay = onPlay
        _banner = State(initialValue: HomeBannerViewModel(images: viewModel.images, userDataUpdates: viewModel.userDataUpdates))
    }

    var body: some View {
        content
        .background { BrowsingBackdropView(viewModel: backdrop) }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { safeArea = $0 }
        .onGeometryChange(for: CGSize.self, of: \.screenSize) { size in
            screen = size
            banner.setScreen(scale: displayScale, size: size)
        }
        .onChange(of: viewModel.bannerItems, initial: true) { _, items in banner.setItems(items) }
        .onChange(of: focus) { old, focus in
            // Coming up into the banner shows all of it.
            if focus != nil, old == nil {
                scrollToTopRequests += 1
                viewModel.focusEnteredBanner()
            }
            switch focus {
            case .bannerPlay, .bannerInfo, .bannerNext:
                if let focus { banner.buttonFocused(focus) }
            // Left or Right from the banner's buttons landed just past them: move to the banner that
            // way, focus coming back to the button it left. Coming from anywhere else, such as up
            // from the rows, focus only goes on to the button it was on last.
            case .bannerLeftEdge where Self.isBannerButton(old):
                banner.previous { returnFocus(to: banner.lastButton) }
            case .bannerRightEdge where Self.isBannerButton(old):
                banner.next { returnFocus(to: banner.lastButton) }
            case .bannerLeftEdge, .bannerRightEdge:
                returnFocus(to: banner.lastButton)
            default:
                break
            }
        }
        // Played from the banner's own buttons, the banner opened its detail view behind the player as it
        // closed, but focus couldn't move there until the player had gone.
        .onChange(of: isPlayerUp) { _, isPlayerUp in
            guard !isPlayerUp else { return }
            // Something was played: Continue Watching and what's next may have changed, so Home loads
            // again, showing it once whatever is open over it closes (`holdsRows`).
            viewModel.somethingPlayed()
            if isShowing { Task { await viewModel.load() } }
            guard banner.showsDetails else { return }
            focus = .bannerPlay
        }
        // Play on the banner starts sooner for having asked where its item plays from while it had focus.
        .onChange(of: focus == .bannerPlay ? banner.current : nil) { _, item in
            if let item { preparePlayback(item) }
        }
        // While focus is on the banner, the backdrop behind Home follows the banner's item, so it's
        // there as the banner's artwork moves up out of the way.
        .onChange(of: Self.isInBanner(focus) ? banner.current : nil, initial: true) { _, item in
            if let item { backdrop.focusMoved(toArtworkAt: banner.card(for: item).landscapeArtworkURL) }
        }
        .onChange(of: advances, initial: true) { _, advances in
            if advances {
                banner.startAdvancing()
            } else {
                banner.stopAdvancing()
            }
        }
        .onChange(of: playsBannerTrailers, initial: true) { _, plays in
            banner.playTrailers(in: plays ? trailers : nil)
        }
        .onExitCommand(perform: exitAction)
        .task(id: isShowing) {
            if isShowing { await viewModel.load() }
        }
        // As another section is chosen, everything open goes at once, so coming back shows Home at rest:
        // the banner's detail view here, an open row in the browsing view.
        .onChange(of: isShowing) { _, isShowing in
            if !isShowing { banner.hideDetailsAtOnce() }
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: isShowing) }
        }
        .onChange(of: holdsRows, initial: true) { _, holds in viewModel.holdsRows = holds }
    }

    /// Whether what loads must wait to show: while a row or a card is open, the banner moves or shows its
    /// item's details, or something plays over Home.
    private var holdsRows: Bool {
        isRowOpen || isPlayerUp || !banner.isIdle || banner.detailsAreAway
    }

    /// What Back does: closes the banner's detail view while it's open (and while it moves, nothing), and
    /// otherwise what it always does.
    private var exitAction: (() -> Void)? {
        guard banner.detailsAreAway else { return nil }
        return { closeDetails() }
    }

    /// Whether the banner moves on by itself: only while focus is on it and it shows its own buttons.
    /// Otherwise it holds still on the banner showing, such as while focus is in the rows or the
    /// sidebar, or something plays over it.
    private var advances: Bool {
        isShowing && Self.isInBanner(focus) && !banner.detailsAreAway
    }

    /// Whether the banner's item plays its trailer: while focus is on the banner, and on as it becomes
    /// the item's detail view, but not under the player.
    private var playsBannerTrailers: Bool {
        isShowing && !isPlayerUp && (Self.isInBanner(focus) || banner.detailsAreAway)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if Self.showsSampleRow {
            MediaBrowsingView(
                groups: Self.sampleRows,
                requestUpdates: viewModel.requestUpdates,
                trailers: trailers,
                isShowing: isShowing,
                backdrop: backdrop
            ) { EmptyView() }
        } else {
            loadedContent
        }
        #else
        loadedContent
        #endif
    }

    #if DEBUG
    /// UI tests ask for the sample row in place of what Home loads, for posters to browse: the sample
    /// session's server doesn't exist.
    private static let showsSampleRow = ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_ROW"] != nil

    /// The sample row, then, if UI tests ask for them, a sample ranking, drawn as the Top 10s are, a
    /// sample collection's row, and a row of recommendations mixing sample movies with some beyond the
    /// server, for movies Seerr suggests without a Seerr.
    private static var sampleRows: [RelatedMediaGroup] {
        let environment = ProcessInfo.processInfo.environment
        return [.sample]
            + (environment["PORTFOLIO_SAMPLE_RANKED_ROW"] != nil ? [.sampleRanked] : [])
            + (environment["PORTFOLIO_SAMPLE_COLLECTION_ROW"] != nil ? [.sampleCollection] : [])
            + (environment["PORTFOLIO_SAMPLE_REQUESTS"] != nil ? [.sampleWithSuggestions] : [])
    }
    #endif

    @ViewBuilder private var loadedContent: some View {
        if viewModel.bannerItems.isEmpty && viewModel.groups.isEmpty {
            status
        } else if viewModel.bannerItems.isEmpty {
            MediaBrowsingView(
                groups: viewModel.groups,
                images: viewModel.images,
                userDataUpdates: viewModel.userDataUpdates,
                requestUpdates: viewModel.requestUpdates,
                trailers: trailers,
                isShowing: isShowing,
                backdrop: backdrop,
                onPlay: onPlay,
                onOpenChange: { isRowOpen = $0 },
                onRowFocus: loadRows(aheadOf:)
            ) {
                EmptyView()
            }
        } else {
            // The rows fade while the banner is its item's detail view, and the page holds still until
            // the banner's back.
            MediaBrowsingView(
                groups: viewModel.groups,
                images: viewModel.images,
                userDataUpdates: viewModel.userDataUpdates,
                requestUpdates: viewModel.requestUpdates,
                trailers: trailers,
                topPadding: 0,
                scrollToTopRequests: scrollToTopRequests,
                // A quarter of the way down the screen (a sixth for a ranking), past where tvOS's own
                // focus scroll stops. The browsing view starts at the safe area, where the banner's top
                // is at rest.
                firstRowTop: firstRowTop - safeArea.top,
                showsRows: !banner.showsDetails,
                canScroll: !banner.detailsAreAway,
                isShowing: isShowing,
                backdrop: backdrop,
                onPlay: onPlay,
                onOpenChange: { isRowOpen = $0 },
                onRowFocus: loadRows(aheadOf:)
            ) {
                HomeBannerView(
                    viewModel: banner,
                    size: screen,
                    safeArea: safeArea,
                    firstRowTop: firstRowTop,
                    focus: $focus,
                    onPlay: play,
                    onInfo: openDetails,
                    onNext: showNextBanner
                )
                    // To the screen's edges, past the safe area the browsing view keeps to.
                    .padding(.top, -safeArea.top)
                    .padding(.leading, -safeArea.leading)
                    .padding(.trailing, -safeArea.trailing)
                    // The first row overlaps the banner's bottom.
                    .padding(.bottom, -HomeBannerView.Metrics.rowOverlap)
            }
            // It's never built again as rows load: rows showing are brought up to date in place, so
            // focus and the page stay where they are.
        }
    }

    /// Where the first row's title goes, from the screen's top, as focus comes down into it from the
    /// banner: higher for a ranking, whose posters are twice as tall.
    private var firstRowTop: CGFloat {
        HomeBannerView.Metrics.firstRowTop(onScreenOfHeight: screen.height, isRanked: viewModel.firstRowIsRanked)
    }

    /// Focus came into a row: Home loads rows ahead of it, so they're there before focus reaches them.
    /// The load is Home's own, and goes on whatever happens to this task.
    private func loadRows(aheadOf row: RelatedMediaGroup.ID) {
        Task { await viewModel.focusEntered(row: row) }
    }

    /// While there's nothing to show: loading, or why not, and a way to try again.
    private var status: some View {
        VStack(spacing: Metrics.statusSpacing) {
            if viewModel.isLoading {
                ProgressView()
            } else if let message = viewModel.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if viewModel.canRetry {
                    Button("Try Again") {
                        Task { await viewModel.load() }
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("home.retry")
                }
            }
        }
        .frame(maxWidth: Metrics.statusWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The banner's Play, and its detail view's actions: plays the item, from the beginning or resuming.
    /// Played from the banner's own buttons, the banner becomes its detail view behind the player as it
    /// closes.
    private func play(_ item: MediaItem, from start: PlaybackStart) {
        let showsDetails = banner.showsDetails
        onPlay(item, start, showsDetails ? nil : {
            guard banner.current?.id == item.id else { return }
            banner.showDetailsAtOnce()
        })
    }

    /// Makes the banner its item's full-screen detail view: it moves its details and buttons to where a
    /// full-screen card has them, focus staying on Info, which is the detail view's Information, then
    /// the › it no longer shows stops taking focus.
    private func openDetails() {
        guard banner.isIdle else { return }
        banner.showDetails {
            banner.settled()
        }
    }

    /// The › button: the next banner, the first after the last.
    private func showNextBanner() {
        banner.next()
    }

    /// Brings focus back from where a move between banners was caught, once the buttons are back.
    /// Focus waits there, unseen, while they're faded out: it can't move to them then. Asked to move
    /// straight from there, it doesn't, so the catcher lets it go first.
    private func returnFocus(to target: HomeFocus) {
        let binding = $focus
        banner.releaseEdges {
            try? await Task.sleep(for: Metrics.focusReturnDelay)
            binding.wrappedValue = target
            try? await Task.sleep(for: Metrics.focusReturnDelay)
        }
    }

    /// Back from the detail view: the banner moves everything back, focus staying on the action it's on,
    /// then focus returns to the button it was on last if it was on one the banner doesn't show, and the
    /// banner moves on by itself again.
    private func closeDetails() {
        let focus = $focus
        banner.hideDetails {
            moveFocus(focus, to: banner.lastButton)
        }
    }

    /// Moves focus once a move of the details is over, and then lets the buttons it left stop taking
    /// focus: focus can only move to what's still focusable.
    private func moveFocus(_ focus: FocusState<HomeFocus?>.Binding, to target: HomeFocus) {
        focus.wrappedValue = target
        Task { @MainActor in
            try? await Task.sleep(for: Metrics.focusReturnDelay)
            banner.settled()
        }
    }
}

extension HomeView {
    /// Whether focus was on one of the banner's buttons, rather than coming from elsewhere.
    static func isBannerButton(_ focus: HomeFocus?) -> Bool {
        switch focus {
        case .bannerPlay, .bannerInfo, .bannerNext: true
        default: false
        }
    }

    /// Whether focus is on the banner: on its buttons, or waiting beside them while banners move.
    static func isInBanner(_ focus: HomeFocus?) -> Bool {
        switch focus {
        case .bannerLeftEdge, .bannerRightEdge: true
        default: isBannerButton(focus)
        }
    }

    struct Metrics {
        static let statusSpacing: CGFloat = 24
        static let statusWidth: CGFloat = 1000
        /// How long focus waits, after Left on the banner, for the buttons to be back before it returns.
        static let focusReturnDelay: Duration = .milliseconds(50)
    }
}

#if DEBUG
#Preview {
    NavigationStack { HomeView(viewModel: .preview(), isShowing: true) { _, _, _ in } }
}
#endif
