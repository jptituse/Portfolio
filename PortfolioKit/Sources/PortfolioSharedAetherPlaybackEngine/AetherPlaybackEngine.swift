import AetherEngine
import AVFAudio
import AVFoundation
import AVKit
import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// A `PlaybackEngine` that plays through AetherEngine, the one type outside this module that knows it.
/// It mirrors the engine's Combine state as observable properties, and draws the subtitles AetherEngine
/// leaves to its host (`SubtitlesView`).
///
/// One engine per player: AetherEngine binds to one surface, and `stop()` tears its session down.
///
/// On tvOS, AetherEngine lets go of the video as the app goes to the background, so nothing it holds is
/// wedged through a suspension, and leaves opening it again to its host: this opens it again at the
/// playhead once the app is back (`reloadAtCurrentPosition()`), playing or paused as it was last asked.
/// Without it, coming back to a movie left it never loading. While Picture in Picture's window is open
/// it keeps everything, so there's nothing to open again.
///
/// On iPhone, iPad and Mac a player's engine has Picture in Picture (`pictureInPicture`), on whichever
/// layer AetherEngine draws the picture on: the `AVPlayerLayer` of a file it hands AVPlayer, or the
/// sample-buffer layer it decodes into itself (`AetherPlaybackEngine+PictureInPicture.swift`).
@MainActor
@Observable
public final class AetherPlaybackEngine: PlaybackEngine {
    public private(set) var status: PlaybackStatus = .idle
    public private(set) var currentTime: Duration = .zero
    public private(set) var duration: Duration = .zero
    public private(set) var statistics = PlaybackStatistics.none
    public private(set) var liveStatistics: PlaybackStatistics.Live?

    @ObservationIgnored private let engine: AetherEngine
    /// The picture's size, from probing what's open: the engine publishes none.
    @ObservationIgnored private var videoSize: (width: Int, height: Int)?
    /// How many loads are opening a source, the last asked for taking the others' place: meanwhile the
    /// session the engine has ready isn't the source's yet.
    @ObservationIgnored private var openings = 0
    private var isOpening: Bool { openings > 0 }
    /// What each Profile 7 file's enhancement layer holds, by `fileKey(for:)`, probed once per file however
    /// often it's opened, and the files being probed.
    @ObservationIgnored private var enhancementLayerKinds: [String: PlaybackStatistics.Video.EnhancementLayer.Kind] = [:]
    @ObservationIgnored private var probingEnhancementLayers: Set<String> = []
    @ObservationIgnored private var receivedBitrate = ReceivedBitrate()
    /// The route `receivedBitrate` counts the bytes of, since each counts them its own way.
    @ObservationIgnored private var receivedBitrateRoute = VideoRoute.none
    @ObservationIgnored private let subtitlesViewModel: SubtitlesViewModel
    @ObservationIgnored private var mirroring: [Task<Void, Never>] = []
    /// How this device plays, as Settings had it when the player opened, and as its menus change it.
    @ObservationIgnored private var preferences: PlaybackPreferences
    /// What's open, for which of the engine's tracks its tracks are.
    @ObservationIgnored private var source: PlaybackSource?
    @ObservationIgnored private var reducesLoudSounds = false
    /// Where playback was while the engine rebuilds itself at the playhead, and when the hold gives up.
    @ObservationIgnored private var rebuildHold: RebuildHold?
    @ObservationIgnored private var rebuildTimeout: Task<Void, Never>?
    /// Whether it was last asked to play rather than pause, which opening again keeps: AetherEngine,
    /// left to itself, plays.
    @ObservationIgnored private var playsWhenOpen = false
    /// Whether the app went to the background with something open, so the engine has let go of it.
    @ObservationIgnored private var isBackgrounded = false
    /// How many reopens (`reopen(_:)`) are on their way.
    @ObservationIgnored private var reopenings = 0
    /// How what's open converts sound it can't pass on as it is, as it was opened with, or nil with
    /// nothing open.
    @ObservationIgnored private var openBridgeMode: AudioBridgeMode?
    @ObservationIgnored private var lifecycleObservers: [any NSObjectProtocol] = []
    /// Whether it plays previews, such as trailers while browsing (`init(previewing:)`).
    @ObservationIgnored private let isPreview: Bool
    /// The engine's numbers for a preview's subtitle files, added once it's open, by the source's.
    @ObservationIgnored private var previewSubtitleIDs: [MediaTrack.ID: Int] = [:]
    /// A preview's one view of AetherEngine's, bound for the engine's whole life (`PreviewSurface`).
    @ObservationIgnored private var previewView: AetherPlayerView?
    /// Picture in Picture for a player's picture, on iPhone, iPad and Mac; never for previews.
    @ObservationIgnored public private(set) var pictureInPicture: PictureInPicture?
    /// What `pictureInPicture`'s controller was made for: AetherEngine's sample-buffer source, or the
    /// `AVPlayerLayer` it hands AVPlayer.
    @ObservationIgnored private var pictureInPictureContent: AnyObject?

    /// - Parameter preferences: how this device plays, as Settings has it when the player opens.
    /// - Throws: if AetherEngine can't start, such as when its audio session is unavailable.
    public convenience init(preferences: PlaybackPreferences = PlaybackPreferences()) throws {
        try self.init(preferences: preferences, isPreview: false)
    }

    /// An engine for previews, such as trailers playing in cards while browsing: it never changes the
    /// TV's mode (`DisplayCriteriaOwner.host`, which writes no display criteria), since a switch took the
    /// TV 2.5 to 2.9 s, blacking the screen out, and would happen while browsing; its picture covers the
    /// view it's drawn in, as a card's art does, never stretched, cropping what runs past it evenly about
    /// its middle (`PreviewSurface`); and it plays as playback's defaults have it, not Settings' choices
    /// for the player.
    ///
    /// - Throws: as `init(preferences:)`.
    public static func previewing() throws -> AetherPlaybackEngine {
        let preview = try AetherPlaybackEngine(preferences: PlaybackPreferences(), isPreview: true)
        preview.engine.videoGravity = .resizeAspectFill
        let view = AetherPlayerView(frame: CGRect(origin: .zero, size: PreviewSurface.size))
        preview.engine.bind(view: view)
        preview.previewView = view
        return preview
    }

    private init(preferences: PlaybackPreferences, isPreview: Bool) throws {
        self.preferences = preferences
        self.isPreview = isPreview
        engine = try AetherEngine()
        // Nothing here moves subtitles in time, so the engine needn't keep pictures it has drawn.
        engine.maximumSubtitleOffsetSeconds = 0
        subtitlesViewModel = SubtitlesViewModel(engine: engine)
        mirroring = [
            Task { [weak self, engine] in
                for await phase in engine.$playbackPhase.values { self?.status = Self.status(for: phase) }
            },
            Task { [weak self, engine] in
                for await seconds in engine.clock.$currentTime.values { self?.clockMoved(to: .seconds(seconds)) }
            },
            Task { [weak self, engine] in
                for await seconds in engine.$duration.values {
                    // Rebuilding, it doesn't know for a moment.
                    if seconds > 0 || self?.rebuildHold == nil { self?.duration = .seconds(seconds) }
                }
            },
            Task { [weak self, engine] in
                for await _ in Self.statisticsChanges(of: engine).values { self?.updateStatistics() }
            },
            Task { [weak self, engine] in
                for await telemetry in engine.diagnostics.$liveTelemetry.values { self?.updateLiveStatistics(telemetry) }
            },
            Task { [weak self, engine] in
                // Sound that starts being converted, such as on another audio track, may need another bridge.
                for await delivery in engine.$audioDelivery.values { self?.reconcileBridgeMode(delivery: delivery) }
            },
        ]
        setUpPictureInPicture()
        let center = NotificationCenter.default
        #if !os(macOS)
        lifecycleObservers = [
            // Another TV, receiver or soundbar may play more or fewer channels.
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reconcileBridgeMode() }
            },
        ]
        #endif
        #if canImport(UIKit)
        let background = UIApplication.didEnterBackgroundNotification
        let active = UIApplication.didBecomeActiveNotification
        lifecycleObservers += [
            center.addObserver(forName: background, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.enteredBackground() }
            },
            center.addObserver(forName: active, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.becameActive() }
            },
        ]
        #endif
    }

    /// The engine's name and version, for About.
    public nonisolated static let about = (name: "AetherEngine", version: AetherEngine.version)

    isolated deinit {
        mirroring.forEach { $0.cancel() }
        lifecycleObservers.forEach(NotificationCenter.default.removeObserver)
    }

    public var surface: AnyView {
        if let previewView { return AnyView(PreviewSurface(view: previewView)) }
        return AnyView(AetherPlayerSurface(engine: engine))
    }

    public var subtitles: AnyView {
        AnyView(SubtitlesView(viewModel: subtitlesViewModel))
    }

    public var volume: Double {
        get { Double(engine.volume) }
        set { engine.volume = Float(min(max(newValue, 0), 1)) }
    }

    /// Opens `source` with its subtitle files, on its audio track: the file's tracks are only known once
    /// it's open, so it opens on that track's language, then switches if that picked another.
    public func load(_ source: PlaybackSource, startingAt position: Duration) async throws {
        endRebuildHold()
        previewSubtitleIDs = [:]
        subtitlesViewModel.sourceOpening()
        self.source = source
        playsWhenOpen = false
        openings += 1
        // This load's opening ends before a reopen for settings changed meanwhile, which waits for it.
        var hasOpened = false
        defer {
            if !hasOpened { openings -= 1 }
            subtitlesViewModel.sourceOpened()
            updateStatistics()
        }
        // The stream as the server sends it now, the rest as last known until it's open.
        updateStatistics()
        receivedBitrate.reset()
        let opensWith = preferences
        var options = Self.options(for: source, preferences, reducesLoudSounds: reducesLoudSounds, outputChannels: outputChannels)
        if isPreview { options.displayCriteriaOwner = .host }
        openBridgeMode = options.audioBridgeMode
        let subtitleFiles = TrackNumbering.subtitleFiles(in: source).map { file in
            ExternalSubtitleTrack(
                url: file.url,
                name: file.track.title,
                language: file.track.language,
                isForced: file.track.isForced,
                isDefault: file.track.isDefault
            )
        }
        // A preview's are added once it's open, so AetherEngine hands them over as cues to draw over its card
        // (`subtitlesPlacement`), never AVPlayer drawing them into a stream the server makes, in a picture
        // scaled to cover the card (AetherEngine's `addExternalSubtitleTrack`, overlay only).
        options.externalSubtitles = isPreview ? [] : subtitleFiles
        // A stream the server makes carries only the audio it was asked for.
        let audio = source.method == .directPlay ? source.playingAudioTrack : nil
        if let language = audio?.language {
            options.preferredAudioLanguages = [language]
        }
        let probe = try await engine.load(url: source.url, startPosition: position > .zero ? position.inSeconds : nil, options: options)
        videoSize = probe.flatMap { probe in
            probe.videoWidth > 0 && probe.videoHeight > 0 ? (Int(probe.videoWidth), Int(probe.videoHeight)) : nil
        }
        subtitlesViewModel.videoSize = videoSize.map { CGSize(width: $0.width, height: $0.height) }
        if let audio, let id = engineTrackID(for: audio), id != engine.activeAudioTrackIndex {
            holdTime(at: position)
            engine.selectAudioTrack(index: id)
        }
        if isPreview {
            previewSubtitleIDs = zip(TrackNumbering.subtitleFiles(in: source), subtitleFiles).reduce(into: [:]) { ids, file in
                ids[file.0.track.id] = engine.addExternalSubtitleTrack(file.1).id
            }
        }
        selectSubtitleTrack(source.showingSubtitleTrack)
        openings -= 1
        hasOpened = true
        // Changed while it opened: the engine took the sound's from its options, but not the rest.
        if source.method == .directPlay, Self.reopens(from: opensWith, to: preferences) {
            reopen(source)
        } else {
            reconcileBridgeMode()
        }
    }

    /// How AetherEngine opens `source` as `preferences` say, and Reduce Loud Sounds if it's on.
    ///
    /// - Dolby Vision FEL composes Profile 7 from both its layers (`preferDualLayerDolbyVision`) on the
    ///   engine's own decoder, or with AVPlayer decoding the base layer. Without it, Profile 7 plays as
    ///   single-layer 8.1 without its enhancement layer.
    /// - Object audio renders TrueHD Atmos and DTS:X for the speakers, which tvOS sends to the receiver
    ///   as Dolby MAT. Without it, it becomes lossy E-AC-3 5.1 without heights.
    /// - Enhancing dialogue, mixing down to stereo and reducing loud sounds shape decoded audio, so audio
    ///   that would pass through as it is (Atmos, lossless) is decoded, and object audio isn't rendered
    ///   meanwhile.
    /// - Lossless Audio converts sound AVPlayer can't take as it is (DTS, DTS-HD MA, TrueHD, PCM) to FLAC,
    ///   up to 7.1, rather than to E-AC-3 5.1 (`bridgeMode(for:outputChannels:)`).
    nonisolated static func options(
        for source: PlaybackSource,
        _ preferences: PlaybackPreferences,
        reducesLoudSounds: Bool = false,
        outputChannels: Int = 2
    ) -> LoadOptions {
        var options = LoadOptions(httpHeaders: source.httpHeaders)
        // ASS cues as their raw event lines, for libass to draw as the file has them, and for the
        // caption style to tell their words from their tags and drawings (`SubtitlesViewModel`).
        options.preserveASSMarkup = true
        setRoute(of: &options, as: preferences, outputChannels: outputChannels)
        options.audioShaping = audioShaping(preferences, reducesLoudSounds: reducesLoudSounds)
        options.audioDelaySeconds = preferences.audioDelay.inSeconds
        return options
    }

    /// Sets what `preferences` say of Dolby Vision FEL, object audio, upscaling and Lossless Audio in
    /// `options`, for a TV or receiver playing `outputChannels`: the engine chooses its route by them as
    /// it opens a file, so only opening it again changes them.
    nonisolated static func setRoute(of options: inout LoadOptions, as preferences: PlaybackPreferences, outputChannels: Int) {
        options.audioBridgeMode = bridgeMode(for: preferences.losslessAudio, outputChannels: outputChannels)
        switch preferences.dolbyVisionFEL {
        case .off:
            options.preferDualLayerDolbyVision = false
        case .full:
            options.preferDualLayerDolbyVision = true
            options.dualLayerRoute = .softwareHost
        case .fullThroughAVPlayer:
            options.preferDualLayerDolbyVision = true
            options.dualLayerRoute = .avPlayerOutput
        }
        options.objectAudioRendering = preferences.objectAudioLayout.map { .render(speakerLayout(for: $0)) } ?? .off
        options.upscalesLowResolutionVideo = preferences.upscalesLowResolution
    }

    /// Whether playing as `new` says, rather than `old`, takes opening the file again: the picture's or
    /// object audio's settings changed (`setRoute(of:as:outputChannels:)`). The sound's shaping and
    /// delay change in what's open, and Lossless Audio opens it again only where it converts the sound
    /// (`reopensForBridge(to:from:delivery:)`).
    nonisolated static func reopens(from old: PlaybackPreferences, to new: PlaybackPreferences) -> Bool {
        old.dolbyVisionFEL != new.dolbyVisionFEL
            || old.objectAudioLayout != new.objectAudioLayout
            || old.upscalesLowResolution != new.upscalesLowResolution
    }

    /// How sound AVPlayer can't take as it is is converted, as Lossless Audio says, for a TV or receiver
    /// playing `outputChannels`: lossless (FLAC, up to 7.1) or as E-AC-3 5.1, which a soundbar behind a
    /// TV's older ARC connection still plays in surround. Automatic goes lossless where the output takes
    /// more than two channels, as `AVAudioSession.maximumOutputNumberOfChannels` says from what the TV or
    /// receiver reports over HDMI. A TV can report more than its ARC soundbar takes, which then plays
    /// lossless sound in stereo: AetherEngine can't tell either (AE#794), which is what Off is for.
    nonisolated static func bridgeMode(for lossless: LosslessAudio, outputChannels: Int) -> AudioBridgeMode {
        switch lossless {
        case .automatic: outputChannels > 2 ? .lossless : .surroundCompat
        case .on: .lossless
        case .off: .surroundCompat
        }
    }

    /// Whether what's open, converting its sound `open` (nil with nothing open), opens again to convert it
    /// `wanted`: only while the sound is converted (`delivery`). Sound played as it is, or decoded, has
    /// no bridge to change.
    nonisolated static func reopensForBridge(to wanted: AudioBridgeMode, from open: AudioBridgeMode?, delivery: AudioDelivery) -> Bool {
        guard let open, delivery == .bridged else { return false }
        return wanted != open
    }

    /// How many channels the TV or receiver says it plays, which Lossless Audio's Automatic goes by.
    private var outputChannels: Int {
        #if os(macOS)
        // A Mac has no audio session to ask, and mixes the sound it's given down to its speakers or
        // headphones itself, with no link like a TV's older ARC that takes only stereo: so lossless.
        8
        #else
        AVAudioSession.sharedInstance().maximumOutputNumberOfChannels
        #endif
    }

    nonisolated static func speakerLayout(for layout: SpeakerLayout) -> SpatialSpeakerLayout {
        switch layout {
        case .l512: .l512
        case .l514: .l514
        case .l712: .l712
        case .l714: .l714
        case .l916: .l916
        }
    }

    /// How much Enhance Dialogue raises the dialogue, in dB: half the most the engine allows, past which
    /// a centre channel starts to sound like a separate speaker.
    nonisolated static let dialogueGain = AudioShaping.maxDialogueGainDB / 2

    public func play() {
        playsWhenOpen = true
        engine.play()
    }

    public func pause() {
        playsWhenOpen = false
        engine.pause()
    }

    public func seek(to position: Duration) async {
        endRebuildHold()
        await engine.seek(to: position.inSeconds)
    }

    /// Switches to `track`, which AetherEngine does by opening the file again at the playhead.
    public func selectAudioTrack(_ track: MediaTrack) {
        guard let id = engineTrackID(for: track), id != engine.activeAudioTrackIndex else { return }
        holdTime(at: currentTime)
        engine.selectAudioTrack(index: id)
    }

    public func selectSubtitleTrack(_ track: MediaTrack?) {
        guard let track, let id = previewSubtitleIDs[track.id] ?? engineTrackID(for: track) else {
            if engine.activeSubtitleTrackIndex != nil { engine.clearSubtitle() }
            return
        }
        guard id != engine.activeSubtitleTrackIndex else { return }
        engine.selectSubtitleTrack(index: id)
    }

    /// Compresses the audio with AetherEngine's night-mode preset, which decodes audio it would otherwise
    /// pass through as it is (Dolby Atmos and lossless audio among it) while it's on. Changing it reopens
    /// the audio, for about a second. AVPlayer owns the audio of a stream the server makes, so it waits for
    /// a file played as it is.
    public func setReducesLoudSounds(_ reduces: Bool) {
        // The engine opens a file it plays as it is again at the playhead to change it.
        if reduces != reducesLoudSounds, source?.method == .directPlay { holdTime(at: currentTime) }
        reducesLoudSounds = reduces
        engine.setAudioShaping(Self.audioShaping(preferences, reducesLoudSounds: reduces))
    }

    /// Plays on as `preferences` say, in a file played as it is, holding the time where playback is
    /// whenever the engine rebuilds itself to do it:
    /// - Enhance Dialogue and Downmix to Stereo reshape the sound, which AetherEngine does by opening
    ///   the file again at the playhead (`setAudioShaping`).
    /// - Audio Delay moves the sound, by a seek to the playhead on the engine's own decoder and by
    ///   opening the file again where AVPlayer plays it (`setAudioDelay`).
    /// - Dolby Vision FEL, object audio and upscaling choose the engine's route, so they open the file
    ///   again at the playhead with them (`reopen(_:)`).
    /// - Lossless Audio opens the file again at the playhead only while its sound is converted, and only
    ///   if the conversion changes (`reconcileBridgeMode(delivery:)`).
    ///
    /// A stream the server makes has none of it to change: AVPlayer owns its picture and sound, and it
    /// carries no Dolby Vision. Each applies from the next file played as it is.
    public func setPreferences(_ preferences: PlaybackPreferences) {
        let old = self.preferences
        guard preferences != old else { return }
        self.preferences = preferences
        guard let opened = source, opened.method == .directPlay else { return }
        let shaping = Self.audioShaping(preferences, reducesLoudSounds: reducesLoudSounds)
        if shaping != Self.audioShaping(old, reducesLoudSounds: reducesLoudSounds) {
            if !isOpening { holdTime(at: currentTime) }
            engine.setAudioShaping(shaping)
        }
        if preferences.audioDelay != old.audioDelay {
            if !isOpening, engine.videoRoute != .software { holdTime(at: currentTime) }
            engine.setAudioDelay(preferences.audioDelay.inSeconds)
        }
        // A file still opening is opened again once it's open (`load`).
        guard !isOpening else { return }
        if Self.reopens(from: old, to: preferences) {
            reopen(opened)
        } else {
            reconcileBridgeMode()
        }
    }

    /// Opens what's open again at the playhead, if its sound is converted otherwise than Lossless Audio
    /// now says: after a change of setting, of TV or receiver (Automatic), or of how the sound arrives
    /// (`delivery`, such as on another audio track). Sound played as it is is left alone.
    private func reconcileBridgeMode(delivery: AudioDelivery? = nil) {
        // In the background the engine has let go of it, and opens it again on coming back.
        guard let opened = source, opened.method == .directPlay, !isOpening, !isBackgrounded, reopenings == 0 else { return }
        let wanted = Self.bridgeMode(for: preferences.losslessAudio, outputChannels: outputChannels)
        guard Self.reopensForBridge(to: wanted, from: openBridgeMode, delivery: delivery ?? engine.audioDelivery) else { return }
        reopen(opened)
    }

    /// Opens `opened` again at the playhead with the route's settings as they are now, holding the time
    /// there meanwhile, then plays or pauses as it was last asked. AetherEngine refuses only what it
    /// can't rebuild in place, which for a file played from its address is nothing open; it opens with
    /// them next time.
    private func reopen(_ opened: PlaybackSource) {
        holdTime(at: currentTime)
        reopenings += 1
        Task { [weak self, engine] in
            guard let self else { return }
            let preferences = preferences
            let channels = outputChannels
            var reopened = false
            do {
                try await Self.reopen(engine, as: preferences, outputChannels: channels) { [weak self] in
                    self?.source == opened ? self?.playsWhenOpen : nil
                }
                reopened = true
            } catch is CancellationError {
                // Something else opened in its place, which takes the settings as they are.
            } catch {
                endRebuildHold()
                currentTime = .seconds(engine.clock.currentTime)
            }
            reopenings -= 1
            guard reopened, source == opened else { return }
            openBridgeMode = Self.bridgeMode(for: preferences.losslessAudio, outputChannels: channels)
            // Changed meanwhile, such as by another TV or receiver.
            reconcileBridgeMode()
        }
    }

    /// Has `engine` open what it plays again at the playhead, on the route `preferences` say for a TV or
    /// receiver playing `outputChannels`, then play or pause as `playing` says once it's open: as it was
    /// last asked, or nil if something else has opened meanwhile.
    static func reopen(
        _ engine: some RouteReloading,
        as preferences: PlaybackPreferences,
        outputChannels: Int,
        playing: () -> Bool?
    ) async throws {
        try await engine.reloadAtCurrentPosition { setRoute(of: &$0, as: preferences, outputChannels: outputChannels) }
        guard let playing = playing() else { return }
        if playing { engine.play() } else { engine.pause() }
    }

    public func stop() {
        pictureInPicture?.stop()
        endRebuildHold()
        source = nil
        videoSize = nil
        openBridgeMode = nil
        engine.stop()
        updateStatistics()
        liveStatistics = nil
        receivedBitrate.reset()
    }

    /// Gives a player's engine Picture in Picture where the platform has it, following the layer
    /// AetherEngine draws the picture on as it changes.
    private func setUpPictureInPicture() {
        #if os(iOS) || os(macOS)
        guard !isPreview, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pictureInPicture = PictureInPicture { [weak self] isActive in self?.pictureInPictureChanged(isActive) }
        mirroring.append(Task { [weak self, engine] in
            for await _ in Self.pictureLayerChanges(of: engine).values { self?.followPictureLayer() }
        })
        #endif
    }

    /// The window has opened or closed: AetherEngine keeps the picture and the sound going in the
    /// background while it's open, and on the software path draws the subtitles into the window's
    /// frames, which nothing over the player's view reaches. Open, it keeps everything, so there's
    /// nothing to open again on the way back.
    private func pictureInPictureChanged(_ isActive: Bool) {
        engine.pictureInPictureActive = isActive
        if isActive { isBackgrounded = false }
    }

    /// Makes the window's controller afresh for what the picture is on now, if that has changed.
    private func followPictureLayer() {
        guard let pictureInPicture else { return }
        let content = Self.pictureInPictureContent(of: engine)
        guard content !== pictureInPictureContent else { return }
        pictureInPictureContent = content
        pictureInPicture.use(content.flatMap(Self.pictureInPictureController(for:)))
    }

    private func enteredBackground() {
        if source != nil, !engine.pictureInPictureActive { isBackgrounded = true }
    }

    /// Back from the background: opens what it let go of again at the playhead, holding the time there
    /// meanwhile, then plays or pauses as it was last asked. A becoming active that follows no trip to
    /// the background, such as after a system alert, has nothing to open.
    private func becameActive() {
        guard isBackgrounded else { return }
        isBackgrounded = false
        guard let opened = source else { return }
        holdTime(at: currentTime)
        Task { [weak self, engine] in
            try? await engine.reloadAtCurrentPosition()
            guard let self, source == opened else { return }
            if playsWhenOpen { engine.play() } else { engine.pause() }
        }
    }

    /// Keeps the time where playback is, `position`, while the engine rebuilds itself there.
    private func holdTime(at position: Duration) {
        rebuildHold = RebuildHold(at: position)
        currentTime = position
        rebuildTimeout?.cancel()
        rebuildTimeout = Task { [weak self] in
            try? await Task.sleep(for: RebuildHold.timeout)
            guard !Task.isCancelled, let self else { return }
            endRebuildHold()
            currentTime = .seconds(engine.clock.currentTime)
        }
    }

    private func endRebuildHold() {
        rebuildHold = nil
        rebuildTimeout?.cancel()
        rebuildTimeout = nil
    }

    private func clockMoved(to time: Duration) {
        if var hold = rebuildHold {
            guard hold.isOver(at: time) else {
                rebuildHold = hold
                return
            }
            endRebuildHold()
        }
        currentTime = time
    }

    /// Reads what AetherEngine says of the session again, changing `statistics` only if that changes it.
    private func updateStatistics() {
        var hasFailed = false
        if case .error = engine.playbackPhase { hasFailed = true }
        let readings = StatisticsReadings(
            source: source,
            // The session still open as `load` starts is the last source's.
            isSessionReady: engine.isSessionReady && !isOpening,
            hasFailed: hasFailed,
            container: engine.sourceContainerFormat,
            videoCodec: engine.sourceVideoCodecName,
            videoStreamFormat: engine.sourceVideoStreamFormat,
            decodedVideoFormat: engine.decodedVideoFormat,
            videoSize: videoSize,
            frameRate: engine.sourceVideoFrameRate,
            scan: engine.sourceVideoScan,
            videoBitrate: engine.sourceVideoBitrate,
            sourceFormat: engine.sourceVideoFormat,
            displayedFormat: engine.videoFormat,
            dolbyVisionProfile: engine.sourceDVProfile,
            dolbyVisionCompatibility: engine.sourceDVBLCompatID,
            dolbyVisionConversion: engine.dolbyVisionConversion,
            enhancementLayerKind: source.flatMap { enhancementLayerKinds[Self.fileKey(for: $0)] },
            route: engine.videoRoute,
            videoDecoder: engine.activeVideoDecoder,
            upscaling: engine.activeUpscale.map(PlaybackStatistics.Video.Upscaling.init),
            audioTrack: engine.activeAudioTrackIndex.flatMap { index in engine.audioTracks.first { $0.id == index } },
            audioDelivery: engine.audioDelivery,
            audioDecoder: engine.activeAudioDecoder,
            audioShaping: engine.audioShapingState,
            requestedShaping: Self.requestedShaping(preferences, reducesLoudSounds: reducesLoudSounds)
        )
        let next = Self.statistics(from: readings, following: statistics)
        if next != statistics { statistics = next }
        if readings.isSessionReady, readings.dolbyVisionProfile == 7 { probeEnhancementLayer() }
    }

    /// Finds out what the Profile 7 file open holds in its enhancement layer, once per file, which the
    /// engine reads at load but doesn't publish. Its probe opens the file again over the network and
    /// reads its first packets, so it waits for the session to be ready, runs away from the main actor,
    /// and isn't run for a stream the server makes, whose layer, if it kept one, isn't the file's.
    private func probeEnhancementLayer() {
        guard let source, source.method == .directPlay else { return }
        let key = Self.fileKey(for: source)
        guard enhancementLayerKinds[key] == nil, !probingEnhancementLayers.contains(key) else { return }
        probingEnhancementLayers.insert(key)
        Task { [weak self, url = source.url, headers = source.httpHeaders] in
            let layer = await Task.detached(priority: .utility) {
                try? AetherEngine.probeDolbyVisionEnhancementLayer(url: url, options: LoadOptions(httpHeaders: headers))
            }.value
            guard let self else { return }
            probingEnhancementLayers.remove(key)
            enhancementLayerKinds[key] = Self.enhancementLayerKind(layer)
            updateStatistics()
        }
    }

    /// Takes the engine's latest `telemetry`, with the bitrate arriving, and how far ahead of the
    /// playhead it has the media, toward the window its segment cache fills.
    private func updateLiveStatistics(_ telemetry: LiveTelemetry?) {
        let route = engine.videoRoute
        if route != receivedBitrateRoute {
            receivedBitrate.reset()
            receivedBitrateRoute = route
        }
        let received = telemetry.flatMap { Self.bytesReceived(from: $0, on: route) }
            .flatMap { receivedBitrate.add($0, at: .now) }
        let ahead = engine.bufferedPosition - engine.currentTime
        let readings = LiveReadings(
            telemetry: telemetry,
            route: route,
            bufferAhead: ahead > 0 ? .seconds(ahead) : nil,
            cache: engine.diagnostics.sessionCacheStatus,
            receivedBitrate: received
        )
        let next = Self.liveStatistics(from: readings, following: liveStatistics, isOpen: source != nil)
        if next != liveStatistics { liveStatistics = next }
    }

    /// The audio's shaping: Settings' dialogue and stereo, with the night-mode compressor while Reduce
    /// Loud Sounds is on.
    nonisolated static func audioShaping(_ preferences: PlaybackPreferences, reducesLoudSounds: Bool) -> AudioShaping {
        AudioShaping(
            maxChannels: preferences.downmixesToStereo ? 2 : nil,
            dialogueGainDB: preferences.enhancesDialogue ? dialogueGain : 0,
            compressor: reducesLoudSounds ? .night : nil
        )
    }

    private func engineTrackID(for track: MediaTrack) -> Int? {
        guard let source else { return nil }
        return TrackNumbering.engineTrackID(for: track, in: source, audio: engine.audioTracks, subtitles: engine.subtitleTracks)
    }

    /// What AetherEngine's phase, which tracks motion rather than intent, means here. Seeking, running
    /// short and reconnecting are all waiting for media.
    nonisolated static func status(for phase: PlaybackPhase) -> PlaybackStatus {
        switch phase {
        case .idle: .idle
        case .loading: .loading
        case .playing: .playing
        case .paused: .paused
        case .seeking, .rebuffering, .stalled: .buffering
        case .ended: .ended
        case .error(let message): .failed(message)
        }
    }
}
