import PortfolioSharedUI
import SwiftUI

/// "Sign In to Seerr As", laid out as "Who's watching?": a tile for each account this device knows on
/// the open profile's server, theirs first, with focus, then one for another account. An account that
/// needs its password, or another account, goes on to `SeerrSignInView`; Menu goes back a step, and out
/// of the picker without signing anyone in.
struct SeerrAccountPickerView: View {
    @State private var viewModel: SeerrAccountPickerViewModel

    @FocusState private var focusedTile: ProfileTile.ID?

    init(viewModel: SeerrAccountPickerViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            picker
                .navigationDestination(for: SeerrSignInViewModel.self) { step in
                    SeerrSignInView(viewModel: step)
                }
        }
    }

    private var picker: some View {
        VStack(spacing: Metrics.spacing) {
            VStack(spacing: Metrics.headerSpacing) {
                Text(viewModel.title)
                    .font(.title)
                    .bold()
                Text(viewModel.seerrDetails)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ProfileTilesView {
                ForEach(viewModel.tiles) { tile in
                    ProfileTileView(name: tile.name, detail: tile.detail, isBusy: viewModel.isSigningIn(tile.id)) {
                        Task { await viewModel.pick(tile.id) }
                    } picture: {
                        AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                    }
                    .focused($focusedTile, equals: tile.id)
                }
                ProfileTileView(name: "Other Account") {
                    viewModel.pickOtherAccount()
                } picture: {
                    ProfileSymbolView(systemName: "person.fill.questionmark")
                }
            }
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Metrics.errorWidth)
                    .accessibilityIdentifier("seerrAccounts.error")
            }
        }
        .defaultFocus($focusedTile, viewModel.initialFocus)
    }
}

extension SeerrAccountPickerView {
    struct Metrics {
        static let spacing: CGFloat = 40
        static let headerSpacing: CGFloat = 12
        static let errorWidth: CGFloat = 1200
    }
}
