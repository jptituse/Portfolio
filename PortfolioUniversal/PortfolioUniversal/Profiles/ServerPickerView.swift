import PortfolioSharedUI
import SwiftUI

/// "Someone Else"'s servers: the servers added here, where someone types their username, and Add Server.
struct ServerPickerView: View {
    let viewModel: ServerPickerViewModel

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
            ProfileTileView(name: String(localized: "Add Server")) {
                viewModel.addServer()
            } picture: {
                ProfileSymbolView(systemName: "plus")
            }
        }
        .task { await viewModel.loadIcons() }
    }
}
