import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's details and actions as the top of its page lays them out (`DetailHeaderView`), and Home's
/// featured item the very same way (`HomeFeatureView`), so its details and buttons are where its page
/// has them (the owner's ask: "the description row and buttons in the banner are not in the same
/// position as the ones on the detail view").
///
/// Its title, kind and genres, overview, year and length, a request's lines and its actions, in that
/// order and from the leading edge however wide it is (the owner's ask, of an iPhone Duo closed: "we
/// re-arrange the order of the description stack and we shouldnt do that. Buttons shouldn't be above the
/// description … let's not center align the text"). Wide, over the art's bottom, at most `detailsWidth`
/// across, `widePadding` in from the art's leading side and its bottom, with Starring and Director at the
/// trailing side where they're asked for and fit, and the trailer's mute button at the row's end.
/// Compact, as on an iPhone, across the width, with Starring and Director after the actions, where the
/// column beside them would be (mine).
struct DetailSummaryView<Actions: View>: View {
    let card: MediaCardViewModel
    /// Laid out across the width, as on an iPhone.
    let isCompact: Bool
    /// An episode's own page is titled by the episode, under its show, as on the TV.
    var titlesEpisode = false
    /// Whether its overview shows: Home's featured item leaves it out where it wouldn't fit.
    var showsOverview = true
    /// Whether Starring and Director show: beside the details on a wide window, after the overview on a
    /// compact one.
    var showsCredits = true
    /// How much Starring and Director show, which fade in with a page come in over Home's banner, whose
    /// details have none, as the rest moves (`DetailHeaderView`).
    var creditsOpacity = 1.0
    @ViewBuilder let actions: Actions

    var body: some View {
        if isCompact {
            compact
        } else {
            wide
        }
    }

    private var info: MediaDetailInfoViewModel { card.detailInfo }

    /// Its details and actions, in the same order however wide it is.
    private func details(overviewLines: Int) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            DetailTitleView(info: info, titlesEpisode: titlesEpisode)
            DetailClassificationView(info: info)
            if showsOverview {
                description(lineLimit: overviewLines)
            }
            DetailInfoLineView(card: card)
            if !info.requestLines.isEmpty {
                DetailCreditLinesView(lines: info.requestLines)
            }
            actions
                .padding(.top, Metrics.actionsSpacing)
        }
    }

    private var wide: some View {
        HStack(alignment: .bottom, spacing: Metrics.creditsSpacing) {
            details(overviewLines: Metrics.wideOverviewLines)
                .frame(maxWidth: Metrics.detailsWidth, alignment: .leading)
            Spacer(minLength: 0)
            if showsCredits && !info.credits.isEmpty {
                DetailCreditLinesView(lines: info.credits)
                    .frame(maxWidth: Metrics.creditsWidth, alignment: .leading)
                    .opacity(creditsOpacity)
            }
            TrailerMuteButton(card: card)
                .controlSize(.actions)
        }
        .padding(.horizontal, Metrics.widePadding)
        .padding(.bottom, Metrics.widePadding)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: Metrics.compactSpacing) {
            details(overviewLines: Metrics.compactOverviewLines)
            if showsCredits && !info.credits.isEmpty {
                DetailCreditLinesView(lines: info.credits)
                    .opacity(creditsOpacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.compactPadding)
    }

    private func description(lineLimit: Int) -> some View {
        DetailDescriptionView(card: card, titlesEpisode: titlesEpisode, lineLimit: lineLimit)
    }
}

extension DetailSummaryView {
    // Computed: a generic type can't have stored static properties.
    struct Metrics {
        /// 8 more than the page's margin, as it was before the margin grew.
        static var widePadding: CGFloat { ShelfView.Metrics.margin + 8 }
        static var detailsWidth: CGFloat { 560 }
        static var creditsWidth: CGFloat { 320 }
        static var creditsSpacing: CGFloat { 40 }
        /// Between its parts, and more above its actions, and between a compact layout's groups: 18, 30
        /// and 28, from 10, 18 and 16, then 14, 24 and 22 (the owner's asks: "let's relax the spacing on
        /// the backdrop and banner description blocks", then "make the description block including the
        /// description itself have more relaxed spacing. it's still a bit tight"; the amounts mine).
        static var spacing: CGFloat { 18 }
        static var actionsSpacing: CGFloat { 12 }
        static var wideOverviewLines: Int { 3 }
        static var compactOverviewLines: Int { 4 }
        static var compactSpacing: CGFloat { 28 }
        static var compactPadding: CGFloat { ShelfView.Metrics.margin }
    }
}
