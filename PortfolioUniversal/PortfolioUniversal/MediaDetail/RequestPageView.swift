import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The page of a title beyond the server: its page from Seerr, with Request where Play would be.
struct RequestPageView: View {
    let viewModel: MovieRequestViewModel

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                DetailHeaderView(card: viewModel.card) {
                    Button(action: viewModel.request) {
                        Label(viewModel.actions.title, systemImage: viewModel.actions.symbol)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!viewModel.actions.isEnabled)
                    .requestOptionsPopover(viewModel.requestOptions, heading: viewModel.card.item.name)
                }
                if !viewModel.page.similar.isEmpty {
                    ShelfView(title: String(localized: "Related"), cards: viewModel.page.similar)
                }
            }
            .padding(.bottom, Metrics.spacing)
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(viewModel.card.detailInfo.title)
        .toolbarTitleDisplayMode(.inline)
        .alert(viewModel.failureTitle, isPresented: Binding(get: { viewModel.failure != nil }, set: { if !$0 { viewModel.dismissFailure() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.failure ?? "")
        }
        .task { await viewModel.page.load() }
        .onAppear {
            let poster = CGSize(width: PosterStyle.height * 2 / 3 * displayScale, height: PosterStyle.height * displayScale)
            viewModel.page.setArtworkSizes(poster: poster, screen: CGSize(width: 1920, height: 1080), logo: poster, still: poster, scale: displayScale)
        }
    }
}

extension RequestPageView {
    struct Metrics {
        static let spacing: CGFloat = 24
    }
}
