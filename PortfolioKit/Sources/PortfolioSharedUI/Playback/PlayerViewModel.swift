import Foundation
import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import SwiftUI

/// One thing playing: it finds where the media plays from, opens it in its engine and plays it, and
/// says what's happening. Closing it stops the engine. Each player has an engine of its own. It tells
/// the server when playback starts, where it is every `progressInterval` and whenever it pauses or
/// plays, and where it stopped.
///
/// Its controls are a transport bar: they show on any press, and hide by themselves after
/// `controlsTimeout` while it plays, staying while it's paused or held. Playing and pausing, scrubbing
/// while paused (picking a spot, then playing from it), clicking Left and Right to skip or move the spot,
/// holding one to set the needle moving by itself, choosing the audio track, the subtitles and the
/// quality, and changing the device's video and audio settings go through here. A choice the engine can
/// make in the stream playing, it makes; one that needs another stream asks the server for it and plays
/// it from where playback is, then has the server stop making the stream it left.
///
/// As an episode ends, it offers the next one, as Settings' Credits says (`PlaybackDefaults.credits`,
/// with `UpNext`): a thumbnail at the corner counting down to it (`upNext`), or playing it at once.
/// Moving on, it hands its engine to a player for the next episode (`successor`), which takes its place
/// on screen, so the next episode plays in the same player.
///
/// Where its engine has Picture in Picture (`pictureInPicture`), it plays on in the system's window
/// while the host lets its view go; the window's own buttons play and pause the engine, which it follows
/// meanwhile (`followPictureInPicture()`).
///
/// The load belongs to the view model, not to the view's task: SwiftUI can cancel and restart a view's
/// task while the server is still answering.
@MainActor
@Observable
public final class PlayerViewModel: Identifiable {
    public let id = UUID()
    /// What's playing, for what's said about it.
    public let title: String
    /// What the title belongs to, shown small above it: a show and which episode, for one.
    public let subtitle: String?

    @ObservationIgnored private let engine: (any PlaybackEngine)?
    @ObservationIgnored private let source: (PlaybackRequest) async throws -> PlaybackSource
    @ObservationIgnored private let stopTranscoding: ((PlaybackSource) async -> Void)?
    @ObservationIgnored private let captionStyles: CaptionStyles
    @ObservationIgnored private let preferences: UserDefaults
    /// How this device plays, which More's Video Playback and Audio Playback change.
    @ObservationIgnored private let devicePreferences: DevicePreferences?
    /// What it starts on, from the profile's Settings.
    @ObservationIgnored private let playbackDefaults: PlaybackDefaults
    @ObservationIgnored private let rememberOriginalSubtitles: ((Bool) -> Void)?
    /// The system's caption styles, and how each looks, once asked for.
    @ObservationIgnored private lazy var captionStyleOptions = captionStyles.options().map { ($0, captionStyles.appearance($0.id)) }
    @ObservationIgnored private let startPosition: () async -> Duration
    @ObservationIgnored private let describe: (any Error) -> String
    @ObservationIgnored private let reportStarted: ((PlaybackSource, Duration) async -> Void)?
    @ObservationIgnored private let reportProgress: ((PlaybackSource, Duration, Bool) async -> Void)?
    @ObservationIgnored private let reportStopped: ((PlaybackSource, Duration) async -> Void)?
    @ObservationIgnored private let progressInterval: Duration
    /// The report sent last, which the next waits for.
    @ObservationIgnored private var lastReport: Task<Void, Never>?
    /// Reports where playback is every `progressInterval`, from when it starts until it closes.
    @ObservationIgnored private var reportingProgress: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Moving to another stream, for a choice the stream playing can't give.
    @ObservationIgnored private var changingStream: Task<Void, Never>?
    /// What's playing, once it has started, until it stops: the stream, and the tracks playing in it.
    private var playing: PlaybackSource?
    /// The subtitles shown last, which turning them on shows again.
    private var lastSubtitleTrack: MediaTrack.ID?
    /// Whether it has closed, its media let go of.
    @ObservationIgnored public private(set) var isClosed = false
    @ObservationIgnored private let controlsTimeout: Duration
    @ObservationIgnored private var hidingControls: Task<Void, Never>?
    /// What the info panel shows of what's playing, if the player has it.
    public let info: PlayerInfoViewModel?
    /// Finding subtitles for what's playing on its server, or reporting them through Seerr, from
    /// Subtitles › Language, where the profile may (#75): nil for what neither could be for.
    public let subtitleSearch: SubtitleSearchViewModel?
    /// Reporting what's playing's audio missing or wrong through Seerr, from Audio › Report Audio, where
    /// the profile may: nil for what it couldn't be for.
    public let audioReport: AudioReportViewModel?
    /// Whether Find Subtitles shows as a sheet of its own, as it does on an iPhone, iPad or Mac, whose
    /// menus can't fill in as the server answers.
    public private(set) var showsSubtitleSearch = false
    /// Whether the info panel is open, over the controls, which have gone. It closes by itself after
    /// `infoTimeout` without a press, playing or paused.
    public private(set) var showsInfo = false
    @ObservationIgnored private let infoTimeout: Duration
    @ObservationIgnored private var closingInfo: Task<Void, Never>?
    /// Whether something keeps the info panel open, such as focus on a Stats column.
    @ObservationIgnored private var holdsInfo = false

    /// Whether the transport bar shows.
    public private(set) var showsControls = false
    /// Whether something keeps the controls up while it plays, such as focus on their menus.
    @ObservationIgnored private var holdsControls = false
    /// How fast a stream it asks for.
    public private(set) var quality = PlaybackQuality.auto
    /// Whether it narrows the audio's range, so loud scenes are quieter. It's remembered for the next
    /// player.
    public private(set) var reducesLoudSounds: Bool
    /// How loud it plays, from silent (0) to its engine's full level (1), as a Mac's player sets it.
    /// It's remembered for the next player.
    public var volume: Double {
        didSet {
            let clamped = min(max(volume, 0), 1)
            guard clamped == volume else {
                volume = clamped
                return
            }
            engine?.volume = volume
            preferences.set(volume, forKey: Self.volumeKey)
        }
    }
    /// Whether Style is Original: subtitles as the file has them, rather than in a system caption style.
    /// Subtitles drawn as pictures (Blu-ray, DVD, DVB), which nothing can restyle, show only then. It's
    /// kept for the item (`rememberOriginalSubtitles`).
    public private(set) var showsOriginalSubtitles: Bool
    /// Subtitles drawn as pictures chosen, or showing, while Style wasn't Original: off, and On shows
    /// them once it is.
    private var heldPictureTrack: MediaTrack.ID?
    /// The system caption style chosen.
    private var chosenCaptionStyle: CaptionStyleOption.ID?
    /// The menu open, then each submenu opened from it.
    private var openMenuIDs: [PlayerMenu.ID] = []
    /// The menu whose button opened what's open. Kept on its own rather than worked out from
    /// `openMenuIDs`: the player follows it, and was drawn again whenever a submenu opened, just as the
    /// menu's motion began.
    public private(set) var openMenuRoot: PlayerMenu.ID?
    /// The item in the open menu focus goes to: the first as a menu opens, the one chosen as a submenu
    /// opens, and the one a submenu was opened from as it closes.
    public private(set) var menuFocus: PlayerMenu.Item.ID?
    /// Where scrubbing would take playback, while scrubbing.
    public private(set) var scrubPosition: Duration?
    /// The needle moving along the bar by itself, as holding Left or Right sets it going, until it's
    /// stopped or reaches an end.
    public private(set) var drive: Drive?
    @ObservationIgnored private var driving: Task<Void, Never>?
    /// The skip just made, shown beside the elapsed time until a moment after playback gets there.
    public private(set) var skipHint: SkipHint?
    @ObservationIgnored private var clearingSkipHint: Task<Void, Never>?
    /// The server's pictures of the video at a steady interval, once it's said, if it has any.
    public private(set) var trickplay: Trickplay?
    /// The server's picture of the spot, while scrubbing, once it's loaded: the one before until then.
    public private(set) var scrubPreview: CGImage?
    /// Which of the server's pictures `scrubPreview` is, or is loading.
    @ObservationIgnored private var previewIndex: Int?
    @ObservationIgnored private var loadingPreview: Task<Void, Never>?
    @ObservationIgnored private let findTrickplay: ((PlaybackSource) async -> Trickplay?)?
    @ObservationIgnored private let pipeline: ImagePipeline
    /// Whether it's been paused: what was asked for, which the engine says a moment later, and not while
    /// it seeks.
    public private(set) var isPaused = false
    /// Whether it's been paused, by Select or Play/Pause or by the app going to the background, and
    /// nothing done since: Menu then leaves playback, rather than playing on (`resume()`).
    public private(set) var isPausedUntouched = false
    /// Where a seek is taking playback, until it's there.
    private var seekTarget: Duration?
    /// Where the engine says playback is, as the controls show it: kept as the media plays, and changed
    /// only when what they show would change (`shows(_:otherwiseThan:in:)`), so only what shows the time
    /// is drawn again, and only then. The engine's own time changes about 10 times a second, and every
    /// view reading it was drawn again with it.
    private var shownTime = Duration.zero
    /// How long the media is, once the engine has said: an engine opening another stream says zero
    /// until it knows, and the bar went back to the start meanwhile.
    private var knownDuration = Duration.zero
    /// Keeps `shownTime` as the media plays, from `start()` until it closes.
    @ObservationIgnored private var followingPlayback: Task<Void, Never>?
    /// Follows the engine to the end, which offers the next episode, from `start()` until it closes.
    @ObservationIgnored private var followingEnd: Task<Void, Never>?
    /// Follows the engine playing and pausing while Picture in Picture's window is open, from `start()`
    /// until it closes.
    @ObservationIgnored private var followingPictureInPicture: Task<Void, Never>?
    /// Why it can't play, found before the engine had anything to play.
    private var failure: String?
    /// Whether it's still starting: from `start()` until it's asked to play.
    private var isStarting = false
    /// The parts of the media its server has marked, such as its intro, once it's said, in the order
    /// they play.
    @ObservationIgnored private(set) var segments: [MediaSegment] = []
    @ObservationIgnored private let findSegments: ((PlaybackSource) async -> [MediaSegment])?
    @ObservationIgnored private var loadingSegments: Task<Void, Never>?
    /// Where playback had got to by playing, as last followed, or where a seek took it: playback moving
    /// on from there into a segment plays into it, rather than landing in it.
    @ObservationIgnored private var segmentCursor: Duration?
    /// The segments skipped by themselves (`SegmentSkipping.automatic`), which aren't again.
    @ObservationIgnored private var skippedSegments: Set<MediaSegment> = []
    /// The skip by itself on its way, and how many times it's been made, until playback is seen past it.
    @ObservationIgnored private var automaticSkip: (segment: MediaSegment, attempts: Int)?
    /// The segment playback is in whose kind offers a button to skip it, while it is.
    private var skippableSegment: MediaSegment?
    /// Whether the skip button at the corner has gone: Menu put it away, or it showed
    /// `skipButtonTimeout` without a press. It comes back as the controls next hide, and still waits
    /// among the info panel's tabs meanwhile.
    private var isSkipButtonPutAway = false
    /// How many times the controls have hidden, which brings back what they hid at the corner: part of
    /// what shows there (`Corner`), so it comes back as a change even if the controls showed and hid
    /// again before `followCorner()` saw them go.
    private var controlsHidings = 0
    @ObservationIgnored private let skipButtonTimeout: Duration
    /// Follows what shows at the bottom trailing corner, from `start()` until it closes: the skip
    /// button, timed out after `skipButtonTimeout`, or the next episode's thumbnail, counting down.
    @ObservationIgnored private var followingCorner: Task<Void, Never>?
    @ObservationIgnored private var timingOutSkipButton: Task<Void, Never>?
    /// How it moves on to the next episode as this one ends, for an episode; nil for anything else.
    @ObservationIgnored private let upNextSource: UpNext?
    /// The episode after this one, and where it plays from, once found: asked once playback has started.
    private(set) var nextEpisode: (episode: MediaItem, start: PlaybackStart)?
    @ObservationIgnored private var findingNextEpisode: Task<Void, Never>?
    /// The next episode's thumbnail, from when it's offered until playback goes back before where it's
    /// offered, or the next episode plays.
    public private(set) var upNext: UpNextViewModel?
    /// Where playback had got to as last followed, or where a seek took it: playback moving on from
    /// there past where the thumbnail shows plays into it, rather than landing past it.
    @ObservationIgnored private var upNextCursor: Duration?
    /// Whether anything was pressed while this episode played, which keeps it from asking whether
    /// anyone's still watching.
    @ObservationIgnored private var wasPressed = false
    /// Whether a press moved on to the next episode, rather than its countdown: Select on the thumbnail,
    /// or Play on the info panel's Up Next tab.
    @ObservationIgnored private var movedOnByPress = false
    /// Whether it moved on before the next episode was offered, from the info panel's Up Next tab.
    @ObservationIgnored private var movesOnEarly = false
    /// The player for the next episode, once this one has handed it its engine.
    public private(set) var successor: Successor?

    /// - Parameters:
    ///   - makeEngine: the engine to play it in.
    ///   - position: finds where to start in it, once `source` has found where it plays from.
    ///   - source: finds where it plays from, as a request asks, such as by asking its server.
    ///   - describe: why `source` failed, in words.
    ///   - stopTranscoding: has the server stop making a stream it has moved on from.
    ///   - reportStarted: tells the server playback started from a source, at a position.
    ///   - reportProgress: tells it where playback is, and whether it's paused.
    ///   - reportStopped: tells it where playback stopped.
    ///   - controlsTimeout: how long the controls stay while it plays and nothing is pressed.
    ///   - progressInterval: how often it reports where playback is.
    ///   - captionStyles: the caption styles to choose from.
    ///   - preferences: where it remembers whether to reduce loud sounds.
    ///   - devicePreferences: how this device plays, as Settings' Video and Audio have it, which More's
    ///     Video Playback and Audio Playback change, for this player and every one after it. Without
    ///     them, More has only Quality.
    ///   - playbackDefaults: the most Auto streams at, and the languages it starts in, from Settings, and
    ///     whether Style starts on Original.
    ///   - rememberOriginalSubtitles: keeps whether Style is Original for the item, as it changes.
    ///   - trickplay: finds the server's pictures of what a source plays at a steady interval, to show
    ///     where scrubbing would take it, once it plays.
    ///   - pipeline: loads those pictures.
    ///   - info: what the info panel shows of it.
    ///   - infoTimeout: how long the info panel stays open without a press.
    ///   - skipButtonTimeout: how long the skip button shows at the corner without a press.
    ///   - segments: finds the parts of what a source plays that its server has marked, such as its
    ///     intro, to skip as `playbackDefaults` says, once it plays.
    ///   - upNext: how it moves on to the next episode as this one ends, for an episode.
    ///   - subtitleSearch: finding subtitles for it, which play once the server lists them.
    ///   - audioReport: reporting its audio missing or wrong.
    init(
        title: String,
        subtitle: String? = nil,
        makeEngine: () throws -> any PlaybackEngine,
        startingAt position: @escaping () async -> Duration = { .zero },
        source: @escaping (PlaybackRequest) async throws -> PlaybackSource,
        describe: @escaping (any Error) -> String,
        stopTranscoding: ((PlaybackSource) async -> Void)? = nil,
        reportStarted: ((PlaybackSource, Duration) async -> Void)? = nil,
        reportProgress: ((PlaybackSource, Duration, Bool) async -> Void)? = nil,
        reportStopped: ((PlaybackSource, Duration) async -> Void)? = nil,
        controlsTimeout: Duration = PlayerViewModel.controlsTimeout,
        progressInterval: Duration = PlayerViewModel.progressInterval,
        captionStyles: CaptionStyles = .system,
        preferences: UserDefaults = .standard,
        devicePreferences: DevicePreferences? = nil,
        playbackDefaults: PlaybackDefaults = PlaybackDefaults(),
        rememberOriginalSubtitles: ((Bool) -> Void)? = nil,
        trickplay: ((PlaybackSource) async -> Trickplay?)? = nil,
        pipeline: ImagePipeline = .shared,
        info: PlayerInfoViewModel? = nil,
        infoTimeout: Duration = PlayerViewModel.infoTimeout,
        skipButtonTimeout: Duration = PlayerViewModel.skipButtonTimeout,
        segments: ((PlaybackSource) async -> [MediaSegment])? = nil,
        upNext: UpNext? = nil,
        subtitleSearch: SubtitleSearchViewModel? = nil,
        audioReport: AudioReportViewModel? = nil
    ) {
        upNextSource = upNext
        self.info = info
        self.subtitleSearch = subtitleSearch
        self.audioReport = audioReport
        self.infoTimeout = infoTimeout
        self.skipButtonTimeout = skipButtonTimeout
        self.findSegments = segments
        self.findTrickplay = trickplay
        self.pipeline = pipeline
        self.title = title
        self.subtitle = subtitle
        self.controlsTimeout = controlsTimeout
        self.progressInterval = progressInterval
        self.source = source
        self.describe = describe
        self.stopTranscoding = stopTranscoding
        self.reportStarted = reportStarted
        self.reportProgress = reportProgress
        self.reportStopped = reportStopped
        self.captionStyles = captionStyles
        self.preferences = preferences
        self.devicePreferences = devicePreferences
        self.playbackDefaults = playbackDefaults
        self.rememberOriginalSubtitles = rememberOriginalSubtitles
        startPosition = position
        reducesLoudSounds = preferences.bool(forKey: Self.reducesLoudSoundsKey)
        volume = preferences.object(forKey: Self.volumeKey) as? Double ?? 1
        showsOriginalSubtitles = playbackDefaults.showsOriginalSubtitles
        chosenCaptionStyle = captionStyles.chosen()
        do {
            engine = try makeEngine()
        } catch {
            engine = nil
            failure = "Playback isn't available right now."
        }
        engine?.setReducesLoudSounds(reducesLoudSounds)
        engine?.volume = volume
        if let engine { info?.follow(engine) }
        subtitleSearch?.onAdded = { [weak self] in self?.subtitlesAdded($0) }
    }

    /// Where it remembers whether to reduce loud sounds.
    static let reducesLoudSoundsKey = "playback.reducesLoudSounds"
    /// Where it remembers how loud it plays.
    static let volumeKey = "playback.volume"
    /// Original's place among the caption styles.
    static let originalStyleID = "original"

    /// Plays `source` as it is from the beginning, such as a test video, with nothing to ask a server
    /// first: `segments` are its marked parts, skipped as `playbackDefaults` says, `upNext` how it
    /// moves on to what follows it, if anything does, and `preferences` where it remembers what it does
    /// from one player to the next.
    public convenience init(
        title: String,
        subtitle: String? = nil,
        source: PlaybackSource,
        info: PlayerInfoViewModel? = nil,
        controlsTimeout: Duration = PlayerViewModel.controlsTimeout,
        infoTimeout: Duration = PlayerViewModel.infoTimeout,
        skipButtonTimeout: Duration = PlayerViewModel.skipButtonTimeout,
        playbackDefaults: PlaybackDefaults = PlaybackDefaults(),
        segments: [MediaSegment] = [],
        upNext: UpNext? = nil,
        preferences: UserDefaults = .standard,
        makeEngine: () throws -> any PlaybackEngine
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            makeEngine: makeEngine,
            source: { _ in source },
            describe: { _ in "Couldn't open \(title)." },
            controlsTimeout: controlsTimeout,
            preferences: preferences,
            playbackDefaults: playbackDefaults,
            info: info,
            infoTimeout: infoTimeout,
            skipButtonTimeout: skipButtonTimeout,
            segments: { _ in segments },
            upNext: upNext
        )
    }

    /// What it's doing.
    public var status: PlaybackStatus {
        if let failure { return .failed(failure) }
        return engine?.status ?? .idle
    }

    /// Whether to show that it's waiting: until it plays, and whenever it runs short. An engine can say
    /// it's paused before it plays, as AetherEngine does while the TV switches to the media's frame rate
    /// and dynamic range, which takes a few seconds.
    public var isWaiting: Bool {
        switch status {
        case .idle, .loading, .buffering: true
        case .paused: isStarting
        case .playing, .ended, .failed: false
        }
    }

    /// Whether it has played to the end, with nothing to move on to: an episode followed by another, as
    /// Credits says, moves on to it instead.
    public var hasEnded: Bool {
        status == .ended && !movesOnAtEnd
    }

    /// Why it can't play, in words, or nil while it can.
    public var message: String? {
        if let failure { return failure }
        guard case .failed = status else { return nil }
        return "Couldn't play \(title)."
    }

    /// What it's doing, in a word, for accessibility.
    public var statusName: String {
        switch status {
        case .idle: "idle"
        case .loading: "loading"
        case .playing: "playing"
        case .paused: "paused"
        case .buffering: "buffering"
        case .ended: "ended"
        case .failed: "failed"
        }
    }

    /// The picture.
    public var surface: AnyView {
        engine?.surface ?? AnyView(EmptyView())
    }

    /// The subtitles showing, to lay over the picture.
    public var subtitles: AnyView {
        engine?.subtitles ?? AnyView(EmptyView())
    }

    /// Picture in Picture for the picture, where the engine has it.
    public var pictureInPicture: PictureInPicture? {
        engine?.pictureInPicture
    }

    /// Finds where it plays from, opens it there and plays it. It starts once; asking again does
    /// nothing.
    public func start() {
        guard loading == nil, let engine else { return }
        isStarting = true
        followPlayback()
        followCorner()
        followPictureInPicture()
        var playbackDefaults = playbackDefaults
        playbackDefaults.showsOriginalSubtitles = showsOriginalSubtitles
        loading = Task { [weak self, source, stopTranscoding, startPosition, reportStarted, playbackDefaults] in
            // Failing, too, it's no longer starting.
            defer { self?.isStarting = false }
            do {
                let first = try await source(playbackDefaults.startingRequest)
                let found = try await Self.startingTracks(in: first, playbackDefaults, source: source, stopTranscoding: stopTranscoding)
                let position = await startPosition()
                try Task.checkCancellation()
                self?.lastPosition = position
                try await engine.load(found, startingAt: position)
                engine.play()
                guard let self else { return }
                isStarting = false
                playing = found
                lastSubtitleTrack = found.subtitleTrack
                // Pictures the server would show are chosen, but wait for Original.
                if found.subtitleTrack == nil, let pictures = first.showingSubtitleTrack, !pictures.isText {
                    heldPictureTrack = pictures.id
                    lastSubtitleTrack = pictures.id
                }
                if let reportStarted { send { await reportStarted(found, position) } }
                startReportingProgress()
                loadSegments(of: found, playingFrom: position)
                upNextCursor = position
                findNextEpisode()
                info?.load()
                if let subtitleSearch {
                    subtitleSearch.versionID = found.versionID
                    Task { await subtitleSearch.prepare() }
                }
                if let audioReport { Task { await audioReport.prepare() } }
                if let findTrickplay {
                    trickplay = await findTrickplay(found)
                    showPreview()
                }
            } catch is CancellationError {
                // Closed meanwhile.
            } catch {
                // The engine says why it failed itself; anything before it didn't get that far.
                if case .failed = engine.status { return }
                self?.fail(with: error)
            }
        }
    }

    /// `found` on the tracks Settings starts on, in place of the server's picks, with picture subtitles
    /// off unless Style is Original: changed in place where the file plays as it is with them in it, else
    /// asked of the server again before anything plays, the server stopping the stream it made first.
    private static func startingTracks(
        in found: PlaybackSource,
        _ defaults: PlaybackDefaults,
        source: (PlaybackRequest) async throws -> PlaybackSource,
        stopTranscoding: ((PlaybackSource) async -> Void)?
    ) async throws -> PlaybackSource {
        let audio = defaults.audioTrack(in: found)
        let subtitles = defaults.subtitles(in: found)
        guard audio != nil || subtitles != nil else { return found }
        let subtitleTrack: MediaTrack.ID? = switch subtitles {
        case .track(let id): id
        case .off: nil
        case nil: found.subtitleTrack
        }
        // The server draws some subtitles into the picture: adding or taking them away takes a stream.
        let needsStream = found.method == .transcode
            || found.audioTracks.contains { $0.id == audio && $0.delivery == .transcoded }
            || (subtitles != nil && [subtitleTrack, found.subtitleTrack].contains { id in
                found.subtitleTracks.contains { $0.id == id && $0.delivery == .transcoded }
            })
        guard needsStream else {
            var changed = found
            if let audio { changed.audioTrack = audio }
            changed.subtitleTrack = subtitleTrack
            return changed
        }
        var request = defaults.startingRequest
        request.versionID = found.versionID
        request.audioTrack = audio ?? found.audioTrack
        request.subtitles = subtitleTrack.map(PlaybackRequest.Subtitles.track) ?? .off
        let again = try await source(request)
        if found.method == .transcode { await stopTranscoding?(found) }
        return again
    }

    // MARK: Controls

    /// Where playback is, as the controls show it: where scrubbing would take it, while scrubbing, and
    /// where a seek is taking it.
    public var position: Duration {
        scrubPosition ?? shownPlaybackPosition
    }

    /// Where playback is as the controls show it, or where a seek is taking it, whatever spot scrubbing
    /// has picked.
    private var shownPlaybackPosition: Duration {
        seekTarget ?? shownTime
    }

    /// Where playback is exactly, or where a seek is taking it, whatever spot scrubbing has picked: what
    /// the server hears, and where another stream starts. While the engine opens a stream, or once it
    /// has failed, it's where playback was last (`lastPosition`), since the engine's time can say the
    /// start then.
    private var playbackPosition: Duration {
        if let seekTarget { return seekTarget }
        guard let engine, Self.saysWherePlaybackIs(engine.status) else { return lastPosition }
        return engine.currentTime
    }

    /// Where the engine last said playback was while it played, paused or waited for media, else where
    /// it started. AetherEngine clears its clock as it opens a stream, as it does again on the way back
    /// from the background, and keeps it cleared if the stream doesn't open, such as when the network
    /// isn't back yet: a report of that put where the user got to back at the start.
    @ObservationIgnored private var lastPosition = Duration.zero

    /// Whether an engine `status` says where playback is: not while it opens a stream, has failed or
    /// has nothing open.
    private nonisolated static func saysWherePlaybackIs(_ status: PlaybackStatus) -> Bool {
        switch status {
        case .playing, .paused, .buffering, .ended: true
        case .idle, .loading, .failed: false
        }
    }

    /// Whether the controls would show `time` otherwise than `shown`, in media `duration` long: in
    /// another second, as the times show it, or with the bar at least a `barSteps`th of the media further
    /// along, which moves the bar of short media smoothly.
    nonisolated static func shows(_ time: Duration, otherwiseThan shown: Duration, in duration: Duration) -> Bool {
        time.components.seconds != shown.components.seconds
            || duration > .zero && abs((time - shown) / duration) * Double(barSteps) >= 1
    }

    /// How many steps the bar moves in: more than a TV's bar has points.
    nonisolated static let barSteps = 2_000

    /// Keeps `shownTime` and `lastPosition` as the engine plays, and follows playback through the
    /// segments the server has marked, and on to where the next episode is offered. Its end is followed
    /// apart, as the engine's time can stand still as it ends: following what the engine does along with
    /// its time followed the segments more often too, and a skip by itself ran out of tries.
    private func followPlayback() {
        let times = Observations { @MainActor [weak self] in
            self?.engine?.currentTime
        }
        followingPlayback = Task { [weak self] in
            for await time in times {
                guard let self, let time else { return }
                if let status = engine?.status, Self.saysWherePlaybackIs(status) { lastPosition = time }
                if let length = engine?.duration, length > .zero, length != knownDuration { knownDuration = length }
                if Self.shows(time, otherwiseThan: shownTime, in: duration) { shownTime = time }
                // Not on the way somewhere: a seek says where it's going itself.
                if let status = engine?.status, Self.saysWherePlaybackIs(status), seekTarget == nil {
                    followSegments(playingTo: time)
                    followUpNext(to: time, status: status)
                }
            }
        }
        let ends = Observations { @MainActor [weak self] in
            self?.engine?.status == .ended
        }
        followingEnd = Task { [weak self] in
            for await hasEnded in ends {
                guard let self else { return }
                if hasEnded, seekTarget == nil, let time = engine?.currentTime { followUpNext(to: time, status: .ended) }
            }
        }
    }

    /// Picture in Picture's window plays and pauses the engine itself, not through here: while it's open,
    /// playing or paused is what the engine does, and the server hears of each change, as it does of the
    /// controls' own.
    private func followPictureInPicture() {
        guard let pictureInPicture else { return }
        let statuses = Observations { @MainActor [weak self] in
            pictureInPicture.isActive ? self?.engine?.status : nil
        }
        followingPictureInPicture = Task { [weak self] in
            for await status in statuses {
                guard let self else { return }
                guard status == .playing || status == .paused, (status == .paused) != isPaused else { continue }
                isPaused = status == .paused
                isPausedUntouched = false
                sendProgress()
            }
        }
    }

    /// The seek is over: the controls follow the engine again, from where it is now rather than once it
    /// next moves on.
    private func finishSeeking() {
        seekTarget = nil
        if let time = engine?.currentTime, time != shownTime { shownTime = time }
    }

    /// How long the media is: zero until it's known, and as it was known while another stream opens.
    public var duration: Duration {
        guard let length = engine?.duration, length > .zero else { return knownDuration }
        return length
    }

    /// How far through the media `position` is, from 0 to 1.
    public var progress: Double {
        guard duration > .zero else { return 0 }
        return min(1, max(0, position / duration))
    }

    /// How far through the media playback is, from 0 to 1, whatever spot scrubbing has picked.
    public var playbackProgress: Double {
        guard duration > .zero else { return 0 }
        return min(1, max(0, shownPlaybackPosition / duration))
    }

    /// "00:08" or "12:34", then "1:02:03" from an hour in, as the system's player shows it, however long
    /// the media.
    public var elapsedLabel: String {
        Self.label(for: position, hours: position >= .seconds(3600))
    }

    /// "-1:47:26": what's left after `position`.
    public var remainingLabel: String {
        "-" + Self.label(for: max(.zero, duration - position), hours: duration >= .seconds(3600))
    }

    public var isScrubbing: Bool {
        scrubPosition != nil
    }

    /// Shows the controls, and counts down to hiding them again while it plays. Not as it moves on to
    /// the next episode.
    public func showControls() {
        wasPressed = true
        guard !isMovingOnToNextEpisode else { return }
        if !showsControls { showsControls = true }
        scheduleHidingControls()
        if showsInfo { scheduleClosingInfo() }
    }

    /// Hides the controls. A skip button gone for its segment comes back at the corner as they go, for
    /// another `skipButtonTimeout` (the owner's call), as the system player's contextual actions come
    /// back once its controls hide.
    public func hideControls() {
        hidingControls?.cancel()
        guard showsControls else { return }
        showsControls = false
        controlsHidings += 1
        if isSkipButtonPutAway { isSkipButtonPutAway = false }
    }

    /// Keeps the controls up while `held`, such as while focus is on their menus, then counts down to
    /// hiding them again.
    public func holdControls(_ held: Bool) {
        if held { isPausedUntouched = false }
        guard held != holdsControls else { return }
        holdsControls = held
        if showsControls { scheduleHidingControls() }
    }

    // MARK: Info panel

    /// Opens the info panel, as Down does in the system player, with the controls up or not: not while
    /// scrubbing, the needle moves by itself, or a menu is open. The controls go as it opens, and stay
    /// gone while it's open; it closes by itself after `infoTimeout` without a press.
    public func showInfo() {
        wasPressed = true
        guard info != nil, !showsInfo, !isScrubbing, drive == nil, openMenuRoot == nil, !isMovingOnToNextEpisode else { return }
        isPausedUntouched = false
        hidingControls?.cancel()
        showsInfo = true
        if !showsControls { showsControls = true }
        scheduleClosingInfo()
    }

    /// Closes the info panel, as Up from its tabs or Menu does: back to the controls, which hide again
    /// while it plays.
    public func hideInfo() {
        guard showsInfo else { return }
        closingInfo?.cancel()
        holdsInfo = false
        showsInfo = false
        showControls()
    }

    /// Keeps the info panel open while `held`, such as while focus is on a Stats column or one is open,
    /// so the stats stay up while the media plays, then counts down to closing it again.
    public func holdInfo(_ held: Bool) {
        guard held != holdsInfo else { return }
        holdsInfo = held
        if held {
            closingInfo?.cancel()
        } else if showsInfo {
            scheduleClosingInfo()
        }
    }

    /// Something was pressed in the info panel: it stays open another `infoTimeout`.
    public func touchInfo() {
        if showsInfo { scheduleClosingInfo() }
    }

    /// Start Over, in the info panel: plays from the beginning, the panel closing back to the controls.
    public func startOver() {
        guard engine != nil else { return }
        isPaused = false
        isPausedUntouched = false
        seek(to: .zero)
        hideInfo()
        sendProgress()
    }

    /// Closes the info panel after `infoTimeout`, the controls going with it, unless it's held.
    private func scheduleClosingInfo() {
        closingInfo?.cancel()
        guard !holdsInfo else { return }
        closingInfo = Task { [weak self, infoTimeout] in
            try? await Task.sleep(for: infoTimeout)
            guard !Task.isCancelled, let self, showsInfo else { return }
            showsInfo = false
            hideControls()
        }
    }

    /// How long the info panel stays open without a press, playing or paused: the system player's.
    public nonisolated static let infoTimeout = Duration.seconds(8)

    /// Select or Play/Pause: plays from the spot picked while scrubbing, or else pauses or plays. Not as
    /// it moves on to the next episode.
    public func togglePlayPause() {
        guard let engine, !isMovingOnToNextEpisode else { return }
        if let target = scrubPosition {
            stopDriving()
            moveSpot(to: nil)
            isPaused = false
            seek(to: target)
        } else if isPaused {
            isPaused = false
            engine.play()
        } else {
            isPaused = true
            engine.pause()
        }
        isPausedUntouched = isPaused
        showControls()
        sendProgress()
    }

    /// Moves playback to `target`, then plays or stays paused as it was asked: an engine can come out of
    /// a seek playing. Gives the seek, which ends once the engine is there.
    @discardableResult
    private func seek(to target: Duration) -> Task<Void, Never> {
        guard let engine else { return Task {} }
        seekTarget = target
        landInSegments(at: target)
        upNextCursor = target
        return Task { [weak self] in
            await engine.seek(to: target)
            guard let self, self.seekTarget == target else { return }
            self.finishSeeking()
            if self.isPaused { engine.pause() } else { engine.play() }
        }
    }

    /// Starts picking a spot to play from, while paused. A swipe starting does it, so it stops the
    /// needle moving by itself: the finger takes it from there.
    public func beginScrubbing() {
        guard isPaused else { return }
        isPausedUntouched = false
        stopDriving()
        if scrubPosition == nil { moveSpot(to: position) }
        showControls()
    }

    /// Moves the spot to `fraction` of the way through the media, as the bar's needle moves there. At
    /// `playbackProgress` it's exactly where playback is.
    public func scrub(to fraction: Double) {
        guard isScrubbing, duration > .zero else { return }
        moveSpot(to: fraction == playbackProgress ? playbackPosition : duration * min(1, max(0, fraction)))
        showControls()
    }

    /// Clicking Left or Right, as the system player takes it. With the needle moving by itself, it goes
    /// faster that way, or slower the other (`Drive.stepped(_:)`). Scrubbing, or paused with the
    /// controls up, it moves the spot `scrubStep` that way, starting to scrub. Otherwise it skips
    /// playback by Settings' Skip Back or Skip Forward, showing which beside the time
    /// (`skipHint`), and shows the controls.
    public func click(_ direction: Direction) {
        guard engine != nil, duration > .zero else { return }
        isPausedUntouched = false
        if let drive {
            self.drive = drive.stepped(direction)
            showControls()
        } else if isScrubbing || isPaused && showsControls {
            beginScrubbing()
            guard let spot = scrubPosition else { return }
            moveSpot(to: min(max(spot + Self.scrubStep * direction.sign, .zero), duration))
            showSkip(direction, by: Self.scrubStep, until: nil)
        } else {
            skip(direction)
        }
    }

    /// Holding Left or Right, as the system player takes it: playback pauses, and the needle sets off
    /// from where it is that way, at the slowest speed. It goes on after the click lets go, until
    /// Select or Play/Pause plays from it, a swipe takes it over, it reaches an end, or Menu plays from
    /// where playback paused (`resume()`). Held again while it moves, it's as a click.
    public func hold(_ direction: Direction) {
        guard let engine, duration > .zero else { return }
        isPausedUntouched = false
        guard drive == nil else {
            click(direction)
            return
        }
        if !isPaused {
            isPaused = true
            engine.pause()
            sendProgress()
        }
        if scrubPosition == nil { moveSpot(to: playbackPosition) }
        drive = Drive(rate: Drive.rates[0] * direction.sign)
        showControls()
        startDriving()
    }

    /// Skips playback by Settings' Skip Back or Skip Forward, within the media, playing or paused, and
    /// shows which until `skipHintDelay` after playback gets there, as the system player does. A spot
    /// picked while scrubbing, or the needle moving by itself, gives way to it. It's what a click does
    /// while it plays or with the controls hidden (`click(_:)`), and what a touch or pointer player's skip
    /// buttons and arrow keys do whatever the controls show. Not as it moves on to the next episode.
    public func skip(_ direction: Direction) {
        guard engine != nil, duration > .zero, !isMovingOnToNextEpisode else { return }
        isPausedUntouched = false
        stopDriving()
        if isScrubbing { moveSpot(to: nil) }
        let interval = skipInterval(direction)
        let landing = seek(to: min(max(playbackPosition + interval * direction.sign, .zero), duration))
        showControls()
        showSkip(direction, by: interval, until: landing)
    }

    /// How far a skip `direction` goes: Settings' Skip Back or Skip Forward.
    public func skipInterval(_ direction: Direction) -> Duration {
        direction == .forward ? playbackDefaults.skipForward : playbackDefaults.skipBack
    }

    /// The symbol of a skip `direction` by Settings' amount: "gobackward.15", with its seconds in it
    /// where SF Symbols draws them, else the arrow round a circle alone.
    public func skipSymbol(_ direction: Direction) -> String {
        Self.skipSymbol(direction, seconds: Int(skipInterval(direction).components.seconds))
    }

    /// "goforward.30", or "goforward" for seconds SF Symbols doesn't draw.
    nonisolated static func skipSymbol(_ direction: Direction, seconds: Int) -> String {
        let name = direction == .forward ? "goforward" : "gobackward"
        return skipSymbolSeconds.contains(seconds) ? "\(name).\(seconds)" : name
    }

    /// Shows a skip `direction` by `interval` beside the time, until `skipHintDelay` after `landing`
    /// ends, or after now without one.
    private func showSkip(_ direction: Direction, by interval: Duration, until landing: Task<Void, Never>?) {
        skipHint = SkipHint(direction: direction, seconds: Int(interval.components.seconds))
        clearingSkipHint?.cancel()
        clearingSkipHint = Task { [weak self] in
            await landing?.value
            try? await Task.sleep(for: Self.skipHintDelay)
            guard !Task.isCancelled else { return }
            self?.skipHint = nil
        }
    }

    /// Menu while scrubbing: the spot goes back where playback paused, the needle stops, and the
    /// controls are as they are paused, the title and menu buttons back. Menu again plays on.
    public func cancelScrubbing() {
        guard isScrubbing else { return }
        stopDriving()
        moveSpot(to: nil)
        showControls()
    }

    /// Menu while paused: plays from where playback paused, leaving any spot picked but not played from,
    /// and the needle moving by itself.
    public func resume() {
        guard let engine, isPaused else { return }
        stopDriving()
        moveSpot(to: nil)
        isPaused = false
        isPausedUntouched = false
        engine.play()
        showControls()
        sendProgress()
    }

    /// The app went to the background, as when the user switches to another: it pauses, so it's
    /// waiting where it was on the way back, with its controls up. AetherEngine lets go of the video
    /// there on tvOS, and opens it again on the way back.
    public func enteredBackground() {
        // Nobody can watch the countdown there: the thumbnail asks instead.
        upNext?.askInstead()
        guard let engine, !isPaused, duration > .zero else { return }
        isPaused = true
        isPausedUntouched = true
        engine.pause()
        showControls()
        sendProgress()
    }

    /// Moves the spot as `drive` says, as often as AVKit's needle moves, until it's stopped, or reaches
    /// an end, where it stops.
    private func startDriving() {
        driving?.cancel()
        driving = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.driveInterval)
                let now = ContinuousClock.now
                guard !Task.isCancelled, let self, let drive = self.drive, let spot = self.scrubPosition else { return }
                let moved = min(max(spot + (now - last) * drive.rate, .zero), self.duration)
                last = now
                self.moveSpot(to: moved)
                if moved == .zero || moved == self.duration {
                    self.drive = nil
                    return
                }
            }
        }
    }

    private func stopDriving() {
        driving?.cancel()
        driving = nil
        if drive != nil { drive = nil }
    }

    /// Moves the spot scrubbing picks, or puts it away, and shows the server's picture of it.
    private func moveSpot(to spot: Duration?) {
        scrubPosition = spot
        showPreview()
    }

    /// Shows the server's picture of the spot, while scrubbing: at once if its tile is in memory, else
    /// once it's loaded, unless the spot has moved on to another meanwhile, the one before staying
    /// until then. Tiles are loaded whole, so the pictures near one already loaded show at once.
    private func showPreview() {
        guard let trickplay, let spot = scrubPosition, let picture = trickplay.picture(at: spot) else {
            loadingPreview?.cancel()
            previewIndex = nil
            if scrubPreview != nil { scrubPreview = nil }
            return
        }
        guard picture.index != previewIndex else { return }
        previewIndex = picture.index
        loadingPreview?.cancel()
        if let tile = pipeline.cachedImage(for: picture.tileURL) {
            scrubPreview = tile.cropping(to: picture.rect)
            return
        }
        loadingPreview = Task { [weak self, pipeline] in
            let tile = try? await pipeline.image(for: picture.tileURL, httpHeaders: trickplay.httpHeaders, priority: .high)
            guard let self, let tile, !Task.isCancelled, previewIndex == picture.index else { return }
            scrubPreview = tile.cropping(to: picture.rect)
        }
    }

    /// Hides the controls after `controlsTimeout`, unless it's paused, scrubbing or they're held.
    private func scheduleHidingControls() {
        hidingControls?.cancel()
        guard !isPaused, !isScrubbing, !holdsControls, !showsInfo else { return }
        hidingControls = Task { [weak self, controlsTimeout] in
            try? await Task.sleep(for: controlsTimeout)
            guard !Task.isCancelled else { return }
            self?.hideControls()
        }
    }

    private static func label(for duration: Duration, hours: Bool) -> String {
        duration.formatted(.time(pattern: hours ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 2)))
    }

    /// How long the controls stay while it plays and nothing is pressed.
    public nonisolated static let controlsTimeout = Duration.seconds(5)
    /// How far a click moves the spot while scrubbing, whatever Settings' skips: AVKit's
    /// (`skipToNextScrubbingFrame`).
    nonisolated static let scrubStep = Duration.seconds(10)
    /// How long a skip shows once playback gets there: AVKit's (`clearHintAfterDelay`).
    nonisolated static let skipHintDelay = Duration.milliseconds(300)
    /// How often the needle moves by itself: AVKit's timer, at 48 Hz.
    nonisolated static let driveInterval = Duration.seconds(1.0 / 48)

    /// Which way a click, a hold or the needle goes: Left or Right.
    public enum Direction: Hashable, Sendable {
        case back
        case forward

        var sign: Double {
            self == .forward ? 1 : -1
        }

        /// The side of the time that shows it.
        var side: HorizontalEdge {
            self == .forward ? .trailing : .leading
        }
    }

    /// A skip just made, as the controls show it: which way, and how far, in seconds.
    public struct SkipHint: Hashable, Sendable {
        public let direction: Direction
        public let seconds: Int
    }

    /// What shows beside the elapsed time, as the system player shows it: the needle moving by itself,
    /// which way, with its speed from the second; else a skip just made, how far; else a pause symbol
    /// while paused, unless a finger is moving the spot (`isInteracting`). Going back, it's before the
    /// time, and on, after it.
    public func timeBadge(isInteracting: Bool) -> TimeBadge? {
        if let drive {
            return TimeBadge(
                kind: .drive,
                symbol: drive.direction == .forward ? "forward.circle" : "backward.circle",
                number: drive.speed > 1 ? "\(drive.speed)" : nil,
                side: drive.direction.side
            )
        }
        if let skipHint {
            return TimeBadge(
                kind: .skip,
                symbol: Self.skipSymbol(skipHint.direction, seconds: skipHint.seconds),
                number: nil,
                side: skipHint.direction.side
            )
        }
        guard isPaused, !isInteracting else { return nil }
        return TimeBadge(kind: .pause, symbol: "pause.circle", number: nil, side: .trailing)
    }

    /// What's beside the time: a symbol, and a number after it, on a side of the time.
    public struct TimeBadge: Hashable, Sendable {
        public let kind: Kind
        public let symbol: String
        public let number: String?
        public let side: HorizontalEdge

        public enum Kind: Hashable, Sendable {
            case pause
            /// A skip just made: an arrow round a circle, which reaches above it.
            case skip
            /// The needle moving by itself.
            case drive
        }
    }

    /// The skips SF Symbols draws with their seconds in them.
    nonisolated static let skipSymbolSeconds: Set = [5, 10, 15, 30, 45, 60, 75, 90]

    /// The needle moving by itself: how fast, in seconds of the media a second, back when negative.
    public struct Drive: Hashable, Sendable {
        public let rate: Double

        /// The speeds, either way: AVKit's (`AVScrubbingController.defaultScrubbingRates`), 8 to 96.
        nonisolated static let rates: [Double] = [8, 24, 48, 96]

        public var direction: Direction {
            rate < 0 ? .back : .forward
        }

        /// Which speed it's at, from 1 for the slowest. The system player shows it from 2.
        public var speed: Int {
            (Self.rates.firstIndex(of: abs(rate)) ?? 0) + 1
        }

        /// The next speed `direction`: faster that way, or slower the other, past the slowest to the
        /// slowest the other way, as AVKit's `advanceToHigherRate` and `advanceToLowerRate` go. It
        /// stays at the fastest.
        func stepped(_ direction: Direction) -> Drive {
            let all = Self.rates.reversed().map { -$0 } + Self.rates
            guard let index = all.firstIndex(of: rate) else { return self }
            let next = min(max(index + (direction == .forward ? 1 : -1), 0), all.count - 1)
            return Drive(rate: all[next])
        }
    }

    // MARK: Segments

    /// What the skip button says while playback is in a segment whose kind offers one, such as "Skip
    /// Intro", else nil.
    public var skipTitle: String? {
        skippableSegment.map { Self.skipTitle(for: $0.kind) }
    }

    /// Whether the skip button shows on its own, at the bottom trailing corner with focus: while there's
    /// a segment to skip, and only while the controls are hidden, as the system player shows its
    /// contextual actions, until it has shown `skipButtonTimeout` without a press or Menu has put it
    /// away (the owner's call: the system's stays for the whole segment), then again for as long each
    /// time the controls hide. With the controls up, it waits among the info panel's tabs instead
    /// (`showsSkipInControls`), for the whole segment.
    public var showsSkipButton: Bool {
        skippableSegment != nil && !showsControls && !isSkipButtonPutAway && upNext == nil
    }

    /// Whether the skip button waits at the trailing end of the info panel's tabs, with the controls:
    /// while there's a segment to skip and the tabs show, with the controls up (not while scrubbing) or
    /// the panel open, put away by Menu or not. The owner's call: the system player hides its contextual
    /// actions while its controls show.
    public var showsSkipInControls: Bool {
        skippableSegment != nil && (showsInfo || showsControls && !isScrubbing) && upNext == nil
    }

    /// The skip button: plays from the end of the segment playback is in, telling the server, as Start
    /// Over does.
    public func skipSegment() {
        wasPressed = true
        guard let segment = skippableSegment else { return }
        isPausedUntouched = false
        seek(to: duration > .zero ? min(segment.end, duration) : segment.end)
        sendProgress()
    }

    /// Menu on the skip button: it goes, as it does once it has shown `skipButtonTimeout`, until the
    /// controls next hide, as the system player's contextual actions do. It still waits among the info
    /// panel's tabs.
    public func putAwaySkipButton() {
        wasPressed = true
        guard showsSkipButton else { return }
        isSkipButtonPutAway = true
    }

    /// Asks for the segments of `source` once it plays, in the background, so playing never waits for
    /// them, then follows playback through them from where it is. Playback starting at `position`
    /// plays into a segment that starts there.
    private func loadSegments(of source: PlaybackSource, playingFrom position: Duration) {
        guard let findSegments else { return }
        segmentCursor = position
        loadingSegments = Task { [weak self] in
            let found = await findSegments(source)
            guard let self, !Task.isCancelled, !found.isEmpty else { return }
            segments = found
            if let seekTarget {
                landInSegments(at: seekTarget)
            } else {
                followSegments(playingTo: playbackPosition)
            }
        }
    }

    /// Playback has played on to `time`: a segment it has just played into from before its start, of a
    /// kind skipped by itself, is skipped, once; and the skip button follows the segment playback is in.
    /// It skips only while the engine says it plays.
    private func followSegments(playingTo time: Duration) {
        guard !segments.isEmpty else { return }
        let isPlaying = engine?.status == .playing
        if let skip = automaticSkip, isPlaying {
            automaticSkip = nil
            // Still in it: the engine let go of the seek, as AetherEngine does of one made just as it
            // starts playing. Again, a few times at most.
            if skip.segment.contains(time), skip.attempts < Self.automaticSkipAttempts {
                skipAutomatically(skip.segment, attempts: skip.attempts + 1)
                return
            }
        }
        if isPlaying, let cursor = segmentCursor, let entered = segments.first(where: { segment in
            skipping(segment) == .automatic && !skippedSegments.contains(segment)
                && cursor <= segment.start && segment.contains(time)
        }) {
            skippedSegments.insert(entered)
            skipAutomatically(entered, attempts: 1)
            sendProgress()
            return
        }
        segmentCursor = time
        showSkipButton(at: time)
    }

    /// Plays from the end of `segment`, which playback has played into, making sure it gets there.
    private func skipAutomatically(_ segment: MediaSegment, attempts: Int) {
        seek(to: duration > .zero ? min(segment.end, duration) : segment.end)
        automaticSkip = (segment, attempts)
    }

    /// How many times a skip by itself is made before it's left: AetherEngine let go of one made as it
    /// started playing, but took the next.
    nonisolated static let automaticSkipAttempts = 3

    /// How long the skip button shows at the corner without a press before it goes for the rest of its
    /// segment (the owner's call).
    public nonisolated static let skipButtonTimeout = Duration.seconds(5)

    /// What shows at the bottom trailing corner, with focus, since the controls last hid (`showing`,
    /// `controlsHidings`): each time they hide, it comes back afresh, so it counts as a change even where
    /// `Observations` only sees it before and after, and missed it going.
    private enum Corner: Equatable {
        /// The skip button, for a segment.
        case skip(MediaSegment, showing: Int)
        /// The next episode's thumbnail, offered and not yet moving on.
        case upNext(ObjectIdentifier, showing: Int)
    }

    /// What shows at the corner now, if anything.
    private var corner: Corner? {
        if let upNext, showsUpNext { return .upNext(ObjectIdentifier(upNext), showing: controlsHidings) }
        if showsSkipButton, let skippableSegment { return .skip(skippableSegment, showing: controlsHidings) }
        return nil
    }

    /// Follows what shows at the corner, as the controls come and go and playback moves through
    /// segments: the skip button goes once it has shown `skipButtonTimeout`, and the next episode's
    /// thumbnail counts down only while it shows. Each time either comes back, it starts again.
    private func followCorner() {
        let corners = Observations { @MainActor [weak self] in
            self?.corner
        }
        followingCorner = Task { [weak self] in
            var shown: Corner?
            for await corner in corners {
                guard let self else { return }
                guard corner != shown else { continue }
                shown = corner
                cornerChanged(to: corner)
            }
        }
    }

    private func cornerChanged(to corner: Corner?) {
        timingOutSkipButton?.cancel()
        timingOutSkipButton = nil
        if upNext?.stage == .shown { upNext?.stopCounting() }
        switch corner {
        case .skip(let segment, let showing):
            timingOutSkipButton = Task { [weak self, skipButtonTimeout] in
                try? await Task.sleep(for: skipButtonTimeout)
                // Only the showing it timed: the controls may have hidden again, bringing it back afresh,
                // before this follower has heard of it, as it can be late to.
                guard !Task.isCancelled, let self, showsSkipButton, skippableSegment == segment, controlsHidings == showing else { return }
                isSkipButtonPutAway = true
            }
        case .upNext:
            upNext?.startCountingDown(from: upNextCountdown, outOf: upNextSource?.countdown ?? UpNextViewModel.countdown)
        case nil:
            break
        }
    }

    /// A seek is taking playback to `target`: landing there isn't playing into a segment, so nothing is
    /// skipped by itself, and a skip by itself on its way is overtaken; the skip button follows it at
    /// once. So it is before the segments have come.
    private func landInSegments(at target: Duration) {
        automaticSkip = nil
        segmentCursor = target
        showSkipButton(at: target)
    }

    /// The skip button for the segment playback at `time` is in, whose kind offers one, if any. Each new
    /// one shows at the corner, even if the last went.
    private func showSkipButton(at time: Duration) {
        let skippable = segments.first { skipping($0) == .button && $0.contains(time) }
        guard skippable != skippableSegment else { return }
        skippableSegment = skippable
        if isSkipButtonPutAway { isSkipButtonPutAway = false }
    }

    /// What happens at `segment`: as Settings' Skip Buttons say, and at an episode's credits, as Credits
    /// says where a scene follows them: "Skip Credits" for Up Next, skipped for Automatic. Credits that
    /// run to the end offer the next episode instead (`followUpNext(to:status:)`), and nothing happens at
    /// anything else's.
    private func skipping(_ segment: MediaSegment) -> SegmentSkipping {
        guard segment.kind == .credits else { return playbackDefaults.skipping(segment.kind) }
        guard upNextSource != nil, isFollowedByScene(segment) else { return .off }
        return switch playbackDefaults.credits {
        case .off: .off
        case .upNext: .button
        case .automatic: .automatic
        }
    }

    /// "Skip Intro", and the like.
    static func skipTitle(for kind: MediaSegmentKind) -> String {
        switch kind {
        case .intro: "Skip Intro"
        case .recap: "Skip Recap"
        case .preview: "Skip Preview"
        case .commercial: "Skip Commercial"
        case .credits: "Skip Credits"
        }
    }

    // MARK: Up Next

    /// How a player of an episode moves on to the next one as it ends (Up Next), as Settings' Credits says.
    public struct UpNext {
        /// How many episodes in a row Up Next or Automatic played, with nothing pressed, up to this one.
        let autoplays: Int
        /// How long the thumbnail counts down, at most.
        let countdown: Duration
        /// Where the next episode's still comes from.
        let images: (any MediaImageResolver)?
        /// Finds the episode after this one, and where it plays from, or nil after the last.
        let find: @MainActor () async -> (episode: MediaItem, start: PlaybackStart)?
        /// Asks ahead where an episode plays from, as it's offered.
        let prepare: @MainActor (MediaItem) -> Void
        /// A player for an episode, from where it starts, in the engine handed to it, after so many played
        /// in a row with nothing pressed; nil if it can't be made, such as with the profile closed.
        let makePlayer: @MainActor (_ episode: MediaItem, _ start: PlaybackStart, _ engine: any PlaybackEngine, _ autoplays: Int) -> PlayerViewModel?

        public init(
            autoplays: Int = 0,
            countdown: Duration = UpNextViewModel.countdown,
            images: (any MediaImageResolver)?,
            find: @escaping @MainActor () async -> (episode: MediaItem, start: PlaybackStart)?,
            prepare: @escaping @MainActor (MediaItem) -> Void = { _ in },
            makePlayer: @escaping @MainActor (_ episode: MediaItem, _ start: PlaybackStart, _ engine: any PlaybackEngine, _ autoplays: Int) -> PlayerViewModel?
        ) {
            self.autoplays = autoplays
            self.countdown = countdown
            self.images = images
            self.find = find
            self.prepare = prepare
            self.makePlayer = makePlayer
        }
    }

    /// A player for the episode after this one, which this one has handed its engine to: it takes this
    /// one's place on screen.
    public struct Successor {
        public let player: PlayerViewModel
        /// The episode it plays.
        public let episode: MediaItem
    }

    /// How long before the end the next episode's thumbnail shows, where the credits don't run to the
    /// end: unmarked, or with a scene after them (the owner's call, 10 s after 5 at first), as long as
    /// its countdown, so a thumbnail shown there counts down whole to the end.
    nonisolated static let upNextLead = Duration.seconds(10)
    /// How long before the end the credits must end for a scene to follow them: less is a fade to black.
    nonisolated static let sceneAfterCredits = Duration.seconds(5)
    /// How close after the credits' end a segment must start to follow straight on from them.
    nonisolated static let segmentGap = Duration.seconds(1)
    /// How many episodes in a row Up Next or Automatic plays, with nothing pressed, before asking whether
    /// anyone's still watching.
    nonisolated static let autoplaysBeforeAsking = 3

    /// Asks for the episode after this one once playback has started, in the background, so its
    /// thumbnail shows it the moment it's offered. With Credits off, or after the last episode, nothing's
    /// offered.
    private func findNextEpisode() {
        guard let upNextSource, playbackDefaults.credits != .off else { return }
        findingNextEpisode = Task { [weak self] in
            let found = await upNextSource.find()
            guard let self, !Task.isCancelled, let found else { return }
            nextEpisode = found
            info?.offer(nextEpisode: found.episode)
        }
    }

    /// The credits at the end, if the server has marked them.
    private var credits: MediaSegment? {
        segments.last { $0.kind == .credits }
    }

    /// Whether a scene follows `credits`: whether they, and anything marked straight after them, such as
    /// a preview of the next episode, end more than `sceneAfterCredits` before the media does.
    private func isFollowedByScene(_ credits: MediaSegment) -> Bool {
        guard duration > .zero else { return false }
        var end = credits.end
        for segment in segments where segment.start > credits.start && segment.start <= end + Self.segmentGap {
            end = max(end, segment.end)
        }
        return duration - end > Self.sceneAfterCredits
    }

    /// Whether the credits run to the end, so skipping them would end the episode: the next episode is
    /// offered as they start, in place of "Skip Credits".
    private var creditsRunToTheEnd: Bool {
        credits.map { !isFollowedByScene($0) } ?? false
    }

    /// Where the next episode is offered from: as the credits start, where they run to the end; else
    /// `upNextLead` before the end. Nil while the media's length isn't known.
    private var upNextStart: Duration? {
        guard duration > .zero else { return nil }
        if creditsRunToTheEnd, let credits { return credits.start }
        return max(.zero, duration - Self.upNextLead)
    }

    /// Whether the next episode's thumbnail shows, at the bottom trailing corner with focus: once it's
    /// offered, while the controls are hidden, as the skip button does, until it moves on.
    public var showsUpNext: Bool {
        upNext?.stage == .shown && !showsControls
    }

    /// Whether it's moving on to the next episode: presses do nothing then.
    private var isMovingOnToNextEpisode: Bool {
        upNext?.stage == .leaving || successor != nil
    }

    /// How long the thumbnail counts down as it shows: `UpNext.countdown`, or to the end of the media if
    /// that's sooner, so it never waits past the end; once the media has ended, the whole countdown.
    private var upNextCountdown: Duration {
        guard let upNextSource else { return .zero }
        let left = duration - playbackPosition
        guard engine?.status != .ended, left > .zero else { return upNextSource.countdown }
        return min(upNextSource.countdown, left)
    }

    /// Whether the end moves on to the next episode rather than closing: while its thumbnail is up or
    /// it's playing, or with one to move on to, as Credits says.
    private var movesOnAtEnd: Bool {
        upNext != nil || successor != nil
            || upNextSource != nil && playbackDefaults.credits != .off && nextEpisode != nil
    }

    /// Playback has moved on to `time`, the engine saying `status`: playing past where the next episode
    /// is offered from (`upNextStart`), or reaching the end, offers it. Landing past it by a seek
    /// doesn't, until the end, and going back before it takes the offer back, until playback plays past
    /// it again.
    private func followUpNext(to time: Duration, status: PlaybackStatus) {
        let cursor = upNextCursor
        upNextCursor = time
        let start = upNextStart
        if let upNext, upNext.stage == .shown, status != .ended, let start, time < start {
            upNext.stopCounting()
            self.upNext = nil
        }
        guard upNext == nil, successor == nil, nextEpisode != nil, playbackDefaults.credits != .off else { return }
        if status == .ended {
            offerNextEpisode()
        } else if status == .playing, let start, let cursor, cursor < start, time >= start {
            offerNextEpisode()
        }
    }

    /// Offers the next episode, asking ahead where it plays from: Automatic plays it at once as credits
    /// that run to the end start, the controls, menus and info panel going; otherwise its thumbnail
    /// shows at the corner whenever the controls are hidden, counting down as it shows, or, after
    /// `autoplaysBeforeAsking` played in a row with nothing pressed, asking first. Without the credits
    /// marked, Automatic shows the thumbnail too, since where they start is only a guess.
    private func offerNextEpisode() {
        guard let upNextSource, let next = nextEpisode else { return }
        let inARow = wasPressed ? 0 : upNextSource.autoplays
        let asksFirst = inARow >= Self.autoplaysBeforeAsking
        upNextSource.prepare(next.episode)
        let playsAtOnce = playbackDefaults.credits == .automatic && creditsRunToTheEnd && !asksFirst
        if playsAtOnce { clearForNextEpisode() }
        upNext = UpNextViewModel(
            episode: next.episode,
            images: upNextSource.images,
            asksFirst: asksFirst,
            stage: playsAtOnce ? .leaving : .shown
        ) { [weak self] in
            self?.moveOnToNextEpisode(pressed: false)
        }
    }

    /// The menus, the info panel and the controls go, as it moves on to the next episode at once.
    private func clearForNextEpisode() {
        closeMenu()
        if showsInfo {
            closingInfo?.cancel()
            holdsInfo = false
            showsInfo = false
        }
        hideControls()
    }

    /// Play on the info panel's Up Next tab: the next episode plays now, as Select on its thumbnail
    /// plays it, the panel and the controls going. Played before it's offered, this episode is reported
    /// stopped where playback is, rather than at its end, since it hasn't played that far.
    public func playNextEpisodeNow() {
        wasPressed = true
        guard !isMovingOnToNextEpisode, let upNextSource, let next = nextEpisode else { return }
        clearForNextEpisode()
        // Offered already: it moves on, as Select on the thumbnail does.
        if upNext != nil {
            moveOnToNextEpisode(pressed: true)
            return
        }
        upNextSource.prepare(next.episode)
        movedOnByPress = true
        movesOnEarly = true
        upNext = UpNextViewModel(episode: next.episode, images: upNextSource.images, asksFirst: false, stage: .leaving) {}
    }

    /// Select on the thumbnail: the next episode plays now.
    public func playUpNextNow() {
        guard upNext?.stage == .shown else { return }
        wasPressed = true
        moveOnToNextEpisode(pressed: true)
    }

    /// The thumbnail goes, and the picture fades away, for the next episode: by `pressed` Select, or the
    /// countdown.
    private func moveOnToNextEpisode(pressed: Bool) {
        guard let upNext, upNext.stage == .shown else { return }
        movedOnByPress = pressed
        upNext.leave()
    }

    /// The thumbnail and the picture have gone: this player tells the server it stopped at the end, so the
    /// episode is watched, and hands its engine to a player for the next episode (`successor`), which
    /// starts a play session of its own. Its view says, once they've gone.
    public func playNextEpisode() {
        guard upNext?.stage == .leaving, successor == nil, !isClosed, let engine, let upNextSource, let next = nextEpisode else { return }
        // Select starts the count over; the countdown or Automatic adds to it, unless something else
        // was pressed.
        let autoplays = movedOnByPress ? 0 : (wasPressed ? 0 : upNextSource.autoplays) + 1
        guard let player = upNextSource.makePlayer(next.episode, next.start, engine, autoplays) else { return }
        let end = duration > .zero && !movesOnEarly ? duration : playbackPosition
        letGo()
        reportStopped(at: end)
        successor = Successor(player: player, episode: next.episode)
    }

    // MARK: Tracks and quality

    /// The audio tracks to choose from, once it plays.
    public var audioTracks: [MediaTrack] {
        playing?.audioTracks ?? []
    }

    /// The audio track playing.
    public var audioTrack: MediaTrack.ID? {
        playing?.audioTrack
    }

    /// The subtitles to choose from, once it plays.
    public var subtitleTracks: [MediaTrack] {
        playing?.subtitleTracks ?? []
    }

    /// Whether subtitles show.
    public var showsSubtitles: Bool {
        playing?.subtitleTrack != nil
    }

    /// The subtitles chosen: those showing, else pictures waiting for Original, else those On shows.
    public var subtitleTrack: MediaTrack.ID? {
        playing?.subtitleTrack ?? heldPictureTrack ?? subtitlesOnShows
    }

    /// What On shows: those shown last, else the first in Settings' subtitle language, else the ones the
    /// media marks to use, else the first. Text, unless Style is Original or there are only pictures.
    private var subtitlesOnShows: MediaTrack.ID? {
        let text = subtitleTracks.filter(\.isText)
        let tracks = showsOriginalSubtitles || text.isEmpty ? subtitleTracks : text
        if let last = lastSubtitleTrack, tracks.contains(where: { $0.id == last }) { return last }
        if let code = playbackDefaults.subtitleLanguage,
            let inLanguage = tracks.first(where: { !$0.isForced && $0.language?.caseInsensitiveCompare(code) == .orderedSame }) {
            return inLanguage.id
        }
        return (tracks.first { $0.isDefault && !$0.isForced } ?? tracks.first)?.id
    }

    /// The name of `subtitleTrack`.
    public var subtitleTrackTitle: String? {
        subtitleTracks.first { $0.id == subtitleTrack }?.title
    }

    /// The qualities to choose from: Auto, Original, then the bitrates below the file's.
    public var qualities: [PlaybackQuality] {
        PlaybackQuality.choices(forBitrate: playing?.bitrate)
    }

    /// Plays audio track `id` from where playback is.
    public func selectAudioTrack(_ id: MediaTrack.ID) {
        guard let playing, playing.audioTrack != id, let track = playing.audioTracks.first(where: { $0.id == id }) else { return }
        if playing.method == .directPlay, track.delivery == .inStream {
            engine?.selectAudioTrack(track)
            self.playing?.audioTrack = id
            sendProgress()
        } else {
            changeStream { $0.audioTrack = id }
        }
    }

    /// Turns subtitles on, or off.
    public func showSubtitles(_ shows: Bool) {
        showSubtitleTrack(shows ? subtitlesOnShows : nil)
    }

    /// Shows subtitles `id`, turning them on.
    public func selectSubtitleTrack(_ id: MediaTrack.ID) {
        showSubtitleTrack(id)
    }

    /// Asks for streams as `quality` says, from where playback is. Original while the file plays as it is
    /// already changes nothing but what later streams are asked for.
    public func selectQuality(_ quality: PlaybackQuality) {
        guard let playing, quality != self.quality else { return }
        if quality == .original, playing.method == .directPlay {
            self.quality = quality
            return
        }
        changeStream(to: quality) { _ in }
    }

    /// Shows subtitles `id`, or none. Pictures show only while Style is Original: otherwise they're chosen
    /// but stay off, Style as it was, and whatever showed goes.
    private func showSubtitleTrack(_ id: MediaTrack.ID?) {
        guard let playing else { return }
        if let track = playing.subtitleTracks.first(where: { $0.id == id }), !track.isText, !showsOriginalSubtitles {
            heldPictureTrack = track.id
            lastSubtitleTrack = track.id
            applySubtitleTrack(nil)
        } else {
            heldPictureTrack = nil
            applySubtitleTrack(id)
        }
    }

    /// Shows subtitles `id`, or none. The server draws some into the picture, which takes a stream made
    /// with them, and a stream made without them to take them away.
    private func applySubtitleTrack(_ id: MediaTrack.ID?) {
        guard let playing, playing.subtitleTrack != id else { return }
        let track = id.flatMap { id in playing.subtitleTracks.first { $0.id == id } }
        if let id { lastSubtitleTrack = id }
        if track?.delivery == .transcoded || playing.showingSubtitleTrack?.delivery == .transcoded {
            changeStream { $0.subtitles = id.map(PlaybackRequest.Subtitles.track) ?? .off }
        } else {
            engine?.selectSubtitleTrack(track)
            self.playing?.subtitleTrack = id
            sendProgress()
        }
    }

    /// Asks for a stream like the one playing, but at `quality` and as `change` says, then plays it from
    /// where playback has got to, paused if it was, and has the server stop making the one it left. A
    /// newer change takes the place of one still on its way. If the server can't send it, the stream
    /// playing plays on, and if it's the file playing already, that plays on without opening it again,
    /// unless it `reopensSameFile`, as for subtitles the server has just added beside it.
    private func changeStream(to quality: PlaybackQuality? = nil, reopensSameFile: Bool = false, _ change: (inout PlaybackRequest) -> Void) {
        guard let playing, let engine else { return }
        let quality = quality ?? self.quality
        var request = PlaybackRequest(
            versionID: playing.versionID,
            audioTrack: playing.audioTrack,
            subtitles: playing.subtitleTrack.map(PlaybackRequest.Subtitles.track) ?? .off,
            // Auto streams no faster than Settings says.
            maxBitrate: quality == .auto ? playbackDefaults.autoMaxBitrate : quality.maxBitrate,
            playsOriginal: quality == .original,
            startPosition: playbackPosition
        )
        change(&request)
        changingStream?.cancel()
        changingStream = Task { [weak self, source, stopTranscoding] in
            guard let next = try? await source(request) else { return }
            // A stream it won't play, the server needn't go on making.
            guard let self, !Task.isCancelled else {
                await stopTranscoding?(next)
                return
            }
            if next.isSameFile(as: playing), !reopensSameFile {
                self.quality = quality
                return
            }
            // Playback stays where it was until the next stream is open, as it does through a seek: an
            // engine opening a stream can say it's at the start.
            let position = playbackPosition
            seekTarget = position
            defer { if seekTarget == position { finishSeeking() } }
            do {
                try await engine.load(next, startingAt: position)
                try Task.checkCancellation()
            } catch {
                // Closed, or a newer change took its place; anything else, the engine says itself.
                await stopTranscoding?(next)
                return
            }
            if !isPaused { engine.play() }
            self.playing = next
            self.quality = quality
            sendProgress()
            await stopTranscoding?(playing)
        }
    }

    /// Plays subtitles the server has just downloaded beside the version playing, from where playback
    /// is: the server numbers its streams anew with them (files beside the media first), so the stream's
    /// asked for again, on the audio track playing as it's numbered now, and the file opened again with
    /// them, paused if it was.
    private func subtitlesAdded(_ added: SubtitleSearchViewModel.Added) {
        guard !isClosed, let playing, added.versionID == nil || added.versionID == playing.versionID else { return }
        let audio = playing.audioTrack.flatMap { added.after.index(of: $0, in: added.before) }
        lastSubtitleTrack = added.stream.index
        heldPictureTrack = nil
        changeStream(reopensSameFile: true) { request in
            request.audioTrack = audio
            request.subtitles = .track(added.stream.index)
        }
    }

    /// Shows Find Subtitles as a sheet of its own, or closes it.
    public func showSubtitleSearch(_ shows: Bool) {
        wasPressed = true
        showsSubtitleSearch = shows && subtitleSearch?.isOffered == true
    }

    /// Narrows the audio's range, or stops, and remembers it for the next player.
    public func setReducesLoudSounds(_ reduces: Bool) {
        guard reduces != reducesLoudSounds else { return }
        reducesLoudSounds = reduces
        preferences.set(reduces, forKey: Self.reducesLoudSoundsKey)
        engine?.setReducesLoudSounds(reduces)
    }

    /// Makes `change` to how this device plays, as Settings' Video and Audio would, for every player
    /// from now on, and has the engine play on so: at once where it can, else opening the file again at
    /// the playhead, paused or playing as it was. A stream the server makes has none of them to change,
    /// so they apply once the file plays as it is.
    private func changePlayback(_ change: (DevicePreferences) -> Void) {
        guard let devicePreferences else { return }
        change(devicePreferences)
        engine?.setPreferences(devicePreferences.playback)
    }

    /// Chooses the system caption style `id`, for every app, as the system player's Style menu does.
    /// Subtitles drawn as pictures can't take it, so they're turned off until Original is chosen again.
    public func chooseCaptionStyle(_ id: CaptionStyleOption.ID) {
        captionStyles.choose(id)
        chosenCaptionStyle = id
        setShowsOriginalSubtitles(false)
        if let showing = playing?.showingSubtitleTrack, !showing.isText {
            heldPictureTrack = showing.id
            applySubtitleTrack(nil)
        }
    }

    /// Shows subtitles as the file has them, its own colors and pictures as the disc drew them, and
    /// keeps it for the item. It never turns subtitles on: pictures chosen meanwhile show with On.
    public func chooseOriginalSubtitles() {
        setShowsOriginalSubtitles(true)
    }

    private func setShowsOriginalSubtitles(_ original: Bool) {
        guard original != showsOriginalSubtitles else { return }
        showsOriginalSubtitles = original
        rememberOriginalSubtitles?(original)
    }

    // MARK: Menus

    /// The menus, in the order they show: Subtitles while there are any, Audio, and More.
    public var menus: [PlayerMenu] {
        [subtitlesMenu, audioMenu, moreMenu].compactMap { $0 }
    }

    /// The menu open, or the submenu opened from it.
    public var openMenu: PlayerMenu? {
        guard let root = openMenuIDs.first, var menu = menus.first(where: { $0.id == root }) else { return nil }
        for id in openMenuIDs.dropFirst() {
            guard let submenu = menu.sections.flatMap(\.items).compactMap(\.submenu).first(where: { $0.id == id }) else { return nil }
            menu = submenu
        }
        return menu
    }

    /// How deep what's open is: 1 for a menu, 2 for a submenu opened from it, 0 for none.
    public var openMenuDepth: Int {
        openMenuIDs.count
    }

    /// Menu `id`, or a submenu of that name, as it is now, open or not: a menu closing shows what's
    /// chosen in it as it goes.
    public func menu(_ id: PlayerMenu.ID) -> PlayerMenu? {
        var menus = menus
        while let menu = menus.popLast() {
            if menu.id == id { return menu }
            menus += menu.sections.flatMap(\.items).compactMap(\.submenu)
        }
        return nil
    }

    /// Opens menu `id`, with focus on its first item.
    public func openMenu(_ id: PlayerMenu.ID) {
        wasPressed = true
        guard let menu = menus.first(where: { $0.id == id }) else { return }
        openMenuIDs = [id]
        setOpenMenuRoot()
        menuFocus = menu.firstFocus(asSubmenu: false)
    }

    /// Select on an item: a choice is made and closes the menu, a toggle flips, and a submenu opens in
    /// the menu's place, with focus on what's chosen in it.
    public func choose(_ item: PlayerMenu.Item) {
        switch item.kind {
        case .submenu(let submenu):
            // Such as a search starting.
            item.action()
            openMenuIDs.append(submenu.id)
            menuFocus = submenu.firstFocus(asSubmenu: true)
        case .toggle:
            item.action()
        case .choice:
            item.action()
            closeMenu()
        case .button:
            // The player's menus have none.
            item.action()
        }
    }

    /// A choice made in one of the system's menus, as on an iPhone, iPad or Mac, which open submenus
    /// themselves: a search opens its sheet (`showsSubtitleSearch`), and anything else is as `choose(_:)`
    /// has it.
    public func chooseFromSystemMenu(_ item: PlayerMenu.Item) {
        if item.isSearch {
            showSubtitleSearch(true)
        } else {
            choose(item)
        }
    }

    /// Menu: back to the menu a submenu opened from, with focus on where it opened from, or closed.
    public func goBackInMenu() {
        guard let closing = openMenuIDs.popLast() else { return }
        setOpenMenuRoot()
        menuFocus = openMenu?.sections.flatMap(\.items).first { $0.submenu?.id == closing }?.id
    }

    public func closeMenu() {
        openMenuIDs = []
        setOpenMenuRoot()
        menuFocus = nil
    }

    /// Changes `openMenuRoot` only when another menu, or none, is open, so what follows it alone isn't
    /// drawn again as submenus open and close.
    private func setOpenMenuRoot() {
        if openMenuRoot != openMenuIDs.first { openMenuRoot = openMenuIDs.first }
    }

    /// On or Off, and which under Language, with Find Subtitles… or Report Subtitles… where the profile
    /// may, and how they look under Style: Original, then the system's caption styles. Without any, Find
    /// Subtitles… alone, else nil.
    private var subtitlesMenu: PlayerMenu? {
        let search = subtitleSearch.flatMap { search in
            search.menu(inPlayer: true).map { menu in
                PlayerMenu.Item(id: "find", title: "\(menu.title)…", kind: .submenu(menu), isSearch: true) { [weak self] in
                    self?.wasPressed = true
                }
            }
        }
        guard !subtitleTracks.isEmpty else {
            guard let search else { return nil }
            return PlayerMenu(id: "subtitles", title: "Subtitles", sections: [
                PlayerMenu.Section(id: "find", header: "Subtitles", items: [search]),
            ])
        }
        let styles = captionStyleOptions
        var languageSections = [
            PlayerMenu.Section(id: "tracks", header: "Language", items: subtitleTracks.map { track in
                PlayerMenu.Item(id: "\(track.id)", title: track.title, kind: .choice(isChosen: track.id == subtitleTrack)) { [weak self] in
                    self?.selectSubtitleTrack(track.id)
                }
            }),
        ]
        if let search { languageSections.append(PlayerMenu.Section(id: "find", header: nil, items: [search])) }
        let language = PlayerMenu(id: "subtitles.language", title: "Language", sections: languageSections)
        let style = PlayerMenu(id: "subtitles.style", title: "Style", sections: [
            PlayerMenu.Section(id: "styles", header: "Style", items: [
                PlayerMenu.Item(id: Self.originalStyleID, title: "Original", kind: .choice(isChosen: showsOriginalSubtitles), captionStyle: .original) { [weak self] in
                    self?.chooseOriginalSubtitles()
                },
            ] + styles.map { option, appearance in
                let isChosen = !showsOriginalSubtitles && option.id == chosenCaptionStyle
                return PlayerMenu.Item(id: option.id, title: option.name, kind: .choice(isChosen: isChosen), captionStyle: appearance) { [weak self] in
                    self?.chooseCaptionStyle(option.id)
                }
            }),
        ])
        return PlayerMenu(id: "subtitles", title: "Subtitles", sections: [
            PlayerMenu.Section(id: "shows", header: "Subtitles", items: [
                PlayerMenu.Item(id: "on", title: "On", kind: .choice(isChosen: showsSubtitles)) { [weak self] in self?.showSubtitles(true) },
                PlayerMenu.Item(id: "off", title: "Off", kind: .choice(isChosen: !showsSubtitles)) { [weak self] in self?.showSubtitles(false) },
            ]),
            PlayerMenu.Section(id: "options", header: nil, items: [
                PlayerMenu.Item(id: "language", title: "Language", detail: subtitleTrackTitle, kind: .submenu(language)),
                PlayerMenu.Item(id: "style", title: "Style", detail: styleName, kind: .submenu(style)),
            ]),
        ])
    }

    /// The name of the style chosen.
    private var styleName: String? {
        showsOriginalSubtitles ? "Original" : captionStyleOptions.first { $0.0.id == chosenCaptionStyle }?.0.name
    }

    /// Reduce Loud Sounds, then which track, then Report Audio… where the profile may.
    private var audioMenu: PlayerMenu {
        let adjustments = PlayerMenu.Section(id: "adjustments", header: "Audio Adjustments", items: [
            PlayerMenu.Item(id: "reduceLoudSounds", title: "Reduce Loud Sounds", detail: notForThisStream, kind: .toggle(isOn: reducesLoudSounds)) { [weak self] in
                guard let self else { return }
                setReducesLoudSounds(!reducesLoudSounds)
            },
        ])
        let tracks = PlayerMenu.Section(id: "tracks", header: "Audio Track", items: audioTracks.map { track in
            PlayerMenu.Item(id: "\(track.id)", title: track.title, kind: .choice(isChosen: track.id == audioTrack)) { [weak self] in
                self?.selectAudioTrack(track.id)
            }
        })
        var sections = tracks.items.isEmpty ? [adjustments] : [adjustments, tracks]
        if let report = audioReport?.menu() {
            sections.append(PlayerMenu.Section(id: "report", header: nil, items: [
                PlayerMenu.Item(id: "report", title: "\(report.title)…", kind: .submenu(report)) { [weak self] in
                    self?.wasPressed = true
                },
            ]))
        }
        return PlayerMenu(id: "audio", title: "Audio", sections: sections)
    }

    /// Quality, which opens Auto and the bitrates, then Video Playback and Audio Playback, the device's
    /// settings from Settings' Video and Audio, with their names and choices.
    private var moreMenu: PlayerMenu {
        let qualities = PlayerMenu(id: "more.quality", title: "Quality", sections: [
            PlayerMenu.Section(id: "qualities", header: "Quality", items: qualities.map { quality in
                PlayerMenu.Item(id: quality.name, title: quality.name, kind: .choice(isChosen: quality == self.quality)) { [weak self] in
                    self?.selectQuality(quality)
                }
            }),
        ])
        var items = [PlayerMenu.Item(id: "quality", title: "Quality", detail: quality.name, kind: .submenu(qualities))]
        if let devicePreferences {
            items += [
                PlayerMenu.Item(id: "videoPlayback", title: "Video Playback", detail: notForThisStream, kind: .submenu(videoPlaybackMenu(devicePreferences))),
                PlayerMenu.Item(id: "audioPlayback", title: "Audio Playback", detail: notForThisStream, kind: .submenu(audioPlaybackMenu(devicePreferences))),
            ]
        }
        return PlayerMenu(id: "more", title: "More", sections: [
            PlayerMenu.Section(id: "options", header: nil, items: items),
        ])
    }

    /// Dolby Vision FEL, which opens its choices, and upscaling.
    private func videoPlaybackMenu(_ device: DevicePreferences) -> PlayerMenu {
        let fel = choices(
            "more.video.fel", title: "Dolby Vision FEL", DolbyVisionFEL.allCases, chosen: device.dolbyVisionFEL,
            id: \.rawValue, name: SettingsViewModel.name(of:)
        ) { [weak self] fel in self?.changePlayback { $0.dolbyVisionFEL = fel } }
        return PlayerMenu(id: "more.video", title: "Video Playback", sections: [
            PlayerMenu.Section(id: "settings", header: "Video Playback", items: [
                PlayerMenu.Item(id: "fel", title: "Dolby Vision FEL", detail: noting(SettingsViewModel.name(of: device.dolbyVisionFEL)), kind: .submenu(fel)),
                PlayerMenu.Item(id: "upscale", title: "Upscale SD and 720p", detail: notForThisStream, kind: .toggle(isOn: device.upscalesLowResolution)) { [weak self] in
                    self?.changePlayback { $0.upscalesLowResolution.toggle() }
                },
            ]),
        ])
    }

    /// Lossless Object Rendering, Lossless Audio and Audio Delay, which open their choices, Enhance
    /// Dialogue and Downmix to Stereo.
    private func audioPlaybackMenu(_ device: DevicePreferences) -> PlayerMenu {
        let objectAudio = choices(
            "more.audio.objectAudio", title: "Lossless Object Rendering", [nil] + SpeakerLayout.allCases.map(Optional.some),
            chosen: device.objectAudioLayout, id: { $0?.rawValue ?? "off" }, name: { $0?.rawValue ?? "Off" }
        ) { [weak self] layout in self?.changePlayback { $0.objectAudioLayout = layout } }
        let lossless = choices(
            "more.audio.lossless", title: "Lossless Audio", LosslessAudio.allCases, chosen: device.losslessAudio,
            id: \.rawValue, name: SettingsViewModel.name(of:)
        ) { [weak self] lossless in self?.changePlayback { $0.losslessAudio = lossless } }
        let delay = choices(
            "more.audio.delay", title: "Audio Delay", SettingsViewModel.audioDelays, chosen: device.audioDelay,
            id: { "\($0.components.seconds * 1000 + $0.components.attoseconds / 1_000_000_000_000_000)" }, name: SettingsViewModel.name(ofDelay:)
        ) { [weak self] delay in self?.changePlayback { $0.audioDelay = delay } }
        return PlayerMenu(id: "more.audio", title: "Audio Playback", sections: [
            PlayerMenu.Section(id: "settings", header: "Audio Playback", items: [
                PlayerMenu.Item(id: "objectAudio", title: "Lossless Object Rendering", detail: noting(device.objectAudioLayout?.rawValue ?? "Off"), kind: .submenu(objectAudio)),
                PlayerMenu.Item(id: "lossless", title: "Lossless Audio", detail: noting(SettingsViewModel.name(of: device.losslessAudio)), kind: .submenu(lossless)),
                PlayerMenu.Item(id: "dialogue", title: "Enhance Dialogue", detail: notForThisStream, kind: .toggle(isOn: device.enhancesDialogue)) { [weak self] in
                    self?.changePlayback { $0.enhancesDialogue.toggle() }
                },
                PlayerMenu.Item(id: "stereo", title: "Downmix to Stereo", detail: notForThisStream, kind: .toggle(isOn: device.downmixesToStereo)) { [weak self] in
                    self?.changePlayback { $0.downmixesToStereo.toggle() }
                },
                PlayerMenu.Item(id: "delay", title: "Audio Delay", detail: noting(SettingsViewModel.name(ofDelay: device.audioDelay)), kind: .submenu(delay)),
            ]),
        ])
    }

    /// A submenu of `values`, under its title, `chosen` checked, choosing one with `choose`.
    private func choices<Value: Equatable>(
        _ menuID: PlayerMenu.ID,
        title: String,
        _ values: [Value],
        chosen: Value,
        id: (Value) -> String,
        name: (Value) -> String,
        choose: @escaping @MainActor (Value) -> Void
    ) -> PlayerMenu {
        PlayerMenu(id: menuID, title: title, sections: [
            PlayerMenu.Section(id: "choices", header: title, items: values.map { value in
                PlayerMenu.Item(id: id(value), title: name(value), kind: .choice(isChosen: value == chosen)) { choose(value) }
            }),
        ])
    }

    /// Whether what's playing is a stream the server makes, whose picture and sound AVPlayer owns: the
    /// device's video and audio settings, and Reduce Loud Sounds, can't change it.
    private var isServersStream: Bool {
        playing?.method == .transcode
    }

    /// Said under a setting that can't change what's playing (`isServersStream`), else nil.
    private var notForThisStream: String? {
        isServersStream ? Self.notForThisStream : nil
    }

    /// `value`, with `notForThisStream` after it in a stream the server makes.
    private func noting(_ value: String) -> String {
        isServersStream ? "\(value) · \(Self.notForThisStream)" : value
    }

    static let notForThisStream = "Not for this stream"

    // MARK: Remote control

    /// Whether another app, or the server's dashboard, has asked it to stop: its view closes it then, as
    /// Back does, as it does once it has played to the end.
    public private(set) var isStopRequested = false

    /// Pauses, for another app or the server's dashboard, as Play/Pause does: the controls show, staying
    /// while it's paused, and the server hears it. Only once it plays; paused already, nothing changes.
    public func pause() {
        guard let engine, playing != nil, !isPaused else { return }
        isPaused = true
        isPausedUntouched = true
        engine.pause()
        showControls()
        sendProgress()
    }

    /// Moves playback to `position`, within the media, for another app or the server's dashboard, as a
    /// skip moves it: the bar goes straight there, it plays or stays paused as it was, and the server
    /// hears where at once, as with Start Over. A spot picked while scrubbing, or the needle moving by
    /// itself, gives way to it. Only once it plays.
    public func seek(toPosition position: Duration) {
        guard engine != nil, playing != nil, !isMovingOnToNextEpisode else { return }
        isPausedUntouched = false
        stopDriving()
        if isScrubbing { moveSpot(to: nil) }
        seek(to: duration > .zero ? min(max(position, .zero), duration) : max(position, .zero))
        showControls()
        sendProgress()
    }

    /// Stops, for another app or the server's dashboard: its view closes it, as Back does.
    public func stop() {
        guard !isClosed, !isStopRequested else { return }
        isStopRequested = true
    }

    // MARK: Reports

    /// How often it tells the server where playback is, as Jellyfin's web client does.
    public nonisolated static let progressInterval = Duration.seconds(10)

    /// Sends `report` once the reports before it have gone, so the server hears them in order: it saves
    /// the position from each, and a report arriving after the one saying it stopped would undo it.
    private func send(_ report: @escaping () async -> Void) {
        let previous = lastReport
        lastReport = Task {
            await previous?.value
            await report()
        }
    }

    /// Tells the server where playback is, and whether it's paused, once it has started.
    private func sendProgress() {
        guard let playing, let reportProgress else { return }
        let position = playbackPosition
        let isPaused = isPaused
        send { await reportProgress(playing, position, isPaused) }
    }

    private func startReportingProgress() {
        reportingProgress = Task { [weak self, progressInterval] in
            while true {
                do { try await Task.sleep(for: progressInterval) } catch { return }
                guard let self else { return }
                sendProgress()
            }
        }
    }

    /// Stops playing, and lets go of the media. If it had started, the server hears where it stopped:
    /// the end, if it played to the end. Closing again does nothing.
    public func close() {
        guard !isClosed else { return }
        let position = hasEnded ? duration : playbackPosition
        letGo()
        engine?.stop()
        reportStopped(at: position)
    }

    /// Stops everything it does as playback goes on, as it closes or hands its engine over. Its engine
    /// is left as it is.
    private func letGo() {
        isClosed = true
        hidingControls?.cancel()
        driving?.cancel()
        clearingSkipHint?.cancel()
        loadingPreview?.cancel()
        loadingSegments?.cancel()
        followingCorner?.cancel()
        timingOutSkipButton?.cancel()
        findingNextEpisode?.cancel()
        upNext?.stopCounting()
        followingPlayback?.cancel()
        followingEnd?.cancel()
        followingPictureInPicture?.cancel()
        loading?.cancel()
        changingStream?.cancel()
        reportingProgress?.cancel()
    }

    /// Tells the server playback stopped at `position`, if it had started.
    private func reportStopped(at position: Duration) {
        guard let playing, let reportStopped else { return }
        self.playing = nil
        send { await reportStopped(playing, position) }
    }

    /// "Severance · S1E5" for an episode, else nil.
    static func subtitle(for item: MediaItem) -> String? {
        guard let episode = item.episode else { return nil }
        let parts = [episode.seriesName, episode.shortLabel].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func fail(with error: any Error) {
        failure = describe(error)
    }
}

private extension PlaybackSource {
    /// Whether it's the file `other` plays, as it is, with the same tracks, so there's nothing to open
    /// again.
    func isSameFile(as other: PlaybackSource) -> Bool {
        method == .directPlay && other.method == .directPlay && versionID == other.versionID
            && audioTrack == other.audioTrack && subtitleTrack == other.subtitleTrack
    }
}
