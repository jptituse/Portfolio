import Foundation
import PortfolioSharedUI

/// The player that's up. Its identity stays as Up Next hands the engine to the next episode's player,
/// so the cover stays up as the successor takes its place (`fadesIn`), as on the TV.
struct PlayerPresentation: Identifiable {
    var id = UUID()
    let player: PlayerViewModel
    var fadesIn = false
}
