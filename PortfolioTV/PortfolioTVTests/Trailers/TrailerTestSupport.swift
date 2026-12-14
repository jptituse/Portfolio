import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// An engine that opens anything at once and plays it until a test says it has ended, for trailers.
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
    private(set) var loads = 0

    func load(_ source: PlaybackSource, startingAt position: Duration) async throws {
        loads += 1
        status = .paused
    }

    func play() { status = .playing }
    func pause() { status = .paused }
    func seek(to position: Duration) async {}
    func selectAudioTrack(_ track: MediaTrack) {}
    func selectSubtitleTrack(_ track: MediaTrack?) {}
    func setReducesLoudSounds(_ reduces: Bool) {}
    func setPreferences(_ preferences: PlaybackPreferences) {}
    func stop() { status = .idle }
}

/// Trailers in `engine`, every item having one, which note each lookup.
@MainActor
final class TrailerTestSetup {
    let engine = StubPlaybackEngine()
    private(set) var lookups: [MediaItem.ID] = []
    private(set) var trailers: TrailerPreviews!

    init() {
        let source = PlaybackSource(url: URL(string: "http://server.test/Videos/trailer/stream")!)
        trailers = TrailerPreviews(
            findSource: { [unowned self] item in
                lookups.append(item.id)
                return source
            },
            makeEngine: { [unowned self] in engine }
        )
    }
}

/// Waits for `condition`, for far longer than these tests' short delays.
@MainActor
func waitForTrailer(_ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}
