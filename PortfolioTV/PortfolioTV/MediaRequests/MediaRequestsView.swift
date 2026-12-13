import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Requests, for a profile who runs Seerr: a row of filters, styled as a library's sidebar items and
/// Search's filters (Pending to start, Approved, Declined and All), over a grid of the requests, newest
/// first, each a poster with what it asks for, the seasons of a show, who asked and when, and, where the
/// filter doesn't say, where it has got to. The grid follows focus once it rests on a filter, and loads
/// more as it's scrolled. Selecting a poster grows it straight into the request's card, as a library's
/// does, with Approve and Decline (`MediaRequestReviewView`), the page a title beyond the server has
/// below it, and Back shrinks it back onto the poster;
/// one that has left the filter then goes from it, focus moving to the poster that took its place. Back
/// from a poster goes to the filters. Requests loads again each time it's shown, and as the app comes
/// back from the background, the grid waiting while a card is open over it.
///
/// Like a library's grid, it runs to the top and bottom of the screen, its margins keeping its first and
/// last rows clear of the edges: a lazy grid drops rows that leave its frame.
struct MediaRequestsView: View {
    let viewModel: MediaRequestsViewModel
    /// Whether Requests is the section on screen. Sections stay alive while another one shows.
    let isShowing: Bool

    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focus: MediaRequestsFocus?
    @State private var expansion = MediaCardExpansionViewModel()
    /// The screen's safe area, which the grid runs past to the edges.
    @State private var safeArea = EdgeInsets()
    /// Behind everything: the art of the poster focus rests on, frosted.
    @State private var backdrop = BrowsingBackdropViewModel()

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    filters
                    if viewModel.isLoading {
                        ProgressView()
                    } else if let message = viewModel.message {
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                    grid
                }
            }
            .contentMargins(.top, safeArea.top + Metrics.topPadding, for: .scrollContent)
            .contentMargins(.bottom, safeArea.bottom + Metrics.bottomPadding, for: .scrollContent)
            .scrollClipDisabled()
            .ignoresSafeArea(edges: .vertical)
            .disabled(expansion.blocksFocus)

            GeometryReader { proxy in
                if let review = viewModel.review, expansion.card === review.card {
                    MediaRequestReviewView(viewModel: review, expansion: expansion, globalFrame: proxy.frame(in: .global), focus: $focus)
                        // The card appears exactly on top of its poster, so it must not fade in.
                        .transition(.identity)
                        .onAppear {
                            expansion.grow { [focus = $focus] in
                                // Once the actions are on screen: Approve, or Decline once it's declined.
                                Task { @MainActor in focus.wrappedValue = .actions }
                            }
                        }
                }
            }
            .ignoresSafeArea()
        }
        .background { BrowsingBackdropView(viewModel: backdrop) }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { safeArea = $0 }
        // A card's backdrop fills the screen, so it's fetched at the screen's size.
        .onGeometryChange(for: CGSize.self, of: \.screenSize) { screen in
            viewModel.setArtworkSizes(poster: Metrics.posterSize, screen: screen, scale: displayScale)
        }
        .onChange(of: focus) { old, focus in
            switch focus {
            case .filter(let filter):
                // Coming into the row lands on the filter chosen: from the grid, tvOS put focus on the
                // nearest filter, which would then have taken over the grid.
                if case .filter = old {
                    viewModel.filterFocused(filter)
                } else if filter != viewModel.chosenFilter {
                    self.focus = .filter(viewModel.chosenFilter)
                }
            case .poster(let id):
                guard let request = viewModel.requests.first(where: { $0.id == id }) else { break }
                viewModel.posterFocused(request)
                // Once focus rests there, the backdrop follows, with the art the poster has loaded to grow
                // into.
                backdrop.focusMoved(toArtworkAt: viewModel.card(for: request).landscapeArtworkURL)
            case .actions, nil:
                break
            }
        }
        // Once the card has gone, a request that has left the filter goes from it.
        .onChange(of: expansion.item) { closed, open in
            guard closed != nil, open == nil else { return }
            var landing: MediaRequestsViewModel.Landing?
            withAnimation(Metrics.leaving) { landing = viewModel.reviewClosed() }
            switch landing {
            case .request(let id): focus = .poster(id)
            case .filters: focus = .filter(viewModel.chosenFilter)
            case nil: break
            }
        }
        .onExitCommand(perform: exitAction)
        .task(id: isShowing) {
            if isShowing { await viewModel.load() }
        }
        // As another section is chosen, a card grown out of the grid goes back onto its poster at once,
        // so coming back shows the grid.
        .onChange(of: isShowing) { _, isShowing in
            if !isShowing { expansion.collapseAtOnce() }
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: isShowing) }
        }
    }

    // MARK: Filters

    /// Pending, Approved, Declined and All, as a library's sidebar items lie, in a row. The grid follows
    /// once focus rests on one; coming into the row lands on the one chosen.
    private var filters: some View {
        // In a scroll view, as Search's, so each takes only its own width: the sidebar items' style fills
        // what it's given.
        ScrollView(.horizontal) {
            HStack(spacing: Metrics.filterSpacing) {
                ForEach(viewModel.filters, id: \.self) { filter in
                    Button {
                        viewModel.filterSelected(filter)
                    } label: {
                        Text(filter.title)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(LibrarySidebarView.SidebarItemButtonStyle(isShowing: filter == viewModel.chosenFilter))
                    .focused($focus, equals: .filter(filter))
                    // Marked as chosen rather than renamed, so it keeps its name for VoiceOver and tests.
                    .accessibilityAddTraits(filter == viewModel.chosenFilter ? .isSelected : [])
                    .accessibilityIdentifier("requests.filter")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .focusSection()
        .defaultFocus($focus, .filter(viewModel.chosenFilter), priority: .userInitiated)
    }

    // MARK: Requests

    private var grid: some View {
        // Drawn afresh for each filter, so a new filter's requests cross-fade over the last.
        ZStack(alignment: .topLeading) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Metrics.posterSize.width, maximum: Metrics.posterSize.width), spacing: Metrics.columnSpacing, alignment: .top)],
                alignment: .leading,
                spacing: Metrics.rowSpacing
            ) {
                ForEach(viewModel.requests, content: poster)
            }
            .id(viewModel.shownFilter)
            .transition(.opacity)
        }
        .animation(Metrics.filterCrossFade, value: viewModel.shownFilter)
        .focusSection()
        // Once the card gives up focus, it falls back onto the poster it shrank onto.
        .defaultFocus($focus, viewModel.review.map { .poster($0.request.id) }, priority: .userInitiated)
    }

    /// A request's poster, which grows into its card when selected, with what it is, who asked and when
    /// under it.
    private func poster(_ request: MediaRequest) -> some View {
        let card = viewModel.card(for: request)
        return VStack(alignment: .leading, spacing: Metrics.captionSpacing) {
            Button {
                // One card at a time: a second Select as the first grows does nothing.
                guard expansion.card == nil else { return }
                expansion.select(viewModel.openReview(of: request).card)
            } label: {
                MediaCardView(viewModel: card)
                    .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
                    .posterLift(size: Metrics.posterSize)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        expansion.posterMoved(card.item.id, to: frame)
                    }
            }
            .buttonStyle(MediaCardButtonStyle())
            // Hidden under its card while that's open, as faint as still takes focus, for its card to hand
            // focus back to.
            .opacity(expansion.item == card.item.id ? MediaCardExpansionViewModel.hiddenPosterOpacity : 1)
            .focused($focus, equals: .poster(request.id))
            .environment(\.viewState, .root)
            .accessibilityIdentifier("requests.poster")
            .accessibilityLabel(viewModel.title(of: request))
            .accessibilityValue(viewModel.status(of: request) ?? "")
            .onAppear { viewModel.requestAppeared(request) }

            VStack(alignment: .leading, spacing: Metrics.captionLineSpacing) {
                Text(viewModel.title(of: request))
                    .font(.caption)
                Group {
                    if let askedFor = viewModel.askedFor(in: request) {
                        Text(askedFor)
                    }
                    if let requester = viewModel.requester(of: request) {
                        Text(requester)
                    }
                    if let status = viewModel.status(of: request) {
                        Text(status)
                            .fontWeight(.semibold)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(width: Metrics.posterSize.width, alignment: .leading)
            .accessibilityHidden(true)
        }
    }

    /// What Back does: shrinks an open card back onto its poster, and from a poster goes to the filters.
    /// Otherwise it does what it always does.
    private var exitAction: (() -> Void)? {
        if let review = viewModel.review, expansion.item != nil {
            let id = review.request.id
            return { [focus = $focus] in
                expansion.collapse { focus.wrappedValue = .poster(id) }
            }
        }
        if case .poster = focus {
            return { focus = .filter(viewModel.chosenFilter) }
        }
        return nil
    }
}

extension MediaRequestsView {
    struct Metrics {
        static let sectionSpacing: CGFloat = 40
        static let topPadding: CGFloat = 40
        static let bottomPadding: CGFloat = 60
        static let filterSpacing: CGFloat = 8
        /// As Search's posters, the item page's Related row's size.
        static let posterSize = MediaDetailPageView.Metrics.posterSize
        static let columnSpacing: CGFloat = 40
        static let rowSpacing: CGFloat = 48
        /// Between a poster and what's under it: as far as a focused poster lifts below it, 30 points
        /// (`RelatedMediaGroupCarouselView.Metrics.liftScale(for:)`), and a few more, so it doesn't
        /// cover the request's title.
        static let captionSpacing: CGFloat = 34
        static let captionLineSpacing: CGFloat = 2
        /// One filter's requests giving way to another's.
        static var filterCrossFade: Animation { .easeInOut(duration: 0.25) }
        /// A request leaving the filter, the posters after it closing up.
        static var leaving: Animation { .smooth(duration: 0.3) }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        MediaRequestsView(viewModel: .sample(), isShowing: true)
    }
}
#endif
