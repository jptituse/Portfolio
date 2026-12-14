import Foundation
import Observation
import PortfolioSharedUI
import SwiftUI

/// What the player's controls do with touch, the pointer and the keyboard, over the shared
/// `PlayerViewModel`, which the Siri Remote drives on the TV.
///
/// A tap on the picture shows or hides the controls on iPhone and iPad, and a double tap skips back or
/// forward by Settings' amounts on the side it lands, as the system player does; on a Mac, the pointer
/// moving shows them, a click plays or pauses, and a double click toggles the window's full screen, as
/// Mac players do (mine). The controls stay up while the pointer is over them, and while one of their
/// menus is open (`menuOpened(_:)`).
///
/// Dragging along the scrubber picks a spot, the server's picture of it showing over it (the shared
/// scrubbing, which picks a spot only while paused): playing, it pauses as the drag starts and plays from
/// the spot once it ends; paused, playback moves to the spot and stays paused.
///
/// The player's own keys are K to play and pause, J and L to skip, Esc to leave, and on a Mac F and ⌘↩
/// to toggle full screen (`command(for:modifiers:)`). Space, ← and → are the menu bar's Playback
/// commands (`PlaybackCommands`), so each key does one thing wherever it's handled.
@MainActor
@Observable
final class PlayerControlsViewModel {
    let player: PlayerViewModel
    /// Whether a finger or the pointer is dragging the scrubber's spot.
    private(set) var isDragging = false
    /// Whether playback plays on from the spot once the drag ends: it was playing as the drag began.
    @ObservationIgnored private var playsAfterScrubbing = false
    /// Where the pointer was last over the player, to tell a move from SwiftUI saying where it is.
    @ObservationIgnored private var pointerLocation: CGPoint?
    /// When the pointer last showed the controls, so a pointer moving doesn't count down afresh on every
    /// event.
    @ObservationIgnored private var pointerShowedControls: ContinuousClock.Instant?
    /// Whether the pointer is over the controls, which stay up while it is.
    @ObservationIgnored private var isPointerOverControls = false
    /// Whether one of the player's menus is open, which the controls stay up under.
    @ObservationIgnored private var isMenuOpen = false
    /// How loud it played before it was muted, which unmuting goes back to.
    @ObservationIgnored private var volumeBeforeMuting: Double?

    init(player: PlayerViewModel) {
        self.player = player
    }

    // MARK: Taps and the pointer

    /// A tap on the picture, on iPhone and iPad: the controls show, or go if they're up, the info panel
    /// closing first if it's open (mine).
    func toggleControls() {
        guard !isDragging else { return }
        if player.showsInfo {
            player.hideInfo()
        } else if player.showsControls {
            player.hideControls()
        } else {
            player.showControls()
        }
    }

    /// A click on the picture, on a Mac: it plays or pauses, the pointer having shown the controls, or
    /// closes the info panel if it's open (mine).
    func playOrPause() {
        guard !isDragging else { return }
        if player.showsInfo {
            player.hideInfo()
            return
        }
        player.togglePlayPause()
    }

    /// A double tap at `fraction` of the way across the picture, on iPhone and iPad: it skips back on
    /// the leading half and forward on the trailing half.
    func skip(atFraction fraction: Double) {
        guard !isDragging else { return }
        player.skip(fraction < 0.5 ? .back : .forward)
    }

    /// The pointer is over the player at `location`: the controls show once it moves. SwiftUI also says
    /// where it is as what's under it changes, such as the controls fading away under a pointer standing
    /// still, which isn't a move.
    func pointerMoved(to location: CGPoint) {
        defer { pointerLocation = location }
        guard let last = pointerLocation, last != location else { return }
        let now = ContinuousClock.now
        if player.showsControls, let shown = pointerShowedControls, now - shown < Self.pointerRefresh { return }
        pointerShowedControls = now
        player.showControls()
    }

    /// The pointer has left the player.
    func pointerLeft() {
        pointerLocation = nil
    }

    /// The pointer is over the controls, or no longer: they stay up while it is.
    func pointerOverControls(_ isOver: Bool) {
        isPointerOverControls = isOver
        player.holdControls(isPointerOverControls || isMenuOpen)
    }

    /// One of the player's menus has opened, or closed: the controls stay up while it's open (the owner's
    /// ask), as the TV's stay up while focus is on its menus, and count down to hiding again once it has
    /// closed.
    func menuOpened(_ isOpen: Bool) {
        isMenuOpen = isOpen
        player.holdControls(isPointerOverControls || isMenuOpen)
    }

    /// Whether the pointer hides, on a Mac: with the controls, while nothing's dragged.
    var hidesPointer: Bool {
        !player.showsControls && !isDragging
    }

    /// How often a pointer moving counts down to hiding the controls afresh.
    static let pointerRefresh = Duration.milliseconds(500)

    // MARK: Volume

    /// The speaker beside a Mac's volume slider: it mutes, and unmutes to how loud it played before, or
    /// to full where it was muted by the slider (mine).
    func toggleMute() {
        if player.volume > 0 {
            volumeBeforeMuting = player.volume
            player.volume = 0
        } else {
            player.volume = volumeBeforeMuting ?? 1
            volumeBeforeMuting = nil
        }
    }

    /// The speaker's symbol for how loud it plays, with as many waves as the system's volume shows.
    var volumeSymbol: String {
        switch player.volume {
        case ...0: "speaker.slash.fill"
        case ..<(1.0 / 3): "speaker.wave.1.fill"
        case ..<(2.0 / 3): "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    // MARK: Scrubbing

    /// A drag along the scrubber began, at `fraction` of the way along it: playback pauses if it plays,
    /// and the spot goes there.
    func beginScrubbing(at fraction: Double) {
        guard !isDragging else {
            scrub(to: fraction)
            return
        }
        guard player.duration > .zero else { return }
        let wasPlaying = !player.isPaused
        if wasPlaying { player.togglePlayPause() }
        player.beginScrubbing()
        guard player.isScrubbing else {
            // It couldn't pick a spot after all: playback goes on as it was.
            if wasPlaying { player.resume() }
            return
        }
        playsAfterScrubbing = wasPlaying
        isDragging = true
        player.scrub(to: fraction)
    }

    /// The drag moved the spot to `fraction` of the way along the scrubber.
    func scrub(to fraction: Double) {
        guard isDragging else { return }
        player.scrub(to: fraction)
    }

    /// The drag ended: playback plays from the spot if it was playing, else goes there and stays paused.
    func endScrubbing() {
        guard isDragging else { return }
        isDragging = false
        if playsAfterScrubbing {
            player.togglePlayPause()
        } else {
            player.seek(toPosition: player.position)
        }
        playsAfterScrubbing = false
        // Anything the player wouldn't take, it isn't left picking.
        if player.isScrubbing { player.cancelScrubbing() }
    }

    /// The drag was cancelled, or Esc pressed during it: the spot goes back where playback is, which
    /// plays on if it was playing.
    func cancelScrubbing() {
        guard isDragging else { return }
        isDragging = false
        player.cancelScrubbing()
        if playsAfterScrubbing { player.resume() }
        playsAfterScrubbing = false
    }

    // MARK: The corner

    /// What shows at the bottom trailing corner, if anything: the next episode's thumbnail while the
    /// controls are hidden (`PlayerViewModel.showsUpNext`), else the skip button, on its own while they're
    /// hidden or with them for the whole segment.
    var corner: Corner? {
        if let upNext = player.upNext, player.showsUpNext { return .upNext(upNext) }
        if let title = player.skipTitle, player.showsSkipButton || player.showsSkipInControls { return .skip(title) }
        return nil
    }

    enum Corner: Equatable {
        case upNext(UpNextViewModel)
        /// The skip button, saying what it skips: "Skip Intro".
        case skip(String)

        static func == (lhs: Corner, rhs: Corner) -> Bool {
            switch (lhs, rhs) {
            case (.upNext(let left), .upNext(let right)): left === right
            case (.skip(let left), .skip(let right)): left == right
            default: false
            }
        }
    }

    // MARK: The info panel

    /// Whether the info panel is open.
    var showsInfo: Bool {
        player.showsInfo
    }

    /// Opens the info panel, or closes it: open, it stays until it's closed, rather than closing by
    /// itself as the TV's does, since reading it on a phone or a Mac takes longer than a glance. The
    /// controls stay up while it's open.
    func setShowsInfo(_ shows: Bool) {
        if shows {
            player.showInfo()
            player.holdInfo(true)
        } else {
            player.hideInfo()
        }
    }

    // MARK: Keys

    /// What a key asks of the player.
    enum Command: Hashable {
        case playPause
        case skip(PlayerViewModel.Direction)
        case toggleFullScreen
        /// Esc: whatever's picked or open goes, then full screen, then the player.
        case exit
    }

    /// What only the player's view can do, asked of it by a command: its window's full screen, or
    /// closing the player.
    enum WindowRequest: Hashable {
        case toggleFullScreen
        case leaveFullScreen
        case close
    }

    /// The command for `key` pressed with `modifiers`, among the player's own keys, or nil for any
    /// other: K, J and L as video players have them, Esc, and on a Mac F and ⌘↩. Space, ← and → are the
    /// menu bar's (`PlaybackCommands`).
    static func command(for key: KeyEquivalent, modifiers: EventModifiers) -> Command? {
        let held = modifiers.subtracting([.capsLock, .numericPad])
        if key == .escape, held.isEmpty { return .exit }
        #if os(macOS)
        if key == .return, held == .command { return .toggleFullScreen }
        #endif
        guard held.subtracting(.shift).isEmpty else { return nil }
        switch key.character.lowercased() {
        case "k": return .playPause
        case "j": return .skip(.back)
        case "l": return .skip(.forward)
        #if os(macOS)
        case "f": return .toggleFullScreen
        #endif
        default: return nil
        }
    }

    /// Does `command`, the window's full screen standing as `isFullScreen`. Gives what's left for the
    /// view to do, if anything.
    func perform(_ command: Command, isFullScreen: Bool) -> WindowRequest? {
        switch command {
        case .playPause:
            if !isDragging { player.togglePlayPause() }
            return nil
        case .skip(let direction):
            if !isDragging { player.skip(direction) }
            return nil
        case .toggleFullScreen:
            return .toggleFullScreen
        case .exit:
            return exit(isFullScreen: isFullScreen)
        }
    }

    /// Esc: a spot being picked goes back where playback is, the info panel closes, then full screen
    /// ends, then the player closes. Moving on to the next episode, it waits, as Menu does on the TV.
    func exit(isFullScreen: Bool) -> WindowRequest? {
        if player.upNext?.stage == .leaving { return nil }
        if isDragging {
            cancelScrubbing()
            return nil
        }
        if player.isScrubbing {
            player.cancelScrubbing()
            return nil
        }
        if player.showsInfo {
            player.hideInfo()
            return nil
        }
        return isFullScreen ? .leaveFullScreen : .close
    }
}
