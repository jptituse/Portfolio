import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A library, or Discover: a grid of what the chosen list holds, its lists and genres in a menu.
struct LibraryView: View {
    let viewModel: LibraryViewModel

    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: posterWidth), spacing: Metrics.spacing, alignment: .top)], spacing: Metrics.spacing) {
                ForEach(viewModel.items) { item in
                    PosterView(card: viewModel.card(for: item), height: posterHeight)
                        .onAppear { viewModel.itemAppeared(item) }
                }
            }
            .padding()
        }
        .overlay {
            if viewModel.items.isEmpty {
                if let message = viewModel.message {
                    ContentUnavailableView(message, systemImage: "film.stack")
                } else if viewModel.isLoading {
                    ProgressView()
                }
            }
        }
        .navigationTitle(viewModel.title)
        .toolbar {
            // FIXME: The lists and genres laid out for each platform, as a sidebar's are on the TV (#103).
            ToolbarItem {
                Menu {
                    Picker("Show", selection: Binding(get: { viewModel.chosenSidebarItem }, set: viewModel.sidebarItemSelected)) {
                        ForEach(viewModel.mainSidebarItems, id: \.self) { item in
                            Text(viewModel.title(of: item)).tag(item)
                        }
                    }
                } label: {
                    Label(viewModel.title(of: viewModel.chosenSidebarItem), systemImage: "line.3.horizontal.decrease")
                }
            }
        }
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .onAppear {
            let poster = CGSize(width: posterWidth * displayScale, height: posterHeight * displayScale)
            viewModel.setArtworkSizes(poster: poster, screen: CGSize(width: 1920, height: 1080), logo: poster, scale: displayScale)
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: true) }
        }
    }

    private var posterHeight: CGFloat { PosterStyle.height }

    private var posterWidth: CGFloat { posterHeight * viewModel.posterAspectRatio }
}

extension LibraryView {
    struct Metrics {
        static let spacing: CGFloat = 20
    }
}
