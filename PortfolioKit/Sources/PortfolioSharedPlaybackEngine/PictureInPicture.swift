import AVKit
import Observation

/// Picture in Picture for an engine's picture, on iPhone, iPad and Mac: the system's window playing it
/// over other apps and the rest of the app, with its own buttons to play, pause and skip, to close it,
/// and to ask for the player back. The engine hands it the system's controller for what it plays
/// (`use(_:)`), afresh whenever the layer the picture is on changes, and says what the window being open
/// means to it (`activeChanged`); the host shows a button while the window can open, and lets the
/// player's own view go while it's open (`onStart`, `onRestore`, `onStop`).
///
/// The window's buttons play, pause and skip the engine itself, not through the player.
@MainActor
@Observable
public final class PictureInPicture {
    /// Whether the window can open now: something with a picture is open, on a layer that's showing.
    public private(set) var isPossible = false
    /// Whether the window is open, from the moment it starts opening until it has closed.
    public private(set) var isActive = false
    /// Runs once the window has opened.
    @ObservationIgnored public var onStart: (() -> Void)?
    /// Runs as the window asks for the player back, just before it closes: the host shows the player
    /// again, then says it shows (`playerRestored()`), and the window closes into it.
    @ObservationIgnored public var onRestore: (() -> Void)?
    /// Runs once the window has closed, saying whether it asked for the player back: closed otherwise,
    /// playback is over.
    @ObservationIgnored public var onStop: ((_ restored: Bool) -> Void)?

    private let activeChanged: (Bool) -> Void
    private let delegate = Delegate()
    @ObservationIgnored private var controller: AVPictureInPictureController?
    /// A controller given up while its window was open, kept until the window has closed, so the
    /// window still says it has.
    @ObservationIgnored private var closing: AVPictureInPictureController?
    @ObservationIgnored private var possibility: NSKeyValueObservation?
    /// Which controller `possibility` is about, so what an earlier one says is let go of.
    @ObservationIgnored private var generation = 0
    /// Whether the window asked for the player back before it closed.
    @ObservationIgnored private var askedForPlayer = false
    /// What the system waits on to close the window into the player, until the player shows.
    @ObservationIgnored private var restoring: ((Bool) -> Void)?
    @ObservationIgnored private var restoreTimeout: Task<Void, Never>?

    /// - Parameter activeChanged: what the window opening and closing means to the engine, such as
    ///   keeping its picture going in the background.
    package init(activeChanged: @escaping (Bool) -> Void) {
        self.activeChanged = activeChanged
        delegate.owner = self
    }

    /// Opens the window, if it can open.
    public func start() {
        guard let controller, controller.isPictureInPicturePossible, !isActive else { return }
        controller.startPictureInPicture()
    }

    /// Closes the window, if it's open.
    public func stop() {
        controller?.stopPictureInPicture()
    }

    /// The player shows again, as the window asked: the window closes into it.
    public func playerRestored() {
        finishRestoring(true)
    }

    /// Uses `controller` for the window from now on, the system's for the layer the picture is on now,
    /// or none while there's no picture.
    package func use(_ controller: AVPictureInPictureController?) {
        guard controller !== self.controller else { return }
        if let previous = self.controller, isActive {
            closing = previous
            previous.stopPictureInPicture()
        }
        self.controller = controller
        generation += 1
        possibility = nil
        guard let controller else {
            isPossible = false
            return
        }
        controller.delegate = delegate
        let generation = generation
        possibility = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, change in
            let possible = change.newValue ?? false
            Task { @MainActor [weak self] in self?.possibilityChanged(possible, generation: generation) }
        }
    }

    private func possibilityChanged(_ possible: Bool, generation: Int) {
        guard generation == self.generation, possible != isPossible else { return }
        isPossible = possible
    }

    // MARK: The window

    fileprivate func willStart() {
        askedForPlayer = false
        isActive = true
        activeChanged(true)
    }

    fileprivate func didStart() {
        onStart?()
    }

    fileprivate func failedToStart() {
        isActive = false
        activeChanged(false)
    }

    fileprivate func restore(completing completion: @escaping (Bool) -> Void) {
        finishRestoring(false)
        askedForPlayer = true
        guard let onRestore else {
            completion(false)
            return
        }
        restoring = completion
        onRestore()
        // The player not showing by then, the window closes without it.
        restoreTimeout = Task { [weak self] in
            try? await Task.sleep(for: Metrics.restoreTimeout)
            guard !Task.isCancelled else { return }
            self?.finishRestoring(false)
        }
    }

    fileprivate func didStop() {
        finishRestoring(false)
        closing = nil
        isActive = false
        activeChanged(false)
        onStop?(askedForPlayer)
        askedForPlayer = false
    }

    private func finishRestoring(_ restored: Bool) {
        restoreTimeout?.cancel()
        restoreTimeout = nil
        let completion = restoring
        restoring = nil
        completion?(restored)
    }
}

extension PictureInPicture {
    struct Metrics {
        /// How long the window waits for the player to show again once it has asked for it (mine).
        static let restoreTimeout = Duration.seconds(2)
    }

    /// Hears the system's controller, which calls it on the main thread and holds it weakly.
    private final class Delegate: NSObject, AVPictureInPictureControllerDelegate {
        weak var owner: PictureInPicture?

        func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
            MainActor.assumeIsolated { [owner] in owner?.willStart() }
        }

        func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
            MainActor.assumeIsolated { [owner] in owner?.didStart() }
        }

        func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) {
            MainActor.assumeIsolated { [owner] in owner?.failedToStart() }
        }

        func pictureInPictureController(
            _ controller: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            nonisolated(unsafe) let completion = completionHandler
            MainActor.assumeIsolated { [owner] in
                guard let owner else { return completion(false) }
                owner.restore(completing: completion)
            }
        }

        func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
            MainActor.assumeIsolated { [owner] in owner?.didStop() }
        }
    }
}
