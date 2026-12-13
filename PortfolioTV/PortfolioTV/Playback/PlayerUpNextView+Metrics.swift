import SwiftUI

extension PlayerUpNextView {
    /// The thumbnail's size and look, at 1080p points. It sits where the skip button does
    /// (`PlayerSkipButtonView.Metrics`), and comes and goes on its fade. Its heading is AVKit's own
    /// card's (`AVStandardContentProposalViewController`, measured from tvOS 27.2's AVKit in the
    /// simulator); the rest is the app's to choose.
    struct Metrics {
        /// The still, 320 by 180: the owner asked for it no larger than the scrubbing preview, 400 points
        /// wide. Its corners are the preview's.
        static let stillSize = CGSize(width: 320, height: 180)
        static let cornerRadius: CGFloat = 15

        /// "UP NEXT" and the countdown, as AVKit's card: bold `caption2`, white at 70% and 90% under 60%
        /// opacity, 10 points apart, here over a soft shadow, as it sits over the picture rather than
        /// beside it. It sits clear of the still as the system's highlight lifts it.
        static var headingFont: Font { .caption2.bold() }
        static let headingColor = Color(white: 0.7).opacity(0.6)
        static let countdownColor = Color(white: 0.9).opacity(0.6)
        static let headingGap: CGFloat = 10
        static let headingSpacing: CGFloat = 20
        static let textShadowOpacity = 0.5
        static let textShadowRadius: CGFloat = 6

        /// The episode's number and name over the still's bottom, on a gradient darkening it.
        static var titleFont: Font { .caption2.bold() }
        static let titleInset: CGFloat = 14
        static let scrimHeight: CGFloat = 40
        static let scrimOpacity = 0.7

        /// The countdown's bar under the name, across the still within its insets: Continue Watching's
        /// (`MediaProgressIndicatorView`), 6 points tall, white over white at 35%.
        static let barSpacing: CGFloat = 10
        static let barHeight: CGFloat = 6
        static let barTrackOpacity = 0.35

        /// The picture fading away as the next episode is chosen.
        static var pictureLeaves: Animation { .timingCurve(0.42, 0, 0.58, 1, duration: 0.5) }
        /// How long after it starts fading the next episode's player takes over: once it has gone.
        static let pictureGone = Duration.milliseconds(500)
        /// The next episode's picture fading in: AVKit's, as its proposal's next item arrives, 0.5 s after
        /// a quarter second.
        static var pictureArrives: Animation { .timingCurve(0.42, 0, 0.58, 1, duration: 0.5).delay(0.25) }
    }
}
