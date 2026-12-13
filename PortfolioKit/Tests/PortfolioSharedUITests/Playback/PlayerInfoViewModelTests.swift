import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedUI

@MainActor
struct PlayerInfoViewModelTests {
    let arrival = MediaItem(
        id: "arrival",
        name: "Arrival",
        kind: .movie,
        overview: "A linguist works with the military to communicate with alien lifeforms.",
        productionYear: 2016,
        runtime: .seconds(6960),
        officialRating: "PG-13",
        genres: ["Drama", "Science Fiction"]
    )

    let cast = [
        Credit(personID: "amy", name: "Amy Adams", kind: .actor, role: "Louise Banks", imageTag: "a"),
        Credit(personID: "jeremy", name: "Jeremy Renner", kind: .actor, role: "Ian Donnelly"),
        Credit(personID: "denis", name: "Denis Villeneuve", kind: .director),
        // Credited twice, as some servers list someone.
        Credit(personID: "amy", name: "Amy Adams", kind: .actor, role: "Louise Banks"),
        Credit(personID: "guest", name: "Forest Whitaker", kind: .guestStar, role: ""),
    ]

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func describesAMovieByItsTitleGenreYearAndLength() {
        let info = PlayerInfoViewModel(item: arrival, images: nil)

        #expect(info.heading == "Arrival")
        #expect(info.overview == arrival.overview)
        #expect(info.metadata == "Drama • 2016 • 1 hr, 56 min")
        #expect(info.contentRating == "PG-13")
        #expect(info.artworkAspectRatio == 2.0 / 3)
    }

    @Test func leavesOutALengthUnderAMinuteOrUnknown() {
        let clip = MediaItem(id: "clip", name: "Clip", kind: .movie, productionYear: 2024, runtime: .seconds(30), genres: ["Documentary"])
        let unknown = MediaItem(id: "unknown", name: "Unknown", kind: .movie, runtime: .zero)

        #expect(PlayerInfoViewModel(item: clip, images: nil).metadata == "Documentary • 2024")
        #expect(PlayerInfoViewModel(item: unknown, images: nil).metadata == nil)
    }

    @Test func showsTheEnginesStatisticsAsTheyChange() {
        let engine = FakePlaybackEngine()
        let info = PlayerInfoViewModel(item: arrival, images: nil)
        info.follow(engine)
        #expect(info.statsColumns.isEmpty)

        engine.statistics = PlaybackStatistics(
            stream: PlaybackStatistics.Stream(method: .directPlay),
            audio: PlaybackStatistics.Audio(codec: "eac3", channels: 6, delivery: .passthrough),
            isUpdating: true
        )
        engine.liveStatistics = PlaybackStatistics.Live(bufferAhead: .seconds(8))

        #expect(info.statsColumns.map(\.title) == ["Stream", "Audio"])
        #expect(info.isUpdatingStatistics)
        #expect(info.playbackRows(display: nil).map(\.value) == ["8 s"])
    }

    @Test func headsAnEpisodeByItsNumberAndName() {
        let episode = MediaItem(
            id: "e5",
            name: "The Bridge",
            kind: .episode,
            episode: EpisodeInfo(seriesName: "Severance", seriesID: "severance", seasonNumber: 1, episodeNumber: 5)
        )

        let info = PlayerInfoViewModel(item: episode, images: nil)

        #expect(info.heading == "S1, E5 · The Bridge")
        #expect(info.artworkAspectRatio == 16.0 / 9)
        #expect(info.metadata == nil)
    }

    @Test func listsEveryoneInTheCastOnceWithTheCharacterTheyPlay() {
        let info = PlayerInfoViewModel(item: arrival, images: nil, details: MediaItemDetails(credits: cast))

        #expect(info.cast?.map(\.name) == ["Amy Adams", "Jeremy Renner", "Forest Whitaker"])
        #expect(info.cast?.map(\.role) == ["Louise Banks", "Ian Donnelly", nil])
    }

    @Test func asksForTheDetailsOnceWhenLoadedAndShowsTheirCastAndFormat() async {
        var asks = 0
        let version = MediaVersion(video: MediaVersion.Video(codec: "hevc", width: 3840, height: 2160))
        let info = PlayerInfoViewModel(item: arrival, images: nil) {
            asks += 1
            return MediaItemDetails(credits: cast, version: version)
        }
        #expect(info.cast == nil)

        info.load()
        info.load()
        await waitUntil { info.cast != nil }

        #expect(asks == 1)
        #expect(info.cast?.count == 3)
        #expect(info.badges.contains("4K"))
    }

    @Test func asksNothingWhenTheDetailsAreKnown() async {
        var asks = 0
        let info = PlayerInfoViewModel(item: arrival, images: nil, details: MediaItemDetails(credits: cast)) {
            asks += 1
            return nil
        }

        info.load()
        try? await Task.sleep(for: .milliseconds(20))

        #expect(asks == 0)
    }

    @Test func asksAgainAfterTheServerCouldntSay() async {
        var asks = 0
        let info = PlayerInfoViewModel(item: arrival, images: nil) {
            asks += 1
            return asks == 1 ? nil : MediaItemDetails(credits: cast)
        }

        info.load()
        await waitUntil { asks == 1 }
        try? await Task.sleep(for: .milliseconds(10))
        info.load()
        await waitUntil { info.cast != nil }

        #expect(asks == 2)
    }

    @Test func findsTheCastsPictures() {
        let info = PlayerInfoViewModel(item: arrival, images: DescribingPictures(), details: MediaItemDetails(credits: cast))
        let amy = try! #require(info.cast?.first)

        #expect(info.pictureURL(of: amy, pixelSize: CGSize(width: 520, height: 520))?.absoluteString == "https://images.test/people/amy/520")
    }

    @Test func choosesATabOnceFocusHasRestedOnIt() async {
        let info = PlayerInfoViewModel(item: arrival, images: nil, tabDwell: .milliseconds(30))

        info.tabFocused(.cast)
        #expect(info.selectedTab == .info)
        await waitUntil { info.selectedTab == .cast }

        #expect(info.selectedTab == .cast)
        #expect(info.tabDirection == 1)
    }

    @Test func passingOverATabDoesntChooseIt() async {
        let info = PlayerInfoViewModel(item: arrival, images: nil, tabDwell: .milliseconds(50))

        info.tabFocused(.cast)
        info.tabFocused(.stats)
        await waitUntil { info.selectedTab != .info }

        #expect(info.selectedTab == .stats)
    }

    @Test func focusLeavingTheTabsChoosesNothing() async {
        let info = PlayerInfoViewModel(item: arrival, images: nil, tabDwell: .milliseconds(20))

        info.tabFocused(.cast)
        info.tabFocused(nil)
        try? await Task.sleep(for: .milliseconds(60))

        #expect(info.selectedTab == .info)
    }

    @Test func selectingATabChoosesItAtOnceFromTheSideItsOn() {
        let info = PlayerInfoViewModel(item: arrival, images: nil)

        info.select(.stats)
        #expect(info.selectedTab == .stats)
        #expect(info.tabDirection == 1)

        info.select(.info)
        #expect(info.selectedTab == .info)
        #expect(info.tabDirection == -1)
    }

    // MARK: Up Next

    let halfLoop = MediaItem(
        id: "severance-s1e2",
        name: "Half Loop",
        kind: .episode,
        overview: "Mark is assigned a new office.",
        runtime: .seconds(3_120),
        officialRating: "TV-MA",
        genres: ["Drama"],
        images: [.primary: "still"],
        episode: EpisodeInfo(seriesName: "Severance", seriesID: "severance", seasonNumber: 1, episodeNumber: 2)
    )

    @Test func listsUpNextOnlyOnceThereIsANextEpisode() {
        let info = PlayerInfoViewModel(item: arrival, images: nil)
        #expect(info.tabs == [.info, .cast, .stats])
        #expect(info.nextEpisodeDescription(hidingSpoilers: false) == nil)

        info.offer(nextEpisode: halfLoop)

        #expect(info.tabs == [.info, .upNext, .cast, .stats])
        #expect(PlayerInfoViewModel.Tab.upNext.title == "Up Next")
    }

    @Test func describesTheNextEpisodeAsInfoDescribesWhatsPlaying() throws {
        let info = PlayerInfoViewModel(item: arrival, images: DescribingStills())
        info.offer(nextEpisode: halfLoop)

        let next = try #require(info.nextEpisodeDescription(hidingSpoilers: false))

        #expect(next.heading == "S1, E2 · Half Loop")
        #expect(next.overview == "Mark is assigned a new office.")
        #expect(next.metadata == "Drama • 52 min")
        #expect(next.contentRating == "TV-MA")
        #expect(next.artworkAspectRatio == 16.0 / 9)
        #expect(info.nextEpisodeStillURL(pixelSize: CGSize(width: 726, height: 408))?.absoluteString == "https://images.test/severance-s1e2/primary/726")
        // What's playing is described as before.
        #expect(info.itemDescription.heading == "Arrival")
        #expect(info.itemDescription.metadata == "Drama • 2016 • 1 hr, 56 min")
    }

    @Test func spoilerProtectionHidesWhatHappensInANextEpisodeNotWatchedAndBlursItsStill() {
        let info = PlayerInfoViewModel(item: arrival, images: nil)
        info.offer(nextEpisode: halfLoop)

        #expect(info.nextEpisodeDescription(hidingSpoilers: true)?.overview == nil)
        #expect(info.nextEpisodeIsSpoiler(hidingSpoilers: true))
        #expect(info.nextEpisodeDescription(hidingSpoilers: false)?.overview == halfLoop.overview)
        #expect(!info.nextEpisodeIsSpoiler(hidingSpoilers: false))

        let watched = PlayerInfoViewModel(item: arrival, images: nil)
        watched.offer(nextEpisode: MediaItem(
            id: "severance-s1e2",
            name: "Half Loop",
            kind: .episode,
            overview: "Mark is assigned a new office.",
            userData: UserData(isPlayed: true),
            episode: halfLoop.episode
        ))
        #expect(watched.nextEpisodeDescription(hidingSpoilers: true)?.overview == halfLoop.overview)
        #expect(!watched.nextEpisodeIsSpoiler(hidingSpoilers: true))
    }
}

/// Names each item's image by its item, kind and width.
private struct DescribingStills: MediaImageResolver {
    func url(for item: MediaItem, _ kind: MediaImageKind, pixelSize: CGSize) -> URL? {
        URL(string: "https://images.test/\(item.id)/\(kind)/\(Int(pixelSize.width))")
    }

    func url(for person: Person, pixelSize: CGSize) -> URL? {
        nil
    }
}
