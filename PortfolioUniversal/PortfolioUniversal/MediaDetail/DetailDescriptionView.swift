import PortfolioSharedUI
import SwiftUI

/// An item's overview, as a page's top and Home's featured item show it: an episode's number and name
/// leading it in bold (on a show's, its next episode's; on an episode's own page, titled by its name, just
/// its number), cut short after `lineLimit` lines with More, which opens it whole. Nothing while there's
/// nothing to say, or Spoiler Protection hides it.
struct DetailDescriptionView: View {
    let card: MediaCardViewModel
    /// Whether it's an episode's own page, titled by the episode.
    var titlesEpisode = false
    let lineLimit: Int

    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        let info = card.detailInfo
        let overview = info.overview(hidingSpoilers: hidesSpoilers)
        let lead = titlesEpisode && info.episodeTitle != nil ? info.episodeNumber : info.episodeLead
        if lead != nil || overview != nil {
            ExpandableTextView(
                text: Self.text(lead: lead, overview: overview),
                lineLimit: lineLimit,
                panel: MediaDetailPanel(title: titlesEpisode ? info.episodeTitle ?? info.title : info.title, subtitle: lead, text: overview)
            )
            .font(.app(.callout))
            .lineSpacing(Metrics.lineSpacing)
        }
    }

    private static func text(lead: String?, overview: String?) -> Text {
        switch (lead, overview) {
        case (let lead?, let overview?): Text("\(Text("\(lead):").bold()) \(overview)")
        case (let lead?, nil): Text(lead).bold()
        case (nil, let overview?): Text(overview)
        case (nil, nil): Text(verbatim: "")
        }
    }
}

extension DetailDescriptionView {
    struct Metrics {
        /// Between its lines: 5, from the font's own, then 3 (the owner's asks: "relax the spacing on the
        /// backdrop and banner description blocks", then "including the description itself … it's still
        /// a bit tight"; the amounts mine).
        static let lineSpacing: CGFloat = 5
    }
}
