import PortfolioShared
import PortfolioSharedUI
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Home's banner: its items featured at its top in turn (`HomeFeatureView`, `HomeFeatureViewModel`), side
/// by side a page apart, as a paging scroll view's pages, with the page indicator at its bottom
/// (`HomePageIndicator`), which moves it to the item chosen. It follows a drag across it and pages (the
/// owner's asks: "you should be able to swipe on the home hero banner to go between movies", then "we
/// should scroll together with the swipe and paginate"): on a touch screen a drag more across than up or
/// down (`HorizontalDrag`), and on a Mac a scroll across it with two fingers (`HorizontalScroll`), where a
/// mouse's wheel scrolling sideways moves it a page a notch. It has no chevrons at its sides (the owner's
/// ask: "can we also remove the arrow buttons … for the home hero banner").
///
/// It isn't a paging scroll view: each item's art reaches under the safe areas at its sides and stays in
/// place as Home scrolls up and down, which a scroll view across it would have taken for its own scroll,
/// and Home tells whether its item is on screen by Home's scroll view (`onScrollVisibilityChange`).
struct HomeBannerView: View {
    let feature: HomeFeatureViewModel
    /// What its items are, such as "Recently Added", which the page indicator reads out.
    let title: String
    let viewSize: CGSize
    /// How far the safe area reaches in from the window's leading edge at rest, which each item's art
    /// starts that far before.
    let leadingInset: CGFloat
    let height: CGFloat
    let topInset: CGFloat
    /// Whether the item showing's trailer may play.
    let playsTrailer: Bool
    /// Hears whether it's on screen, half of it at the least.
    let onScreenChange: (Bool) -> Void

    #if os(macOS)
    @State private var isPointerOver = false
    #endif
    @State private var isOnScreen = false

    var body: some View {
        let isMoving = feature.isMoving
        ZStack(alignment: .top) {
            ForEach(feature.layers) { layer in
                let card = layer.card
                let isCurrent = layer.page == 0
                HomeFeatureView(
                    card: card,
                    viewSize: viewSize,
                    leadingInset: leadingInset,
                    height: height,
                    topInset: topInset,
                    playsTrailer: isCurrent && playsTrailer && !isMoving,
                    leavesRoomForPages: hasPages,
                    isOnScreen: isOnScreen,
                    growsWhenPulledDown: isCurrent
                )
                .modifier(Paging(feature: feature, page: layer.page))
                // The items waiting either side show only while it moves, a drag's first move included.
                // At rest they wait just past the window's edges, where the system's zoom brought them
                // into view as it shrank Home under a page growing out of a poster (the owner saw them
                // peek in at the edges). Never animated: a move starts in the same update as the page turn's
                // animation, which would have faded the item coming in as it slid.
                .animation(nil) { $0.opacity(isCurrent || isMoving ? 1 : 0) }
                .allowsHitTesting(isCurrent)
                .accessibilityHidden(!isCurrent)
            }
        }
        // A page is as wide as the art, which reaches under the safe areas at its sides: the window's
        // width. Measured from a view of its own reaching under them, it came out without them on an
        // iPhone Duo on its side, where the status bar is a safe area at the trailing side, and on an
        // iPhone on its side, so the next item peeked in there (the owner's recording).
        .onChange(of: viewSize.width, initial: true) { _, width in feature.pageWidth = width }
        // Whether Home's top is on screen, from the banner, which paging doesn't move.
        .onScrollVisibilityChange(threshold: HomeFeatureView.Metrics.visibleShare) { isOnScreen = $0 }
        .onChange(of: isOnScreen, initial: true) { _, isOnScreen in onScreenChange(isOnScreen) }
        .overlay(alignment: .bottom) {
            if hasPages {
                let lift = max(pagesBand / 2, Metrics.leastPagesLift)
                HomePageIndicator(
                    count: feature.cards.count,
                    current: feature.shownIndex,
                    isCountingDown: feature.isCountingDown,
                    countdown: feature.countdown,
                    title: title
                ) { feature.show(at: $0) }
                .fixedSize()
                // Centered in a band twice as tall as it's lifted: an alignment guide lifting it was
                // ignored, and it sat on the banner's bottom edge.
                .frame(height: 2 * lift)
                .environment(\.colorScheme, .dark)
            }
        }
        #if os(iOS)
        .gesture(HorizontalDrag(onChange: { feature.dragged(to: $0) }, onEnd: { feature.dragEnded(velocity: $0) }))
        #else
        .background(HorizontalScroll(
            isPointerOver: isPointerOver,
            onChange: { feature.dragged(to: $0) },
            onEnd: { feature.dragEnded(velocity: $0) },
            onStep: { forward in move(forward: forward) }
        ))
        .onHover { isPointerOver = $0 }
        #endif
        // Its item's page asks to come in over it with the very art it shows (`MainNavigationViewModel.crossFades(_:)`).
        .transformEnvironment(\.openPage) { $0.crossFades = true }
    }

    #if os(macOS)
    /// Moves to the next item, or the one before, as a mouse's wheel scrolling sideways asks: toward the
    /// leading side brings in the next, as a page turns, mirrored right to left.
    private func move(forward: Bool) {
        guard hasPages else { return }
        if forward { feature.showNext() } else { feature.showPrevious() }
    }
    #endif

    private var hasPages: Bool {
        feature.cards.count > 1
    }

    /// The band under the details its page indicator is centered in.
    private var pagesBand: CGFloat {
        viewSize.width >= PageSpace.Backdrop.compactWidth
            ? HomeFeatureView.Metrics.widePagesBand
            : HomeFeatureView.Metrics.compactPagesBand
    }

}

extension HomeBannerView {
    /// Where an item is: `page` pages toward the trailing side, less as far as the banner has moved
    /// toward the leading side. Only this reads how far, so following a drag moves the items without
    /// drawing them again. It moves what's drawn, not the item's layout (`visualEffect`): moved by
    /// `offset`, an item laid out again partway lost the art under the safe area at its trailing side,
    /// leaving a black gap between it and the next as it moved, and it stayed narrow once back at rest
    /// until something laid it out again (the owner's recording, an iPhone Duo on its side).
    private struct Paging: ViewModifier {
        let feature: HomeFeatureViewModel
        let page: Int

        func body(content: Content) -> some View {
            let x = CGFloat(page) * feature.pageWidth - feature.travel
            content.visualEffect { content, _ in content.offset(x: x) }
        }
    }

    /// Mine.
    struct Metrics {
        /// How far up from its bottom edge the page indicator's middle is at the least, under the details
        /// of a wide window too, whose padding left its dots about 12 points from the edge (the owner's
        /// ask: "the page indicators … need to be a distance away from the bottom's edge"; the amount
        /// mine), clear of the actions above it.
        static let leastPagesLift: CGFloat = 24
        /// How long after a mouse's wheel moves the banner on another notch moves it again.
        static let wheelPause = Duration.milliseconds(400)
        /// How far back a Mac's scroll's speed is measured as it ends.
        static let speedWindow = Duration.milliseconds(100)
    }
}

#if os(iOS)
extension HomeBannerView {
    /// A drag across the banner, which it follows (`onChange`, how far toward the leading side), then
    /// settles as it ends (`onEnd`, how fast toward the leading side, in points a second). It begins only
    /// on a drag more across than up or down, and Home's scrolling waits for it to fail, so a drag up or
    /// down scrolls Home as ever, and one across moves the banner without scrolling Home. Two fingers across
    /// an iPad's trackpad move it too. A swipe recognizer in its place, alongside Home's scrolling, never
    /// moved it on an iPhone (the owner saw it).
    private struct HorizontalDrag: UIGestureRecognizerRepresentable {
        let onChange: (CGFloat) -> Void
        let onEnd: (CGFloat) -> Void

        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let recognizer = UIPanGestureRecognizer()
            recognizer.allowedScrollTypesMask = .continuous
            recognizer.delegate = context.coordinator
            return recognizer
        }

        func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
            guard let view = recognizer.view else { return }
            // Toward the leading side: left, or right to left, right.
            let leading: CGFloat = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1
            switch recognizer.state {
            case .began, .changed:
                onChange(recognizer.translation(in: view).x * leading)
            case .ended:
                onEnd(recognizer.velocity(in: view).x * leading)
            case .cancelled, .failed:
                onEnd(0)
            default:
                break
            }
        }

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
            Coordinator()
        }

        final class Coordinator: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
                guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
                let velocity = pan.velocity(in: pan.view)
                return abs(velocity.x) > abs(velocity.y)
            }

            func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
                !Self.isScrolling(other)
            }

            func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
                Self.isScrolling(other)
            }

            /// Whether `recognizer` scrolls a scroll view, as Home's.
            private static func isScrolling(_ recognizer: UIGestureRecognizer) -> Bool {
                guard let scrollView = recognizer.view as? UIScrollView else { return false }
                return recognizer === scrollView.panGestureRecognizer
            }
        }
    }
}
#else
extension HomeBannerView {
    /// A scroll across the banner while the pointer is over it, more across than up or down: fingers on a
    /// trackpad drag it as a scroll view's content follows them (`onChange`, how far toward the leading
    /// side), settling as they lift (`onEnd`, how fast, from the last `Metrics.speedWindow` of it), its
    /// momentum left out; a mouse's wheel scrolling sideways, as Shift and the wheel do, moves it a page a
    /// notch (`onStep`). Scrolling up or down still scrolls Home. SwiftUI hears no scrolling on a Mac but a
    /// scroll view's, so it watches the window's scroll events while the pointer is over it, and ends a
    /// drag the pointer leaves partway.
    private struct HorizontalScroll: NSViewRepresentable {
        let isPointerOver: Bool
        let onChange: (CGFloat) -> Void
        let onEnd: (CGFloat) -> Void
        /// Told `true` to move to the next item, `false` to the one before.
        let onStep: (Bool) -> Void

        func makeNSView(context: Context) -> Watcher { Watcher() }

        func updateNSView(_ watcher: Watcher, context: Context) {
            watcher.onChange = onChange
            watcher.onEnd = onEnd
            watcher.onStep = onStep
            watcher.isWatching = isPointerOver
        }

        static func dismantleNSView(_ watcher: Watcher, coordinator: ()) {
            watcher.isWatching = false
        }

        final class Watcher: NSView {
            var onChange: (CGFloat) -> Void = { _ in }
            var onEnd: (CGFloat) -> Void = { _ in }
            var onStep: (Bool) -> Void = { _ in }
            var isWatching = false {
                didSet {
                    guard isWatching != oldValue else { return }
                    if isWatching {
                        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                            self?.handle(event) ?? event
                        }
                    } else {
                        if let monitor {
                            NSEvent.removeMonitor(monitor)
                            self.monitor = nil
                        }
                        endDrag()
                    }
                }
            }
            private var monitor: Any?
            /// Which way the scroll under way goes, from its first movement, and how far it has moved
            /// the banner toward the leading side.
            private var axis: Axis?
            private var travel: CGFloat = 0
            private var isDragging = false
            /// Its last moves, for its speed as it ends.
            private var moves: [(time: ContinuousClock.Instant, travel: CGFloat)] = []
            private var lastWheelMove: ContinuousClock.Instant?

            override func hitTest(_ point: NSPoint) -> NSView? { nil }

            /// Takes a scroll across for itself, and passes every other on: whichever way a trackpad's
            /// scroll first moves, more across than up or down, it keeps to.
            private func handle(_ event: NSEvent) -> NSEvent? {
                guard event.window === window else { return event }
                let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
                if event.phase.isEmpty && event.momentumPhase.isEmpty {
                    // A mouse's wheel, a notch at a time.
                    guard abs(dx) > abs(dy) else { return event }
                    if let lastWheelMove, .now - lastWheelMove < Metrics.wheelPause { return nil }
                    lastWheelMove = .now
                    onStep((dx > 0) == isRightToLeft)
                    return nil
                }
                if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                    endDrag()
                    axis = nil
                }
                if !event.momentumPhase.isEmpty { return axis == .horizontal ? nil : event }
                if axis == nil, dx != 0 || dy != 0 { axis = abs(dx) > abs(dy) ? .horizontal : .vertical }
                guard axis == .horizontal else { return event }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    endDrag()
                    return nil
                }
                // The content follows the scroll, as a scroll view's does: a positive delta moves it right.
                travel += isRightToLeft ? dx : -dx
                isDragging = true
                moves.append((.now, travel))
                moves.removeAll { .now - $0.time > Metrics.speedWindow }
                onChange(travel)
                return nil
            }

            /// The scroll under way has ended, or the pointer has left partway: the banner settles at the
            /// speed of its last moves.
            private func endDrag() {
                guard isDragging else { return }
                isDragging = false
                var speed: CGFloat = 0
                if let first = moves.first, let last = moves.last, last.time > first.time {
                    let seconds = CGFloat((last.time - first.time) / .seconds(1))
                    speed = (last.travel - first.travel) / seconds
                }
                travel = 0
                moves = []
                onEnd(speed)
            }

            private var isRightToLeft: Bool {
                userInterfaceLayoutDirection == .rightToLeft
            }
        }
    }
}
#endif
