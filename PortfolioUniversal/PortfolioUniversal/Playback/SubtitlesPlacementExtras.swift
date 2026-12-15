import PortfolioSharedPlaybackEngine
import SwiftUI

extension SubtitlesPlacement {
    /// Where a trailer's subtitles go over Home's feature: at its top, since its details and buttons take
    /// its bottom. Mine.
    static let featureTrailer = SubtitlesPlacement(textSize: 22, topInset: 20, widthShare: 0.7)
    /// Where a trailer's subtitles go over a grown card or a page's header: at its top, smaller than over
    /// the feature. Mine.
    static let cardTrailer = SubtitlesPlacement(textSize: 18, topInset: 16, widthShare: 0.8)
}
