import Foundation
import Observation
import PortfolioShared

/// The next episode's thumbnail, which the player offers as an episode ends (Up Next), at the bottom
/// trailing corner where the skip button shows (the owner's call, in place of the system player's content
/// proposal, whose picture shrinks into a frame beside its card): the next episode's still, its number
/// and name, and a countdown to playing it. The player (`PlayerViewModel`) makes it, counts it down while
/// it shows, and moves it on.
///
/// It counts down as long as it's told, and says when it reaches zero (`onCountdownEnd`). After several
/// episodes in a row played with nothing pressed, it asks first instead (`asksFirst`), and plays nothing
/// until Select.
@MainActor
@Observable
public final class UpNextViewModel {
    /// Where it is.
    public enum Stage: Hashable, Sendable {
        /// Offered: it shows while the controls are hidden, counting down unless it asks first.
        case shown
        /// Moving on to the next episode: it goes, and the picture fades away.
        case leaving
    }

    /// The episode it offers.
    public let episode: MediaItem
    /// Where its still is, if it has one.
    public let stillURL: URL?
    /// The show it's in, as VoiceOver says it.
    public let showName: String?
    /// "S1, E6 · The You You Are".
    public let title: String
    /// Whether it asks whether anyone's still watching before playing it, rather than counting down.
    public private(set) var asksFirst: Bool
    public private(set) var stage: Stage
    /// The whole seconds left before it plays, while it counts down.
    public private(set) var secondsLeft: Int?
    /// The countdown under way, for its bar, which empties as it runs: nil while it doesn't count down.
    public private(set) var run: Run?

    /// A countdown under way, from where its bar starts to empty.
    public struct Run: Hashable, Sendable {
        /// Which run it is: each starts the bar afresh, even at the same place.
        public let number: Int
        /// The share of the whole countdown (`countdown`) left as it starts: 1, or less where it counts
        /// only to the end of the media, so the bar says what the seconds do.
        public let shareLeft: Double
        /// How long it runs, the bar emptying over it.
        public let length: Duration
    }

    @ObservationIgnored private let onCountdownEnd: @MainActor () -> Void
    @ObservationIgnored private var counting: Task<Void, Never>?

    /// - Parameters:
    ///   - images: where its still comes from.
    ///   - asksFirst: whether it asks before playing, rather than counting down.
    ///   - stage: where it starts: shown, or leaving at once for an episode that plays as the credits
    ///     start (Automatic).
    ///   - onCountdownEnd: the countdown has reached zero.
    init(
        episode: MediaItem,
        images: (any MediaImageResolver)?,
        asksFirst: Bool,
        stage: Stage = .shown,
        onCountdownEnd: @escaping @MainActor () -> Void
    ) {
        self.episode = episode
        stillURL = images?.url(for: episode, episode.hasImage(.primary) ? .primary : .thumb, pixelSize: Self.stillPixelSize)
        showName = episode.episode?.seriesName
        title = Self.title(of: episode)
        self.asksFirst = asksFirst
        self.stage = stage
        self.onCountdownEnd = onCountdownEnd
    }

    isolated deinit {
        counting?.cancel()
    }

    /// How long it counts down before the next episode plays, at most, so credits that run to the end
    /// are cut short, as the issue asks. The system's content proposal counts from the end of playback
    /// instead (`automaticAcceptanceInterval`), so its credits play on in the frame.
    public nonisolated static let countdown = Duration.seconds(10)
    /// The size its still is fetched at, in pixels: as it's drawn on a 4K TV, with focus.
    nonisolated static let stillPixelSize = CGSize(width: 700, height: 394)

    /// What it says above the still: "UP NEXT", or "STILL WATCHING?" when it asks first.
    public var heading: String {
        asksFirst ? String(localized: "STILL WATCHING?") : String(localized: "UP NEXT")
    }

    /// The time left before it plays, as the system player shows it: "00:08". Nil while it doesn't count
    /// down.
    public var countdownLabel: String? {
        secondsLeft.map { Duration.seconds($0).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2))) }
    }

    /// What VoiceOver says of it.
    public var accessibilityLabel: String {
        [heading.capitalized, showName, title].compactMap { $0 }.joined(separator: ", ")
    }

    /// Whether its still is blurred, for Spoiler Protection: while it hasn't been watched.
    public func isSpoiler(hidingSpoilers: Bool) -> Bool {
        hidingSpoilers && !episode.userData.isPlayed
    }

    /// It moves on to the next episode.
    func leave() {
        stopCounting()
        stage = .leaving
    }

    /// It stops counting down and asks instead, as when the app goes to the background, where it can't
    /// be watched.
    func askInstead() {
        guard !asksFirst else { return }
        stopCounting()
        asksFirst = true
    }

    /// Counts down from `countdown`, in whole seconds, showing the first at once, unless it asks first.
    /// `whole` is the whole countdown, which its bar is a share of.
    func startCountingDown(from countdown: Duration, outOf whole: Duration = UpNextViewModel.countdown) {
        guard stage == .shown, !asksFirst else { return }
        counting?.cancel()
        let deadline = ContinuousClock.now + countdown
        secondsLeft = Self.wholeSeconds(in: countdown)
        run = Run(number: (run?.number ?? 0) + 1, shareLeft: whole > .zero ? min(1, max(0, countdown / whole)) : 0, length: countdown)
        counting = Task { [weak self] in
            while !Task.isCancelled {
                let left = deadline - .now
                guard left > .zero else { break }
                let whole = Self.wholeSeconds(in: left)
                guard let self else { return }
                if secondsLeft != whole { secondsLeft = whole }
                // Until the count goes down.
                do { try await Task.sleep(for: left - .seconds(whole - 1)) } catch { return }
            }
            guard !Task.isCancelled, let self, stage == .shown else { return }
            secondsLeft = 0
            onCountdownEnd()
        }
    }

    /// The whole seconds `duration` takes, rounded up, so the count reaches zero as it ends.
    private nonisolated static func wholeSeconds(in duration: Duration) -> Int {
        Int((duration / .seconds(1)).rounded(.up))
    }

    func stopCounting() {
        counting?.cancel()
        counting = nil
        if secondsLeft != nil { secondsLeft = nil }
        if run != nil { run = nil }
    }

    /// "S1, E6 · The You You Are", else its name.
    private static func title(of item: MediaItem) -> String {
        let parts = [item.episode?.longLabel, item.name.isEmpty ? nil : item.name].compactMap { $0 }
        return parts.isEmpty ? item.name : parts.joined(separator: " · ")
    }
}
