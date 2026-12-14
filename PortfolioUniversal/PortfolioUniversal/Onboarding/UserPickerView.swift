import PortfolioSharedUI
import SwiftUI

/// The users the server lists, then Someone Else for those it hides.
struct UserPickerView: View {
    let viewModel: UserPickerViewModel

    var body: some View {
        ProfileTilesView {
            Text(viewModel.title)
                .font(.app(.largeTitle))
                .bold()
        } content: {
            ForEach(viewModel.tiles) { tile in
                ProfileTileView(name: tile.name, detail: tile.detail) {
                    viewModel.pick(tile.id)
                } picture: {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                }
            }
            ProfileTileView(name: String(localized: "Someone Else")) {
                viewModel.pickSomeoneElse()
            } picture: {
                ProfileSymbolView(systemName: "person.fill.questionmark")
            }
        }
        .toolbarTitleDisplayMode(.inline)
    }
}
