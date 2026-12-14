import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Everyone's requests in Seerr, for someone who manages them: each opens its card to approve or
/// decline.
struct MediaRequestsView: View {
    let viewModel: MediaRequestsViewModel

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openReview) private var openReview

    var body: some View {
        // FIXME: Filters, posters and the review laid out for touch and pointer (#103).
        List(viewModel.requests) { request in
            Button {
                openReview(request)
            } label: {
                VStack(alignment: .leading) {
                    Text(viewModel.title(of: request))
                        .font(.headline)
                    if let askedFor = viewModel.askedFor(in: request) {
                        Text(askedFor)
                    }
                    if let requester = viewModel.requester(of: request) {
                        Text(requester)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear { viewModel.requestAppeared(request) }
        }
        .overlay {
            if viewModel.requests.isEmpty, let message = viewModel.message {
                ContentUnavailableView(message, systemImage: "tray")
            }
        }
        .navigationTitle("Requests")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .onAppear {
            let poster = CGSize(width: Metrics.posterSize.width * displayScale, height: Metrics.posterSize.height * displayScale)
            viewModel.setArtworkSizes(poster: poster, screen: CGSize(width: 1920, height: 1080), scale: displayScale)
        }
    }
}

extension MediaRequestsView {
    struct Metrics {
        static let posterSize = CGSize(width: 80, height: 120)
    }
}
