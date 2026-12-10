import AetherEngine
import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedAetherPlaybackEngine

struct AetherPlaybackEngineTests {
    @Test(arguments: [
        (PlaybackPhase.idle, PlaybackStatus.idle),
        (.loading, .loading),
        (.playing, .playing),
        (.paused, .paused),
        (.ended, .ended),
    ])
    func reportsTheEnginesPhase(_ phase: PlaybackPhase, as status: PlaybackStatus) {
        #expect(AetherPlaybackEngine.status(for: phase) == status)
    }

    @Test(arguments: [PlaybackPhase.seeking, .rebuffering, .stalled(reconnecting: true), .stalled(reconnecting: false)])
    func reportsWaitingForMediaAsBuffering(_ phase: PlaybackPhase) {
        #expect(AetherPlaybackEngine.status(for: phase) == .buffering)
    }

    @Test func passesOnWhyItFailed() {
        #expect(AetherPlaybackEngine.status(for: .error("Source unavailable")) == .failed("Source unavailable"))
    }

    // MARK: Settings

    let source = PlaybackSource(url: URL(string: "https://example.com/film.mkv")!, httpHeaders: ["Authorization": "token"])

    @Test func playsAsTheyComeWithFELAndObjectAudioOff() {
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences())

        #expect(options.httpHeaders == ["Authorization": "token"])
        #expect(!options.preferDualLayerDolbyVision)
        #expect(options.objectAudioRendering == .off)
        #expect(!options.upscalesLowResolutionVideo)
        #expect(options.audioShaping == AudioShaping())
        #expect(options.audioDelaySeconds == 0)
    }

    @Test func handsOverASSAsTheFileHasItWithItsFonts() {
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences())

        #expect(options.preserveASSMarkup)
        #expect(!options.skipsContainerAttachments)
    }

    @Test(arguments: [(DolbyVisionFEL.full, DualLayerRoute.softwareHost), (.fullThroughAVPlayer, .avPlayerOutput)])
    func composesFELOnTheRouteChosen(_ fel: DolbyVisionFEL, _ route: DualLayerRoute) {
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences(dolbyVisionFEL: fel))

        #expect(options.preferDualLayerDolbyVision)
        #expect(options.dualLayerRoute == route)
    }

    @Test(arguments: [
        (SpeakerLayout.l512, SpatialSpeakerLayout.l512), (.l514, .l514), (.l712, .l712), (.l714, .l714), (.l916, .l916),
    ])
    func rendersObjectAudioForTheSpeakersChosen(_ layout: SpeakerLayout, _ engineLayout: SpatialSpeakerLayout) {
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences(objectAudioLayout: layout))

        #expect(options.objectAudioRendering == .render(engineLayout))
    }

    @Test func shapesTheSoundAndMovesItInTime() {
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences(
            upscalesLowResolution: true,
            enhancesDialogue: true,
            downmixesToStereo: true,
            audioDelay: .milliseconds(-150)
        ))

        #expect(options.upscalesLowResolutionVideo)
        #expect(options.audioShaping == AudioShaping(maxChannels: 2, dialogueGainDB: 6))
        #expect(abs(options.audioDelaySeconds + 0.15) < 1e-9)
    }

    @Test func reducesLoudSoundsKeepingSettingsShaping() {
        let preferences = PlaybackPreferences(enhancesDialogue: true, downmixesToStereo: true)

        let options = AetherPlaybackEngine.options(for: source, preferences, reducesLoudSounds: true)

        #expect(options.audioShaping == AudioShaping(maxChannels: 2, dialogueGainDB: 6, compressor: .night))
        #expect(AetherPlaybackEngine.audioShaping(PlaybackPreferences(), reducesLoudSounds: false) == AudioShaping())
    }

    // MARK: Changing them while playing

    @Test(arguments: [
        PlaybackPreferences(dolbyVisionFEL: .full),
        PlaybackPreferences(objectAudioLayout: .l714),
        PlaybackPreferences(upscalesLowResolution: true),
    ])
    func opensTheFileAgainForTheRoutesSettings(_ changed: PlaybackPreferences) {
        #expect(AetherPlaybackEngine.reopens(from: PlaybackPreferences(), to: changed))
    }

    @Test(arguments: [
        PlaybackPreferences(enhancesDialogue: true),
        PlaybackPreferences(downmixesToStereo: true),
        PlaybackPreferences(audioDelay: .milliseconds(100)),
        // Only while the sound is converted (`reopensForBridge`).
        PlaybackPreferences(losslessAudio: .on),
    ])
    func changesTheSoundInWhatsOpen(_ changed: PlaybackPreferences) {
        #expect(!AetherPlaybackEngine.reopens(from: PlaybackPreferences(), to: changed))
    }

    @Test(arguments: [false, true])
    @MainActor
    func reopensAtThePlayheadOnTheNewRoutePlayingOrPausedAsItWas(_ playing: Bool) async throws {
        let engine = FakeRouteReloading(options: AetherPlaybackEngine.options(
            for: source, PlaybackPreferences(enhancesDialogue: true, audioDelay: .milliseconds(50)), reducesLoudSounds: true
        ))
        engine.options.preferredAudioLanguages = ["spa"]
        let before = engine.options

        try await AetherPlaybackEngine.reopen(
            engine, as: PlaybackPreferences(dolbyVisionFEL: .fullThroughAVPlayer, objectAudioLayout: .l512, upscalesLowResolution: true),
            outputChannels: 2
        ) { playing }

        // Opened again where it is, rather than loaded anew, so the engine keeps its tracks and subtitles.
        #expect(engine.reloads == 1)
        #expect(engine.options.preferDualLayerDolbyVision)
        #expect(engine.options.dualLayerRoute == .avPlayerOutput)
        #expect(engine.options.objectAudioRendering == .render(.l512))
        #expect(engine.options.upscalesLowResolutionVideo)
        // The sound as it was shaped and moved, and the rest as it was.
        #expect(engine.options.audioShaping == before.audioShaping)
        #expect(engine.options.audioDelaySeconds == before.audioDelaySeconds)
        #expect(engine.options.preferredAudioLanguages == ["spa"])
        #expect(engine.options.httpHeaders == before.httpHeaders)
        #expect(engine.transport == [playing ? "play" : "pause"])
    }

    @Test @MainActor func leavesPlaybackToWhatOpenedMeanwhile() async throws {
        let engine = FakeRouteReloading(options: AetherPlaybackEngine.options(for: source, PlaybackPreferences()))

        try await AetherPlaybackEngine.reopen(engine, as: PlaybackPreferences(dolbyVisionFEL: .full), outputChannels: 2) { nil }

        #expect(engine.reloads == 1)
        #expect(engine.transport.isEmpty)
    }

    // MARK: Lossless Audio

    @Test(arguments: [
        (LosslessAudio.automatic, 8, AudioBridgeMode.lossless),
        (.automatic, 6, .lossless),
        (.automatic, 2, .surroundCompat),
        (.on, 2, .lossless),
        (.on, 8, .lossless),
        (.off, 8, .surroundCompat),
        (.off, 2, .surroundCompat),
    ])
    func convertsSoundLosslesslyAsLosslessAudioSays(_ lossless: LosslessAudio, outputChannels: Int, _ mode: AudioBridgeMode) {
        #expect(AetherPlaybackEngine.bridgeMode(for: lossless, outputChannels: outputChannels) == mode)
        let options = AetherPlaybackEngine.options(for: source, PlaybackPreferences(losslessAudio: lossless), outputChannels: outputChannels)
        #expect(options.audioBridgeMode == mode)
    }

    @Test func automaticIsTheDefault() {
        #expect(PlaybackPreferences().losslessAudio == .automatic)
    }

    @Test func opensTheFileAgainForAnotherBridgeOnlyWhileItConvertsTheSound() {
        #expect(AetherPlaybackEngine.reopensForBridge(to: .lossless, from: .surroundCompat, delivery: .bridged))
        #expect(AetherPlaybackEngine.reopensForBridge(to: .surroundCompat, from: .lossless, delivery: .bridged))
        // The same bridge, after another setting or another TV that comes to the same.
        #expect(!AetherPlaybackEngine.reopensForBridge(to: .lossless, from: .lossless, delivery: .bridged))
        // Sound played as it is, or decoded, has no bridge; nothing open has nothing to change.
        for delivery in [AudioDelivery.streamCopy, .decoded, .playerManaged, .none] {
            #expect(!AetherPlaybackEngine.reopensForBridge(to: .lossless, from: .surroundCompat, delivery: delivery))
        }
        #expect(!AetherPlaybackEngine.reopensForBridge(to: .lossless, from: nil, delivery: .bridged))
    }

    @Test @MainActor func reopensWithTheBridgeLosslessAudioSaysForTheOutput() async throws {
        let engine = FakeRouteReloading(options: AetherPlaybackEngine.options(for: source, PlaybackPreferences(), outputChannels: 2))
        #expect(engine.options.audioBridgeMode == .surroundCompat)

        // A receiver taking 7.1 comes on.
        try await AetherPlaybackEngine.reopen(engine, as: PlaybackPreferences(), outputChannels: 8) { true }

        #expect(engine.options.audioBridgeMode == .lossless)
        #expect(engine.transport == ["play"])
    }
}

/// Opens nothing: records each reopen's options, and whether it was told to play or pause.
@MainActor
final class FakeRouteReloading: RouteReloading {
    var options: LoadOptions
    private(set) var reloads = 0
    private(set) var transport: [String] = []

    init(options: LoadOptions) {
        self.options = options
    }

    func reloadAtCurrentPosition(applying change: (inout LoadOptions) -> Void) async throws -> SessionOptionCorrectionOutcome {
        reloads += 1
        change(&options)
        return SessionOptionCorrectionOutcome(applied: [], sessionOwned: [], rebuilt: true)
    }

    func play() {
        transport.append("play")
    }

    func pause() {
        transport.append("pause")
    }
}
