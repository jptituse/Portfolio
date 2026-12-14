import PortfolioSharedUI
import SwiftUI

/// "Sign In to Seerr As", laid out as "Who's Watching?": a tile for each account this device knows on
/// the open profile's server, theirs first, then Other Account. An account that needs its password, or
/// another account, goes on to `SeerrSignInView`; Cancel leaves without signing anyone in.
struct SeerrAccountPickerView: View {
    @Bindable var viewModel: SeerrAccountPickerViewModel
    let cancel: () -> Void

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            picker
                .toolbar { cancelItem }
                .navigationDestination(for: SeerrSignInViewModel.self) { step in
                    SeerrSignInView(viewModel: step)
                        #if os(macOS)
                        // A Mac's sheet has no swipe down, and Escape needs a button to press.
                        .toolbar { cancelItem }
                        #endif
                }
        }
    }

    private var picker: some View {
        ProfileTilesView {
            VStack(spacing: Metrics.headerSpacing) {
                Text(viewModel.title)
                    .font(.app(.largeTitle))
                    .bold()
                Text(viewModel.seerrDetails)
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
        } content: {
            ForEach(viewModel.tiles) { tile in
                ProfileTileView(name: tile.name, detail: tile.detail, isBusy: viewModel.isSigningIn(tile.id)) {
                    Task { await viewModel.pick(tile.id) }
                } picture: {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                }
            }
            ProfileTileView(name: String(localized: "Other Account")) {
                viewModel.pickOtherAccount()
            } picture: {
                ProfileSymbolView(systemName: "person.fill.questionmark")
            }
        } footer: {
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("seerrAccounts.error")
            }
        }
        .toolbarTitleDisplayMode(.inline)
    }

    private var cancelItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", action: cancel)
        }
    }
}

extension SeerrAccountPickerView {
    struct Metrics {
        static let headerSpacing: CGFloat = 8
    }
}
