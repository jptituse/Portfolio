import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// An engine that opens anything at once and plays it, going wherever it's asked to seek, for the
/// player's controls.
@MainActor
@Observable
final class StubPlaybackEngine: PlaybackEngine {
    var status: PlaybackStatus = .idle
    var currentTime: Duration = .zero
    var duration: Duration = .zero
    var surface: AnyView { AnyView(EmptyView()) }
    var subtitles: AnyView { AnyView(EmptyView()) }
    var statistics = PlaybackStatistics.none
    var liveStatistics: PlaybackStatistics.Live?
    var volume: Double = 1

    func load(_ source: PlaybackSource, startingAt position: Duration) async throws {
        currentTime = position
        status = .paused
    }

    func play() { status = .playing }
    func pause() { status = .paused }
    func seek(to position: Duration) async { currentTime = position }
    func selectAudioTrack(_ track: MediaTrack) {}
    func selectSubtitleTrack(_ track: MediaTrack?) {}
    func setReducesLoudSounds(_ reduces: Bool) {}
    func setPreferences(_ preferences: PlaybackPreferences) {}
    func stop() { status = .idle }
}

/// Waits for `condition`, for far longer than these tests need.
@MainActor
func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}
