import PortfolioSharedPlaybackEngine
import SwiftUI

/// Picture in Picture, where the system's player has it: the picture plays on in the system's window,
/// over other apps and the rest of the app, as the player goes (`MainNavigationViewModel`). Dimmed while
/// the window can't open, such as before the picture shows.
struct PictureInPictureButton: View {
    let pictureInPicture: PictureInPicture

    var body: some View {
        Button("Picture in Picture", systemImage: "pip.enter", action: pictureInPicture.start)
            .disabled(!pictureInPicture.isPossible)
            .accessibilityIdentifier("player.pictureInPicture")
    }
}
