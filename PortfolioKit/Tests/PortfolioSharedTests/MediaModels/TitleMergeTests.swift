import Foundation
import Testing

@testable import PortfolioShared

/// One copy of each title across a profile's servers.
struct TitleMergeTests {
    func movie(_ id: String, on server: String, tmdb: Int? = nil, imdb: String? = nil, userData: UserData = UserData()) -> MediaItem {
        MediaItem(id: id, name: "Arrival", kind: .movie, userData: userData, tmdbID: tmdb, imdbID: imdb, serverID: server)
    }

    @Test func showsATitleOnTwoServersOnceWhereItFirstComes() {
        let living = movie("a1", on: "living", tmdb: 329865)
        let other = MediaItem(id: "d1", name: "Dune", kind: .movie, tmdbID: 438631, serverID: "living")
        let office = movie("a2", on: "office", tmdb: 329865)

        #expect(TitleMerge.merged([living, other, office]).map(\.key) == [living.key, other.key])
    }

    @Test func matchesByIMDbIDWithoutATMDbID() {
        let living = movie("a1", on: "living", imdb: "tt2543164")
        let office = movie("a2", on: "office", imdb: "tt2543164")

        #expect(TitleMerge.merged([living, office]).map(\.key) == [living.key])
    }

    @Test func keepsTitlesWithNoIDAnotherServerCouldShareApart() {
        let living = movie("a1", on: "living")
        let office = movie("a1", on: "office")

        #expect(TitleMerge.merged([living, office]).map(\.key) == [living.key, office.key])
    }

    @Test func aMovieAndAShowWithTheSameTMDbIDAreApart() {
        let film = movie("m", on: "living", tmdb: 1399)
        let show = MediaItem(id: "s", name: "Game of Thrones", kind: .series, tmdbID: 1399, serverID: "office")

        #expect(TitleMerge.merged([film, show]).count == 2)
    }

    @Test func showsTheCopyPlayedMostRecentlyThenOnePartwayThrough() {
        let lastWeek = Date(timeIntervalSince1970: 1_800_000_000)
        let yesterday = lastWeek.addingTimeInterval(6 * 24 * 60 * 60)
        let played = movie("a2", on: "office", tmdb: 329865, userData: UserData(playbackPosition: .seconds(600), lastPlayed: yesterday))
        let older = movie("a1", on: "living", tmdb: 329865, userData: UserData(isPlayed: true, lastPlayed: lastWeek))
        let partway = movie("a3", on: "cabin", tmdb: 329865, userData: UserData(playbackPosition: .seconds(60)))
        let untouched = movie("a4", on: "attic", tmdb: 329865)

        #expect(TitleMerge.merged([older, played]).map(\.key) == [played.key])
        #expect(TitleMerge.merged([untouched, partway]).map(\.key) == [partway.key])
        // Nothing tells them apart: the first, the lead's.
        #expect(TitleMerge.merged([untouched, movie("a5", on: "garage", tmdb: 329865)]).map(\.key) == [untouched.key])
    }
}
