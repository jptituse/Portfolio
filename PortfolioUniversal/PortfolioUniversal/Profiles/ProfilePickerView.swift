import PortfolioSharedUI
import SwiftUI

/// "Who's Watching?": everyone on every server added here, signed in or not, then Someone Else.
struct ProfilePickerView: View {
    let viewModel: ProfilePickerViewModel

    var body: some View {
        ProfileTilesView {
            Text("Who's Watching?")
                .font(.app(.largeTitle))
                .bold()
        } content: {
            ForEach(viewModel.tiles) { tile in
                ProfileTileView(name: tile.name, detail: tile.detail, isBusy: viewModel.isOpening(tile.id)) {
                    Task { await viewModel.open(tile.id) }
                } picture: {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                }
            }
            ProfileTileView(name: String(localized: "Someone Else")) {
                viewModel.someoneElse()
            } picture: {
                ProfileSymbolView(systemName: "person.fill.questionmark")
            }
        }
        .task { await viewModel.refresh() }
    }
}
