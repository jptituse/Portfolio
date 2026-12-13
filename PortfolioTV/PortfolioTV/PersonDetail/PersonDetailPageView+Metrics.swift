import SwiftUI

extension PersonDetailPageView {
    /// In the item page's language (`MediaDetailPageView.Metrics`), at 1080p: the TV app's person page
    /// can't be measured, since the simulator has no TV app.
    struct Metrics {
        /// Where everything starts from the screen's edges, as an item page's sections.
        static let margin = MediaDetailPageView.Metrics.margin
        static let top: CGFloat = 96
        static let bottom: CGFloat = 96
        static let sectionSpacing = MediaDetailPageView.Metrics.sectionSpacing
        static let titleSpacing = MediaDetailPageView.Metrics.titleSpacing
        static let itemSpacing = MediaDetailPageView.Metrics.itemSpacing
        static var rowTitleFont: Font { MediaDetailPageView.Metrics.sectionTitleFont }
        /// As an item page's Related row's posters, and as much room for one to lift clear of its title.
        static let posterSize = MediaDetailPageView.Metrics.posterSize
        static let posterLiftRoom = MediaDetailPageView.Metrics.posterLiftRoom

        /// The picture behind the page, blurred under the material, so it's soft while the page fades in
        /// and out and the material can't blur it.
        static let backdropBlur = MediaDetailPageView.Metrics.fadingBlur
        /// Their picture, a circle as in Cast & Crew, larger.
        static let pictureSize: CGFloat = 320
        static let pictureSpacing: CGFloat = 64
        static let placeholderOpacity = 0.1
        /// Their biography, beside their picture, out to the screen's margin.
        static let aboutWidth: CGFloat = 1920 - 2 * margin - pictureSize - pictureSpacing
        /// As tall as who they are can be, with all four lines of biography, so nothing below moves as it
        /// comes.
        static let headerHeight: CGFloat = 400
        static let aboutLineSpacing: CGFloat = 8
        static let biographySpacing: CGFloat = 16
        static var nameFont: Font { .title2.bold() }
        static var factFont: Font { .callout }
        /// As a full-screen card's Starring and Director: labels dimmest.
        static let factLabelOpacity = 0.5
        static let factValueOpacity = 0.75
        static var biographyFont: Font { .callout }
        static let biographyLines = 4
        /// The last line's fade before MORE, and the room MORE takes at its end, as the player's overview.
        static let fadeWidth: CGFloat = 60
        static let moreReserve: CGFloat = 100
        static var moreFont: Font { .callout.bold() }
        /// Who they are coming in once the server has said.
        static var detailsFade: Animation { .easeOut(duration: 0.3) }
    }
}
