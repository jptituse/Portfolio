import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A library, or Discover over Seerr's lists: a grid of the chosen list's posters that fills the width
/// and loads more as it scrolls, under a row of its lists and genres (`LibraryListsRow`). Choosing
/// another list cross-fades to it from its top. Posters open their pages and lift under the pointer, as
/// Home's do; Discover's mark where asking for each has got to. It loads again each time it shows, as
/// the app comes back from the background, and on a pull or Refresh (⌘R). A genre's page from Search's
/// browsing is one too, its one list showing without a picker.
struct LibraryView: View {
    let viewModel: LibraryViewModel

    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var scrollPosition = ScrollPosition(edge: .top)
    /// Whether it's on screen: not while another section shows, or a page over it.
    @State private var isShowing = false
    /// The grid's cells' size, once it's known.
    @State private var cellSize = CGSize.zero

    var body: some View {
        ScrollView {
            PosterGridView(viewModel.items, aspectRatio: viewModel.posterAspectRatio) { item, size in
                poster(item, fitting: size)
            }
            .onCellSizeChange(perform: cellSizeChanged)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, Metrics.verticalPadding)
            .id(viewModel.shownSidebarItem)
            .transition(.opacity)
        }
        .scrollPosition($scrollPosition)
        // On the grid alone: around the row of lists too, the row's own scroll view took a refresh
        // control, which pushed the lists out of its bounds and blurred the grid's top (seen in the
        // simulator).
        .refreshable { await viewModel.load() }
        .animation(Metrics.switching, value: viewModel.shownSidebarItem)
        .onChange(of: viewModel.shownSidebarItem) { scrollPosition.scrollTo(edge: .top) }
        #if os(macOS)
        // A scope bar's clear edge, as Search's filters have.
        .scrollEdgeEffectStyle(.hard, for: .top)
        #endif
        .overlay { emptyState }
        .safeAreaBar(edge: .top) {
            if hasLists {
                LibraryListsRow(viewModel: viewModel)
            }
        }
        .navigationTitle(viewModel.title)
        .hidesToolbarTitleOnMac()
        .pageTask { await viewModel.load() }
        .onPageAppear { isShowing = true }
        .onPageDisappear { isShowing = false }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: isShowing) }
        }
    }

    /// An item's poster, as large as fits its cell, so one of another shape keeps the grid even. Coming
    /// on screen near the end of what's loaded, it loads the next page.
    private func poster(_ item: MediaItem, fitting size: CGSize) -> some View {
        let card = viewModel.card(for: item)
        return PosterView(card: card, height: PosterGridLayout.posterHeight(aspectRatio: card.posterAspectRatio, fitting: size))
            .frame(width: size.width, height: size.height, alignment: .top)
            .onAppear { viewModel.itemAppeared(item) }
    }

    /// Why the grid is empty, while it is: still loading, nothing in the list, or a failure.
    @ViewBuilder private var emptyState: some View {
        if viewModel.items.isEmpty {
            if let message = viewModel.message {
                ContentUnavailableView(message, systemImage: "film.stack")
            } else if viewModel.isLoading {
                ProgressView()
            }
        }
    }

    /// Whether there are lists to choose: not on a genre's page from Search's browsing, which has one.
    private var hasLists: Bool {
        viewModel.mainSidebarItems.count > 1 || !viewModel.genres.isEmpty
    }

    /// Sizes the artwork the library loads ahead as its posters draw it (`PosterView`), so what loads
    /// ahead is what shows. Once the size is first known, the first posters of the lists beside the
    /// chosen one load ahead.
    private func cellSizeChanged(to size: CGSize) {
        let isFirst = cellSize == .zero
        cellSize = size
        let wide = CGSize(width: size.height * PosterView.Metrics.wideAspectRatio, height: size.height)
        let logo = CGSize(width: size.width * PosterView.Metrics.logoWidthShare, height: size.height * PosterView.Metrics.logoHeightShare)
        viewModel.setArtworkSizes(poster: size, screen: wide, logo: logo, scale: displayScale)
        if isFirst { viewModel.sidebarItemFocused(viewModel.chosenSidebarItem) }
    }
}

extension LibraryView {
    struct Metrics {
        /// As a shelf's, as Home's rows have.
        static let margin = ShelfView.Metrics.margin
        static let verticalPadding: CGFloat = 12
        static let switching = Animation.smooth(duration: 0.25)
    }
}
