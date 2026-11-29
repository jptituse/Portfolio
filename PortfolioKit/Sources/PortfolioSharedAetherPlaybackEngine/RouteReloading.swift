import AetherEngine

/// What opening the file playing again on another route takes of AetherEngine
/// (`AetherPlaybackEngine.reopen(_:as:playing:)`), so it can be checked without one.
@MainActor
protocol RouteReloading: AnyObject {
    /// Opens what's playing again at the playhead, with `change` made to the options it plays on.
    @discardableResult
    func reloadAtCurrentPosition(applying change: (inout LoadOptions) -> Void) async throws -> SessionOptionCorrectionOutcome
    func play()
    func pause()
}

extension AetherEngine: RouteReloading {}
