import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Search: the system's search field, with what's found in a grid.
struct SearchView: View {
    @Bindable var viewModel: SearchViewModel

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ScrollView {
            // FIXME: Filters, Seerr's titles beyond the server, episodes and people, laid out for touch and
            // pointer (#102).
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.posterWidth), spacing: Metrics.spacing, alignment: .top)], spacing: Metrics.spacing) {
                ForEach(viewModel.items) { item in
                    PosterView(card: viewModel.card(for: item), height: Metrics.posterHeight)
                }
            }
            .padding()
        }
        .overlay {
            if viewModel.items.isEmpty, let message = viewModel.message {
                ContentUnavailableView(message, systemImage: "magnifyingglass")
            }
        }
        .navigationTitle("Search")
        .searchable(text: $viewModel.text, prompt: Text("Movies, Shows, People and More"))
        .searchSuggestions {
            ForEach(viewModel.suggestions, id: \.self) { suggestion in
                Text(suggestion)
                    .searchCompletion(suggestion)
            }
        }
        .onAppear {
            let poster = CGSize(width: Metrics.posterWidth * displayScale, height: Metrics.posterHeight * displayScale)
            viewModel.setArtworkSizes(poster: poster, still: poster, screen: CGSize(width: 1920, height: 1080), logo: poster, scale: displayScale)
            viewModel.loadGenres()
        }
    }
}

extension SearchView {
    struct Metrics {
        static var posterHeight: CGFloat { PosterStyle.height }
        static var posterWidth: CGFloat { posterHeight * 2 / 3 }
        static let spacing: CGFloat = 20
    }
}
