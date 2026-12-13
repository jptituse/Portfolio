import Foundation
import Testing

@testable import PortfolioShared

/// The genres a profile watches shows in most, from the episodes they've played, with fixed shows.
struct ShowTasteTests {
    /// When the most recent of the episodes below was played.
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    let drama = Genre(id: "drama", name: "Drama")
    let comedy = Genre(id: "comedy", name: "Comedy")
    let crime = Genre(id: "crime", name: "Crime")
    let sciFi = Genre(id: "sci-fi", name: "Sci-Fi & Fantasy")

    /// `count` episodes of `show`, the last played `daysBefore` last night, each a day before the next.
    func episodes(of show: String, count: Int = 1, daysBefore: Double = 0) -> [MediaItem] {
        (0..<count).map { index in
            let played = lastNight.addingTimeInterval(-(daysBefore + Double(index)) * 24 * 60 * 60)
            return MediaItem(
                id: "\(show)-\(index)",
                name: "\(show) \(index)",
                kind: .episode,
                userData: UserData(isPlayed: true, playCount: 1, lastPlayed: played),
                episode: EpisodeInfo(seriesID: show)
            )
        }
    }

    @Test func leadsWithTheGenresOfTheShowsWatchedMost() {
        let taste = ShowTaste(
            episodes: episodes(of: "the-bear", count: 8) + episodes(of: "abbott", count: 1),
            genres: ["the-bear": [drama, comedy], "abbott": [comedy]]
        )

        // Comedy is in both; Drama in the one watched most.
        #expect(taste.leadingGenres(3) == [comedy, drama])
    }

    @Test func countsAShowWatchedLongAgoForLess() {
        let taste = ShowTaste(
            episodes: episodes(of: "severance", count: 4) + episodes(of: "the-wire", count: 4, daysBefore: 365),
            genres: ["severance": [sciFi], "the-wire": [crime]]
        )

        #expect(taste.leadingGenres(2) == [sciFi, crime])
    }

    @Test func countsAShowWithMoreEpisodesWatchedForMore() {
        let taste = ShowTaste(
            episodes: episodes(of: "abbott", count: 1) + episodes(of: "the-wire", count: 10, daysBefore: 1),
            genres: ["abbott": [comedy], "the-wire": [crime]]
        )

        // A day older, but ten episodes against one.
        #expect(taste.leadingGenres(1) == [crime])
    }

    @Test func goesByTheShowsOwnGenresWithTheServersIdentifiers() {
        let taste = ShowTaste(episodes: episodes(of: "severance"), genres: ["severance": [sciFi, drama]])

        #expect(Set(taste.leadingGenres(5)) == [sciFi, drama])
        #expect(taste.leadingGenres(5).allSatisfy { ["sci-fi", "drama"].contains($0.id) })
    }

    @Test func knowsNothingWithoutEpisodesOfShowsWithGenres() {
        let withoutShow = MediaItem(id: "e", name: "E", kind: .episode, userData: UserData(isPlayed: true, lastPlayed: lastNight))

        #expect(ShowTaste(episodes: [], genres: [:]).isEmpty)
        #expect(ShowTaste(episodes: [withoutShow], genres: [:]).isEmpty)
        #expect(ShowTaste(episodes: episodes(of: "severance"), genres: ["severance": []]).isEmpty)
        #expect(ShowTaste(episodes: episodes(of: "severance"), genres: [:]).leadingGenres(3).isEmpty)
    }
}
