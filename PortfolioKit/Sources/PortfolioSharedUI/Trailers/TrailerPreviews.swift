import Foundation
import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import SwiftUI

/// Trailers playing in place of a card's landscape art while browsing: one at a time, in one engine, in
/// the card it's asked to play in (`play(in:after:onStart:onEnd:)`), which draws its picture over the art
/// once it plays (`MediaCardViewModel.trailerSurface`, `showsTrailer`) and fades back to the art at its
/// end. What drives a card's motion says when: a poster as it widens, the open card of a row, a card at
/// full screen, Home's banner. One card's trailer plays on as the card moves, from a wide poster to its
/// platter and on to full screen.
///
/// It plays from `Metrics.start` in, and stops `Metrics.endMargin` before its end, fading back to the art
/// as it would at its end.
///
/// Where each item's trailer plays from is found once (`findSource`), and kept for `sourceLifetime`.
/// While held (`isHeld`: the player up, the app away), nothing plays, and the engine is let go of, so it
/// holds nothing of the screen's or the sound's while the player has them.
///
/// A trailer stopped as focus moves on is paused at once, its picture gone, and the engine stopped only
/// `stopDelay` later (`stopEngine()`): stopping AetherEngine's software decoder, which a VP9 trailer
/// plays through, closes it on the main thread, waiting for its decoding threads, so stopping at once
/// put that wait on the first frames of the focus move. Paused, the decoder has gone idle by then.
@MainActor
@Observable
public final class TrailerPreviews {
    /// Where an item's trailer plays from, or nil if it has none.
    public typealias FindSource = @MainActor (MediaItem) async throws -> PlaybackSource?
    public typealias MakeEngine = @MainActor () throws -> any PlaybackEngine

    /// Makes the engine trailers play in, as the first plays: one that never changes the TV's mode.
    /// Without one, nothing plays.
    @ObservationIgnored public var makeEngine: MakeEngine?
    /// Whether no trailer may play, such as while the player is up or the app isn't active. Holding
    /// stops what plays.
    @ObservationIgnored public var isHeld = false {
        didSet {
            guard isHeld, !oldValue else { return }
            stop()
            stopping?.cancel()
            stopping = nil
            engine?.stop()
            engine = nil
        }
    }

    @ObservationIgnored private let findSource: FindSource
    @ObservationIgnored private let readsMuted: @MainActor () -> Bool
    @ObservationIgnored private let savesMuted: (@MainActor (Bool) -> Void)?
    /// Where each item's trailer plays from, by its server too: Jellyfin makes an item's ID from its
    /// file's path, so two servers reading the same folders give their items the same IDs.
    @ObservationIgnored private var sources: [MediaItem.Key: Lookup] = [:]
    @ObservationIgnored private var engine: (any PlaybackEngine)?
    /// The card a trailer plays in, or is about to.
    @ObservationIgnored private weak var card: MediaCardViewModel?
    @ObservationIgnored private var playing: Task<Void, Never>?
    /// The engine's stop, once it has rested paused (`stopEngine()`).
    @ObservationIgnored private var stopping: Task<Void, Never>?
    @ObservationIgnored private var onEnd: (() -> Void)?

    private struct Lookup {
        let task: Task<PlaybackSource?, Never>
        let asked: ContinuousClock.Instant
    }

    /// - Parameters:
    ///   - findSource: where an item's trailer plays from.
    ///   - isMuted: whether trailers play without sound (Settings' Mute Previews), read as each starts.
    ///     Otherwise they play at half their level.
    ///   - setMuted: saves whether they do, as a trailer's mute button changes it (`setMuted(_:)`).
    ///   - makeEngine: makes the engine trailers play in.
    public init(
        findSource: @escaping FindSource,
        isMuted: @escaping @MainActor () -> Bool = { false },
        setMuted: (@MainActor (Bool) -> Void)? = nil,
        makeEngine: MakeEngine? = nil
    ) {
        self.findSource = findSource
        readsMuted = isMuted
        savesMuted = setMuted
        self.makeEngine = makeEngine
    }

    /// Whether trailers play without sound: Settings' Mute Previews. A view reading it follows
    /// `setMuted(_:)`, and the preference too where that's observable.
    public var isMuted: Bool {
        _ = muteChanges
        return readsMuted()
    }

    /// Mutes or unmutes trailers, the one playing at once, and saves it as Settings' Mute Previews, so
    /// those that play next follow it too: what a trailer's mute button does.
    public func setMuted(_ isMuted: Bool) {
        savesMuted?(isMuted)
        muteChanges += 1
        engine?.volume = isMuted ? 0 : Metrics.volume
    }

    /// Counts `setMuted(_:)`, so whatever reads `isMuted` is drawn again whether or not the preference
    /// it reads is observable.
    private var muteChanges = 0

    /// Finds where `item`'s trailer plays from ahead of playing it, such as once focus has rested on its
    /// poster: a trailer the server streams starts getting ready then.
    public func prepare(_ item: MediaItem) {
        guard !isHeld else { return }
        _ = lookup(for: item)
    }

    /// Whether a trailer plays in `card`, or is about to.
    public func isPlaying(in card: MediaCardViewModel) -> Bool {
        self.card === card
    }

    /// Plays the trailer of `card`'s item in it, after `delay`, unless it plays there already; whatever
    /// plays elsewhere stops at once. Its picture fades in over the card's art once it plays, and back
    /// out at its end, when the card no longer plays it. An item with no trailer plays nothing.
    ///
    /// - Parameters:
    ///   - onStart: runs as its picture starts to show.
    ///   - onEnd: runs once one that started has played to its end, or failed partway: not if it's
    ///     stopped, nor if nothing played.
    public func play(in card: MediaCardViewModel, after delay: Duration = .zero, onStart: (() -> Void)? = nil, onEnd: (() -> Void)? = nil) {
        guard !isHeld, self.card !== card else { return }
        stop()
        self.card = card
        self.onEnd = onEnd
        let item = card.item
        playing = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let lookup = self?.lookup(for: item) else { return }
            let source = await lookup.value
            guard !Task.isCancelled, let self, self.card === card else { return }
            guard let source else {
                finish(in: card)
                return
            }
            await run(source, in: card, onStart: onStart)
        }
    }

    /// Stops the trailer playing in `card`, or in any card without one, at once: its picture and sound
    /// go, the card's art showing again, and the engine stops a moment later (`stopEngine()`). A card
    /// that plays none is left be.
    public func stop(in card: MediaCardViewModel? = nil) {
        guard let current = self.card, card == nil || card === current else { return }
        playing?.cancel()
        playing = nil
        onEnd = nil
        self.card = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            current.showsTrailer = false
            current.trailerSurface = nil
            current.trailerSubtitles = nil
        }
        stopEngine()
    }

    // MARK: Private

    private func lookup(for item: MediaItem) -> Task<PlaybackSource?, Never> {
        if let known = sources[item.key], known.asked.duration(to: .now) < Metrics.sourceLifetime {
            return known.task
        }
        let key = item.key
        let task = Task { [weak self, findSource] () -> PlaybackSource? in
            do {
                return try await findSource(item)
            } catch {
                // Asked again next time.
                self?.sources[key] = nil
                return nil
            }
        }
        sources[key] = Lookup(task: task, asked: .now)
        return task
    }

    /// Opens `source` in the engine, the card's picture there unseen until it plays, then plays it and
    /// follows it to its end.
    private func run(_ source: PlaybackSource, in card: MediaCardViewModel, onStart: (() -> Void)?) async {
        guard let engine = engine ?? (try? makeEngine?()) else {
            finish(in: card)
            return
        }
        self.engine = engine
        // It opens the trailer in place of the one it was stopping.
        stopping?.cancel()
        stopping = nil
        engine.volume = readsMuted() ? 0 : Metrics.volume
        card.trailerSurface = engine.surface
        card.trailerSubtitles = engine.subtitles
        do {
            try await engine.load(source, startingAt: Metrics.start)
        } catch {
            guard !Task.isCancelled else { return }
            failed(card)
            return
        }
        guard !Task.isCancelled, self.card === card else { return }
        engine.play()
        // Its status, and whether it has reached where it stops, before its end.
        let updates = Observations { @MainActor [weak self] in
            (engine.status, self?.stopPoint(of: engine).map { engine.currentTime >= $0 } ?? false)
        }
        for await (status, isAtStop) in updates {
            guard !Task.isCancelled, self.card === card else { return }
            switch status {
            case .playing where isAtStop:
                // It stops before its end, as it fades back to the art.
                engine.pause()
                finish(in: card)
                return
            case .playing where !card.showsTrailer:
                withAnimation(Metrics.fadeIn) { card.showsTrailer = true }
                onStart?()
            case .ended:
                finish(in: card)
                return
            case .failed:
                failed(card)
                return
            default:
                break
            }
        }
    }

    /// Where a trailer playing in `engine` stops: `Metrics.endMargin` before its end, unless it's too
    /// short to play anything from `Metrics.start` to there, when it plays to its end. Nil until how long
    /// it is is known.
    private func stopPoint(of engine: any PlaybackEngine) -> Duration? {
        let duration = engine.duration
        guard duration > .zero else { return nil }
        let stop = duration - Metrics.endMargin
        return stop > Metrics.start ? stop : duration
    }

    /// The trailer in `card` couldn't play: it ends, and where it plays from is asked again next time, as
    /// a trailer the server had may have gone since.
    private func failed(_ card: MediaCardViewModel) {
        sources[card.item.key] = nil
        finish(in: card)
    }

    /// The trailer in `card` has played to its end, failed, or has none: its picture fades back to the
    /// art, then goes, and the engine stops, unless another has started meanwhile.
    private func finish(in card: MediaCardViewModel) {
        guard self.card === card else { return }
        let started = card.showsTrailer
        let onEnd = self.onEnd
        self.card = nil
        self.onEnd = nil
        playing = nil
        withAnimation(Metrics.fadeOut) { card.showsTrailer = false }
        // Once it has faded: timed rather than an animation's completion, which a card no view shows
        // would never call.
        Task { [weak self] in
            try? await Task.sleep(for: Metrics.fadeOutDuration)
            guard let self, self.card !== card else { return }
            card.trailerSurface = nil
            card.trailerSubtitles = nil
            if self.card == nil { stopEngine() }
        }
        if started { onEnd?() }
    }

    /// Pauses the engine at once, and stops it `stopDelay` later unless another trailer has started
    /// meanwhile, once its decoder has gone idle, so the stop doesn't hold up what moves meanwhile.
    private func stopEngine() {
        guard let engine else { return }
        engine.pause()
        stopping?.cancel()
        stopping = Task { [weak self] in
            try? await Task.sleep(for: Metrics.stopDelay)
            guard !Task.isCancelled, let self, self.card == nil else { return }
            stopping = nil
            engine.stop()
        }
    }
}

extension TrailerPreviews {
    enum Metrics {
        /// Where a trailer starts, from its beginning: 10 s in, from 5, the owner's call ("Make trailers
        /// start 10 seconds after they begin instead of 5").
        static let start = Duration.seconds(10)
        /// How long before its end a trailer stops, the owner's call ("end at least 10 seconds before
        /// their end"), where most trailers have their credits and dates. One too short to play anything
        /// from `start` to there plays to its end.
        static let endMargin = Duration.seconds(10)
        /// How a trailer's picture comes in over the art once it plays, and goes back to it at its end.
        /// Mine.
        static let fadeIn = Animation.easeInOut(duration: 0.5)
        static let fadeOutDuration = Duration.milliseconds(500)
        static let fadeOut = Animation.easeInOut(duration: 0.5)
        /// How loud a trailer plays, of as loud as it is, unless previews are muted: low enough not to
        /// startle, as #70 asks. Mine.
        static let volume = 0.5
        /// How long where an item's trailer plays from is kept before it's asked again, for a server
        /// that has downloaded one since: mine.
        static let sourceLifetime = Duration.seconds(3600)
        /// How long a stopped trailer rests paused before its engine stops: long enough for AetherEngine's
        /// decoding threads to go idle and for a focus move to have settled. Mine.
        static let stopDelay = Duration.seconds(1)
    }
}

extension EnvironmentValues {
    /// The open profile's trailers, which a card hosting one plays in.
    @Entry public var trailerPreviews: TrailerPreviews?
}
