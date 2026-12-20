import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Everyone's requests in Seerr, for someone who manages them: its filters (Pending, Approved, Declined
/// and All) as a segmented control, in the toolbar on iPad and Mac and under the title on an iPhone (mine,
/// after #103), over the filter's requests, newest first, loading more as it scrolls. Each opens its
/// card, to approve or decline it; back from it, one that has left the filter, as one approved leaves
/// Pending, goes from the list. It loads again each time it shows, as the app comes back from the
/// background, and on a pull or Refresh (⌘R).
struct MediaRequestsView: View {
    let viewModel: MediaRequestsViewModel

    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openReview) private var openReview
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    /// Whether it's on screen: not while another section shows, or a request's card over it.
    @State private var isShowing = false
    @Environment(\.pageIsCovered) private var pageIsCovered

    var body: some View {
        List(viewModel.requests) { request in
            Button {
                openReview(request)
            } label: {
                MediaRequestRowView(
                    title: viewModel.title(of: request),
                    askedFor: viewModel.askedFor(in: request),
                    requester: viewModel.requester(of: request),
                    status: viewModel.status(of: request),
                    posterURL: viewModel.card(for: request).posterArtworkURL
                )
            }
            #if os(macOS)
            .buttonStyle(.plain)
            #endif
            .accessibilityIdentifier("requests.request")
            // The app's own side margin, as the shelves and grids have it: the list's own was far too
            // little (the owner's ask: "way too little padding on the sides").
            .listRowInsets(.horizontal, Metrics.margin)
            .onAppear { viewModel.requestAppeared(request) }
        }
        .listStyle(.plain)
        .overlay { emptyState }
        .safeAreaBar(edge: .top) {
            if isCompact {
                filterPicker(isInToolbar: false)
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, Metrics.barBottomPadding)
            }
        }
        .navigationTitle("Requests")
        .hidesToolbarTitleOnMac()
        .toolbar {
            // Not while a request's page covers it, on a Mac, which keeps the list alive under it.
            if !isCompact && !pageIsCovered {
                ToolbarItem(placement: .principal) {
                    filterPicker(isInToolbar: true)
                        .fixedSize()
                }
                // Glass of its own, without the toolbar's behind it.
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .refreshable { await viewModel.load() }
        .pageTask { await viewModel.load() }
        .onPageAppear {
            isShowing = true
            // Back from a request's card, the list is free again.
            if viewModel.review != nil {
                withAnimation(Metrics.changing) { _ = viewModel.reviewClosed() }
            }
        }
        .onPageDisappear { isShowing = false }
        .onGeometryChange(for: CGSize.self, of: \.size) { size in
            viewModel.setArtworkSizes(poster: MediaRequestRowView.Metrics.posterSize, screen: size, scale: displayScale)
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: isShowing) }
        }
    }

    private func filterPicker(isInToolbar: Bool) -> some View {
        GlassSegmentedPicker("Show", selection: Binding {
            viewModel.chosenFilter
        } set: { filter in
            viewModel.filterSelected(filter)
        }, choices: viewModel.filters, isInToolbar: isInToolbar) { $0.title }
        .accessibilityIdentifier("requests.filters")
    }

    /// Why there are no requests showing, while there aren't: still loading, none in the filter, or a
    /// failure.
    @ViewBuilder private var emptyState: some View {
        if viewModel.requests.isEmpty {
            if let message = viewModel.message {
                ContentUnavailableView(message, systemImage: "tray")
            } else if viewModel.isLoading {
                ProgressView()
            }
        }
    }

    /// Whether the filters sit under the title, on an iPhone, rather than in the toolbar.
    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }
}

extension MediaRequestsView {
    struct Metrics {
        static let margin = ShelfView.Metrics.margin
        static let barBottomPadding: CGFloat = 8
        static let changing = Animation.smooth(duration: 0.3)
    }
}
