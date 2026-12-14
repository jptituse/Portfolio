import Foundation
import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import SwiftUI

/// A `PlaybackEngine` that records what it's asked to do, and plays nothing.
@MainActor
@Observable
final class FakePlaybackEngine: PlaybackEngine {
    var status: PlaybackStatus = .idle
    /// Where playback is. Reading it notes that it has been read since it was last set, as a player
    /// following it does (`waitUntilTimeIsRead(for:)`).
    var currentTime: Duration {
        get {
            isTimeRead = true
            return time
        }
        set {
            isTimeRead = false
            time = newValue
        }
    }
    private var time: Duration = .zero
    @ObservationIgnored private var isTimeRead = true
    var duration: Duration = .zero
    var surface: AnyView { AnyView(EmptyView()) }
    var subtitles: AnyView { AnyView(EmptyView()) }
    var statistics = PlaybackStatistics.none
    var liveStatistics: PlaybackStatistics.Live?
    var volume: Double = 1

    /// Waits until something has read `currentTime` since it was last set, as a player following it
    /// does once it hears it has changed, for up to `timeout`. On a busy machine that can take longer
    /// than a few turns of the main actor.
    func waitUntilTimeIsRead(for timeout: Duration = .milliseconds(500)) async {
        let deadline = ContinuousClock.now + timeout
        while !isTimeRead, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// What it was asked to open, and from where.
    private(set) var loads: [(source: PlaybackSource, position: Duration)] = []
    private(set) var isPlaying = false
    /// The tracks it was asked to switch to, in order; nil for subtitles off.
    private(set) var audioTrackChoices: [MediaTrack.ID] = []
    private(set) var subtitleTrackChoices: [MediaTrack.ID?] = []
    private(set) var reducesLoudSounds = false
    /// How it was asked to play from then on, in order.
    private(set) var preferenceChanges: [PlaybackPreferences] = []
    private(set) var isStopped = false
    /// Thrown from `load`, as an engine that can't open the source would, also saying it failed.
    var loadFailure: String?
    /// Whether it comes out of a seek playing, as AetherEngine can.
    var playsAfterSeeking = false
    /// Where it was asked to seek to, in order.
    private(set) var seeks: [Duration] = []
    /// Whether it lets go of seeks, staying where it is, as AetherEngine does of one made just as it
    /// starts playing.
    var ignoresSeeks = false
    /// Holds `load` until `finishLoading()`, saying it's paused meanwhile, as AetherEngine does while the
    /// TV switches modes.
    var holdsLoad = false
    private var heldLoad: CheckedContinuation<Void, Never>?

    func finishLoading() {
        heldLoad?.resume()
        heldLoad = nil
    }

    func load(_ source: PlaybackSource, startingAt position: Duration) async throws {
        loads.append((source, position))
        status = .loading
        if let loadFailure {
            status = .failed(loadFailure)
            throw URLError(.cannotDecodeContentData)
        }
        if holdsLoad {
            status = .paused
            await withCheckedContinuation { heldLoad = $0 }
        }
        // Open, it waits to be told to play.
        isPlaying = false
        status = .paused
    }

    func play() {
        isPlaying = true
        status = .playing
    }

    func pause() {
        isPlaying = false
        status = .paused
    }

    func selectAudioTrack(_ track: MediaTrack) {
        audioTrackChoices.append(track.id)
    }

    func selectSubtitleTrack(_ track: MediaTrack?) {
        subtitleTrackChoices.append(track?.id)
    }

    func setReducesLoudSounds(_ reduces: Bool) {
        reducesLoudSounds = reduces
    }

    func setPreferences(_ preferences: PlaybackPreferences) {
        preferenceChanges.append(preferences)
    }

    func seek(to position: Duration) async {
        seeks.append(position)
        guard !ignoresSeeks else { return }
        currentTime = position
        if playsAfterSeeking { status = .playing }
    }

    func stop() {
        isStopped = true
        status = .idle
    }
}
