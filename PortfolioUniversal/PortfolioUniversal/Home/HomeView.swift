import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Home: what was added last, then Continue Watching and the rows, as shelves scrolled by hand. Rows
/// load a few ahead of the last one shown, as on the TV.
struct HomeView: View {
    let viewModel: HomeViewModel

    @State private var shelves: HomeShelves
    @Environment(\.scenePhase) private var scenePhase

    init(viewModel: HomeViewModel) {
        self.viewModel = viewModel
        _shelves = State(initialValue: HomeShelves(home: viewModel))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                // FIXME: Lead with what was added last, laid out for touch and pointer, without a carousel
                // (#99).
                ForEach(shelves.shelves(for: viewModel.groups)) { shelf in
                    ShelfView(shelf)
                        .onAppear {
                            Task { await viewModel.focusEntered(row: shelf.id) }
                        }
                }
            }
            .padding(.vertical, Metrics.verticalPadding)
        }
        .overlay {
            if viewModel.groups.isEmpty {
                if let message = viewModel.message {
                    ContentUnavailableView {
                        Label(message, systemImage: "exclamationmark.triangle")
                    } actions: {
                        if viewModel.canRetry {
                            Button("Try Again") { Task { await viewModel.load() } }
                        }
                    }
                } else if viewModel.isLoading {
                    ProgressView()
                }
            }
        }
        .navigationTitle("Home")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: true) }
        }
    }
}

extension HomeView {
    struct Metrics {
        static let rowSpacing: CGFloat = 20
        static let verticalPadding: CGFloat = 12
    }
}
