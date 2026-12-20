import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The page indicator at the bottom of Home's banner: a dot for each item, choosing one moves the banner
/// to it. On iOS it's the system's (`UIPageControl`), as the TV's is, which also takes a swipe along it
/// and, while the banner counts down to moving on, draws the current dot as a dash filling over the
/// item's time, its trailer's included (`HomeFeatureViewModel.Countdown`); it only shows the countdown,
/// the banner moving on by itself. A Mac has no page indicator
/// of its own, so there it's drawn as the system's dots look (mine).
#if os(iOS)
struct HomePageIndicator: UIViewRepresentable {
    let count: Int
    let current: Int
    let isCountingDown: Bool
    /// How far through its time the item is, which the dash goes on from each time it changes.
    let countdown: HomeFeatureViewModel.Countdown
    /// What the pages are, read out with the page.
    let title: String
    let onSelect: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.backgroundStyle = .minimal
        control.hidesForSinglePage = true
        control.addTarget(context.coordinator, action: #selector(Coordinator.pageChanged(_:)), for: .valueChanged)
        let progress = UIPageControlTimerProgress(preferredDuration: HomeFeatureViewModel.Metrics.interval / .seconds(1))
        progress.resetsToInitialPageAfterEnd = false
        progress.delegate = context.coordinator
        control.progress = progress
        return control
    }

    func updateUIView(_ control: UIPageControl, context: Context) {
        context.coordinator.onSelect = onSelect
        control.numberOfPages = count
        control.accessibilityLabel = title
        guard let progress = control.progress as? UIPageControlTimerProgress else { return }
        let coordinator = context.coordinator
        if control.currentPage != current || coordinator.countdown != countdown.id {
            control.currentPage = current
            coordinator.countdown = countdown.id
            guard isCountingDown else {
                progress.currentProgress = 0
                progress.pauseTimer()
                coordinator.isCounting = false
                return
            }
            // From where it is, at the pace that fills the rest over the time left: a dash filling over
            // its whole time from empty as an item shows, then slower once its trailer adds its time. Its
            // timer reads its pace only as it starts, and where the dash is, set while it's paused, is
            // let go of as it starts, so it's paused, given the pace, started, and only then put where it
            // was (seen in the simulator: set while it ran, the pace was ignored).
            let share = min(max(countdown.progress, 0), Metrics.fullest)
            progress.pauseTimer()
            progress.preferredDuration = max(countdown.left / .seconds(1) / (1 - share), Metrics.shortestFill)
            progress.resumeTimer()
            progress.currentProgress = Float(share)
            coordinator.isCounting = true
            return
        }
        if isCountingDown != coordinator.isCounting {
            coordinator.isCounting = isCountingDown
            if isCountingDown {
                progress.resumeTimer()
            } else {
                progress.pauseTimer()
            }
        }
    }

    final class Coordinator: NSObject, UIPageControlTimerProgressDelegate {
        var countdown = 0
        /// Whether its timer runs.
        var isCounting = false
        var onSelect: (Int) -> Void = { _ in }

        @objc func pageChanged(_ control: UIPageControl) {
            onSelect(control.currentPage)
        }

        /// The banner moves on by itself, in step with this; the indicator only shows it.
        func pageControlTimerProgress(_ progress: UIPageControlTimerProgress, shouldAdvanceToPage page: Int) -> Bool {
            false
        }
    }

    /// Mine.
    struct Metrics {
        /// The most the dash is filled as it goes on, so the pace that fills the rest is never infinite.
        static let fullest = 0.999
        /// The least the timer's whole duration is, in seconds: it fills in no time at all otherwise.
        static let shortestFill = 0.05
    }
}
#else
struct HomePageIndicator: View {
    let count: Int
    let current: Int
    let isCountingDown: Bool
    let countdown: HomeFeatureViewModel.Countdown
    let title: String
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            ForEach(0..<count, id: \.self) { page in
                Button {
                    onSelect(page)
                } label: {
                    Circle()
                        .fill(.white.opacity(page == current ? 1 : Metrics.otherOpacity))
                        .frame(width: Metrics.dotSize, height: Metrics.dotSize)
                        .padding(Metrics.hitPadding)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(title), \(page + 1) of \(count)"))
                .accessibilityAddTraits(page == current ? .isSelected : [])
            }
        }
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
        .animation(.easeInOut(duration: Metrics.change), value: current)
    }

    /// As the system's dots on iOS, measured by eye (mine).
    struct Metrics {
        static let dotSize: CGFloat = 7
        static let spacing: CGFloat = 2
        static let hitPadding: CGFloat = 4
        static let otherOpacity = 0.4
        static let shadowOpacity = 0.3
        static let shadowRadius: CGFloat = 3
        static let change = 0.2
    }
}
#endif
