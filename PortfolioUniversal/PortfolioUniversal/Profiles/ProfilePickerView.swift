import PortfolioSharedUI
import SwiftUI

/// "Who's Watching?": everyone on every server added here, signed in or not, then Someone Else. A
/// profile's context menu (a right click, or touching and holding) offers its settings, and deleting it
/// from this device, which asks first. On a Mac it's centered in the whole window, its empty toolbar
/// left out (the owner's ask: "the profile picker in macOS is not vertically centered because of a
/// navigation bar that should be empty and ignored").
struct ProfilePickerView: View {
    let viewModel: ProfilePickerViewModel

    @State private var deletion: ProfilePickerViewModel.Deletion?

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
                .contextMenu {
                    Button("Profile Settings", systemImage: "gearshape") {
                        Task { await viewModel.openSettings(tile.id) }
                    }
                    Button("Delete Profile", systemImage: "trash", role: .destructive) {
                        deletion = viewModel.deletion(of: tile.id)
                    }
                }
            }
            ProfileTileView(name: String(localized: "Someone Else")) {
                viewModel.someoneElse()
            } picture: {
                ProfileSymbolView(systemName: "person.fill.questionmark")
            }
        }
        .task { await viewModel.refresh() }
        .confirmationDialog(deletion?.title ?? "", isPresented: Binding { deletion != nil } set: { if !$0 { deletion = nil } },
                            titleVisibility: .visible, presenting: deletion) { deletion in
            Button("Delete Profile", role: .destructive) {
                Task { await viewModel.delete(deletion.id) }
            }
        } message: { deletion in
            Text(deletion.message)
        }
        #if os(macOS)
        .ignoresSafeArea(.container, edges: .top)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
    }
}
