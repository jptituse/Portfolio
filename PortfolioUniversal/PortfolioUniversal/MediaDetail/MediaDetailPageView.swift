import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's page: its top, then items like it.
struct MediaDetailPageView: View {
    let viewModel: MediaDetailViewModel

    @Environment(\.playItem) private var play
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                DetailHeaderView(card: viewModel.card) {
                    Button {
                        play(viewModel.item, from: viewModel.card.playStart)
                    } label: {
                        Label(viewModel.card.playLabel, systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.space, modifiers: [])
                }
                // FIXME: Seasons and episodes, Cast & Crew, About and the facts, laid out for touch and
                // pointer (#101).
                if !viewModel.similar.isEmpty {
                    ShelfView(title: String(localized: "Related"), cards: viewModel.similar)
                }
            }
            .padding(.bottom, Metrics.spacing)
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(viewModel.card.detailInfo.title)
        .toolbarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onAppear {
            let poster = CGSize(width: PosterStyle.height * 2 / 3 * displayScale, height: PosterStyle.height * displayScale)
            viewModel.setArtworkSizes(poster: poster, screen: CGSize(width: 1920, height: 1080), logo: poster, still: poster, scale: displayScale)
        }
    }
}

extension MediaDetailPageView {
    struct Metrics {
        static let spacing: CGFloat = 24
    }
}
