#if os(tvOS)
import AVKit
import Observation
import QuartzCore
import UIKit

/// The TV's display mode as it changes, for the player's Stats, read only while something observes it
/// (`observe()`, from the task of the view showing it): at once, then again as the TV starts and ends
/// switching modes or Match Content changes. Its refresh rate comes from one display-link frame's length
/// each time, as AetherEngine measures it: `UIScreen.maximumFramesPerSecond` is what the screen can do,
/// not the mode it's in. The display link runs for that one frame only, never all the time.
///
/// What it reads is the Apple TV's own: the simulator's screen is no TV, and has no modes to switch.
@MainActor
@Observable
public final class DisplayModeObserver {
    /// The mode last read, or nil before any has been.
    public private(set) var mode: DisplayMode?
    /// Whether anything observes it, so it reads the mode.
    public private(set) var isObserving = false

    @ObservationIgnored private let window: @MainActor () -> UIWindow?
    @ObservationIgnored private var observers = 0
    @ObservationIgnored private var notifications: [any NSObjectProtocol] = []
    @ObservationIgnored private var frameTimer: FrameTimer?

    /// - Parameter window: the window whose screen and display manager it reads: the app's key window,
    ///   unless given.
    public init(window: @escaping @MainActor () -> UIWindow? = DisplayModeObserver.keyWindow) {
        self.window = window
    }

    /// Keeps `mode` current until the task it runs in is cancelled. Several can observe at once; it stops
    /// reading once the last has stopped.
    public func observe() async {
        observers += 1
        if observers == 1 { start() }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3_600))
        }
        observers -= 1
        if observers == 0 { finish() }
    }

    /// The app's key window.
    public static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    private func start() {
        isObserving = true
        let changes: [Notification.Name] = [
            .AVDisplayManagerModeSwitchStart,
            .AVDisplayManagerModeSwitchEnd,
            .AVDisplayManagerModeSwitchSettingsChanged,
        ]
        notifications = changes.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
        }
        read()
    }

    private func finish() {
        isObserving = false
        notifications.forEach(NotificationCenter.default.removeObserver)
        notifications = []
        frameTimer?.stop()
        frameTimer = nil
    }

    /// Reads the mode again, then times the next frame for its refresh rate, unless the TV is switching:
    /// its frames then are neither mode's, and switching's end reads it again.
    private func read() {
        guard isObserving, let window = window() else { return }
        let manager = window.avDisplayManager
        let next = DisplayMode(
            refreshRate: mode?.refreshRate,
            headroom: window.screen.currentEDRHeadroom,
            matchesContent: manager.isDisplayCriteriaMatchingEnabled,
            isSwitching: manager.isDisplayModeSwitchInProgress
        )
        mode = next
        frameTimer?.stop()
        frameTimer = nil
        guard !next.isSwitching else { return }
        frameTimer = FrameTimer(screen: window.screen) { [weak self] seconds in
            guard let self, isObserving else { return }
            frameTimer = nil
            mode?.refreshRate = DisplayMode.refreshRate(forFramesLasting: seconds)
        }
    }
}

extension DisplayModeObserver {
    /// One display-link frame, timed: its `targetTimestamp - timestamp` is the length of the mode's
    /// frames, taken from one frame, since frames spanning a switch are neither mode's.
    @MainActor
    final class FrameTimer: NSObject {
        private var link: CADisplayLink?
        private let timed: @MainActor (Double) -> Void

        init(screen: UIScreen, timed: @escaping @MainActor (Double) -> Void) {
            self.timed = timed
            super.init()
            link = screen.displayLink(withTarget: self, selector: #selector(tick(_:)))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func tick(_ link: CADisplayLink) {
            let seconds = link.targetTimestamp - link.timestamp
            stop()
            timed(seconds)
        }

        /// Lets go of the display link, which holds it until then.
        func stop() {
            link?.invalidate()
            link = nil
        }
    }
}
#endif
