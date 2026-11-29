import SwiftUI

/// Tells the app coming back from the background, as its scene becomes active again, from a moment's
/// interruption, such as a system alert or the volume showing, which only makes it inactive.
struct BackgroundReturn {
    private var hasBeenInBackground = false

    /// Notes the scene's new phase, and says whether it's active again after being in the background.
    mutating func phaseChanged(to phase: ScenePhase) -> Bool {
        if phase == .background {
            hasBeenInBackground = true
        } else if phase == .active, hasBeenInBackground {
            hasBeenInBackground = false
            return true
        }
        return false
    }
}
