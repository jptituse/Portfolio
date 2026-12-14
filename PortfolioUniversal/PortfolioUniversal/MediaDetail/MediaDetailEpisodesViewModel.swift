import Foundation
import Observation
import PortfolioShared
import PortfolioSharedUI

/// A show's seasons and episodes on its page or an episode's, as a season picker over a row of every
/// episode, season after season, as Apple's TV app has them: the row starts where the user is in the show
/// (`MediaDetailViewModel.startingEpisodeID`), choosing a season scrolls the row to it, and scrolling the
/// row by hand into another season picks that one.
@MainActor
@Observable
final class MediaDetailEpisodesViewModel {
    let page: MediaDetailViewModel

    /// The episode at the row's leading edge, which the row scrolls to as it changes and sets as it's
    /// scrolled.
    var scrolledEpisode: MediaItem.ID? {
        didSet {
            guard followsScroll, let season = season(of: scrolledEpisode), season != chosenSeason else { return }
            chosenSeason = season
        }
    }
    /// The season chosen, or scrolled into by hand, once one is.
    private(set) var chosenSeason: Int?

    /// Whether the row is being scrolled by hand, so the season follows it. Scrolled to a season chosen,
    /// it doesn't: the last season's first episode can't always reach the row's leading edge, and the
    /// season would go back to the one before it.
    @ObservationIgnored private var followsScroll = false

    init(page: MediaDetailViewModel) {
        self.page = page
    }

    var seasons: [MediaDetailViewModel.Season] { page.seasons }
    var episodes: [MediaCardViewModel] { page.episodes }

    /// The season the picker shows: the one chosen or scrolled into, else the one the row starts in, else
    /// the first.
    var selectedSeason: Int? {
        chosenSeason ?? season(of: page.startingEpisodeID) ?? seasons.first?.id
    }

    /// Starts the row where the user is in the show, once its episodes are in, unless it has been
    /// scrolled already.
    func start() {
        guard scrolledEpisode == nil, let start = page.startingEpisodeID else { return }
        followsScroll = false
        scrolledEpisode = start
    }

    /// Chooses `season`, scrolling the row to where the user is in it, else to its first episode.
    func choose(_ season: Int) {
        followsScroll = false
        chosenSeason = season
        scrolledEpisode = episode(in: season)
    }

    /// The row is scrolled by hand, or has stopped: its season follows it only while it's by hand.
    func scrolling(byHand: Bool) {
        followsScroll = byHand
    }

    /// Where choosing `season` scrolls the row: where the user is in the show, if that's in it, else its
    /// first episode.
    func episode(in season: Int) -> MediaItem.ID? {
        if let start = page.startingEpisodeID, self.season(of: start) == season { return start }
        return seasons.first { $0.id == season }?.firstEpisodeID
    }

    private func season(of episode: MediaItem.ID?) -> Int? {
        guard let episode, let card = episodes.first(where: { $0.item.id == episode }) else { return nil }
        return MediaDetailViewModel.seasonNumber(of: card.item)
    }

    // MARK: An episode's words

    /// "Episode 5", or "Special" for one in the specials.
    static func number(of item: MediaItem) -> String? {
        if item.episode?.seasonNumber == 0 { return String(localized: "Special") }
        return item.episode?.episodeNumber.map { String(localized: "Episode \($0)") }
    }

    /// When it aired, "Mar 4, 2022", a day the server gives as midnight in UTC; else its year.
    static func aired(_ item: MediaItem) -> String? {
        if let aired = item.premiereDate {
            return aired.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
        }
        return item.productionYear.map(String.init)
    }

    /// Its file's format and audio's languages, every one, then fewer and fewer, for the first that fits:
    /// the languages go first, then the format's last.
    static func tagLines(format: [String], languages: [String]) -> [[String]] {
        var lines = [format + languages]
        for count in stride(from: languages.count - 1, through: 0, by: -1) {
            lines.append(format + languages.prefix(count))
        }
        for count in stride(from: format.count - 1, through: 1, by: -1) {
            lines.append(Array(format.prefix(count)))
        }
        return lines
    }
}
