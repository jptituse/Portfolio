import Foundation
import Testing

@testable import PortfolioShared

/// Tailored for You's scoring, with fixed movies.
struct TasteTests {
    /// When the most recent of the movies below was played.
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    /// A movie someone watched `daysBefore` last night, `playCount` times.
    func watched(
        _ name: String,
        genres: [String] = [],
        daysBefore: Double? = 0,
        playCount: Int = 1,
        _ details: MediaItemDetails = MediaItemDetails()
    ) -> (item: MediaItem, details: MediaItemDetails) {
        let played = daysBefore.map { lastNight.addingTimeInterval(-$0 * 24 * 60 * 60) }
        let item = MediaItem(id: name, name: name, kind: .movie, genres: genres, userData: UserData(isPlayed: true, playCount: playCount, lastPlayed: played))
        return (item, details)
    }

    /// A movie someone hasn't watched.
    func unwatched(
        _ name: String,
        genres: [String] = [],
        rating: Double? = nil,
        userData: UserData = UserData(),
        _ details: MediaItemDetails = MediaItemDetails()
    ) -> (item: MediaItem, details: MediaItemDetails) {
        (MediaItem(id: name, name: name, kind: .movie, communityRating: rating, genres: genres, userData: userData), details)
    }

    func details(directors: [String] = [], actors: [String] = [], studios: [String] = [], language: String? = nil) -> MediaItemDetails {
        MediaItemDetails(
            credits: directors.map { Credit(personID: $0, name: $0, kind: .director) } + actors.map { Credit(personID: $0, name: $0, kind: .actor) },
            studios: studios,
            version: language.map { MediaVersion(audio: [MediaVersion.Audio(title: $0, language: $0, isDefault: true)]) }
        )
    }

    func names(_ items: [MediaItem]) -> [String] {
        items.map(\.name)
    }

    // MARK: What counts

    @Test func picksMoviesInTheGenresWatchedMost() {
        let taste = Taste(watched: [
            watched("Arrival", genres: ["Science Fiction"]),
            watched("Dune", genres: ["Science Fiction"]),
            watched("Notting Hill", genres: ["Romance"]),
        ])

        let best = taste.best(of: [unwatched("Before Sunrise", genres: ["Romance"]), unwatched("Interstellar", genres: ["Science Fiction"])], limit: 10)

        #expect(names(best) == ["Interstellar", "Before Sunrise"])
    }

    @Test func countsMoviesPlayedRecentlyMoreThanOlderOnes() {
        let taste = Taste(watched: [
            watched("Hereditary", genres: ["Horror"], daysBefore: 0),
            watched("Superbad", genres: ["Comedy"], daysBefore: 365),
        ])

        let best = taste.best(of: [unwatched("Booksmart", genres: ["Comedy"]), unwatched("Midsommar", genres: ["Horror"])], limit: 10)

        #expect(names(best) == ["Midsommar", "Booksmart"])
    }

    @Test func countsAMovieHalfAsMuchForEachNinetyDaysBeforeTheMostRecentPlay() {
        let movie = watched("Heat", daysBefore: 90).item

        #expect(Taste.weight(of: movie, newestPlay: lastNight, oldestPlay: nil) == 0.5)
        #expect(Taste.weight(of: watched("Heat", daysBefore: 180).item, newestPlay: lastNight, oldestPlay: nil) == 0.25)
        #expect(Taste.weight(of: watched("Heat", daysBefore: 0).item, newestPlay: lastNight, oldestPlay: nil) == 1)
    }

    @Test func countsRewatchedMoviesMore() {
        let taste = Taste(watched: [
            watched("Superbad", genres: ["Comedy"], playCount: 1),
            watched("Alien", genres: ["Horror"], playCount: 4),
        ])

        let best = taste.best(of: [unwatched("Booksmart", genres: ["Comedy"]), unwatched("Aliens", genres: ["Horror"])], limit: 10)

        #expect(names(best) == ["Aliens", "Booksmart"])
        // Once more for each doubling of how many times it's been played.
        #expect(Taste.weight(of: watched("Alien", playCount: 2).item, newestPlay: lastNight, oldestPlay: nil) == 2)
        #expect(Taste.weight(of: watched("Alien", playCount: 4).item, newestPlay: lastNight, oldestPlay: nil) == 3)
        // A movie marked watched without playing it counts once.
        #expect(Taste.weight(of: watched("Alien", playCount: 0).item, newestPlay: lastNight, oldestPlay: nil) == 1)
    }

    @Test func countsAMovieWithNoDateAsPlayedWhenTheOldestWithOneWas() {
        let undated = watched("Alien", daysBefore: nil).item
        let oldest = lastNight.addingTimeInterval(-90 * 24 * 60 * 60)

        #expect(Taste.weight(of: undated, newestPlay: lastNight, oldestPlay: oldest) == 0.5)
        // With none dated, every movie counts as played together.
        #expect(Taste.weight(of: undated, newestPlay: nil, oldestPlay: nil) == 1)
    }

    @Test func favorsMoviesByTheDirectorsWatched() {
        let taste = Taste(watched: [
            watched("Arrival", genres: ["Drama"], details(directors: ["Denis Villeneuve"])),
            watched("Lady Bird", genres: ["Drama"], details(directors: ["Greta Gerwig"])),
            watched("Sicario", genres: ["Drama"], details(directors: ["Denis Villeneuve"])),
        ])

        let best = taste.best(of: [
            unwatched("Manchester by the Sea", genres: ["Drama"], rating: 9),
            unwatched("Prisoners", genres: ["Drama"], details(directors: ["Denis Villeneuve"])),
        ], limit: 10)

        #expect(names(best) == ["Prisoners", "Manchester by the Sea"])
    }

    @Test func favorsMoviesWithTheActorsWatched() {
        let taste = Taste(watched: [
            watched("Drive", genres: ["Thriller"], details(actors: ["Ryan Gosling", "Carey Mulligan"])),
            watched("Nightcrawler", genres: ["Thriller"], details(actors: ["Jake Gyllenhaal"])),
        ])

        let best = taste.best(of: [
            unwatched("Zodiac", genres: ["Thriller"], rating: 9, details(actors: ["Mark Ruffalo"])),
            unwatched("The Nice Guys", genres: ["Comedy"], details(actors: ["Ryan Gosling"])),
            unwatched("Blade Runner 2049", genres: ["Thriller"], details(actors: ["Ryan Gosling"])),
        ], limit: 10)

        #expect(names(best) == ["Blade Runner 2049", "Zodiac", "The Nice Guys"])
    }

    @Test func favorsMoviesFromTheStudiosWatched() {
        let taste = Taste(watched: [
            watched("Up", genres: ["Animation"], details(studios: ["Pixar"])),
            watched("Shrek", genres: ["Animation"], details(studios: ["DreamWorks"])),
            watched("Coco", genres: ["Animation"], details(studios: ["Pixar"])),
        ])

        let best = taste.best(of: [
            unwatched("Kung Fu Panda", genres: ["Animation"], rating: 9, details(studios: ["DreamWorks"])),
            unwatched("Inside Out", genres: ["Animation"], details(studios: ["Pixar"])),
        ], limit: 10)

        #expect(names(best) == ["Inside Out", "Kung Fu Panda"])
    }

    @Test func favorsMoviesInTheAudioLanguageWatched() {
        let taste = Taste(watched: [
            watched("Oldboy", genres: ["Thriller"], details(language: "kor")),
            watched("The Handmaiden", genres: ["Thriller"], details(language: "kor")),
            watched("Se7en", genres: ["Thriller"], details(language: "eng")),
        ])

        let best = taste.best(of: [
            unwatched("Gone Girl", genres: ["Thriller"], rating: 9, details(language: "eng")),
            unwatched("Memories of Murder", genres: ["Thriller"], details(language: "KOR")),
        ], limit: 10)

        #expect(names(best) == ["Memories of Murder", "Gone Girl"])
    }

    @Test func takesAMoviesLanguageFromItsDefaultAudioTrack() {
        let version = MediaVersion(audio: [
            MediaVersion.Audio(title: "English", language: "eng"),
            MediaVersion.Audio(title: "Korean", language: "kor", isDefault: true),
        ])
        let item = MediaItem(id: "oldboy", name: "Oldboy", kind: .movie)

        #expect(Taste.traits(.language, of: item, details: MediaItemDetails(version: version)) == ["kor"])
        // Else its first, and none for a language its server doesn't know.
        #expect(Taste.traits(.language, of: item, details: MediaItemDetails(version: MediaVersion(audio: [MediaVersion.Audio(title: "French", language: "fre")]))) == ["fre"])
        #expect(Taste.traits(.language, of: item, details: MediaItemDetails(version: MediaVersion(audio: [MediaVersion.Audio(title: "Unknown", language: "und")]))).isEmpty)
    }

    @Test func countsOnlyTheStrongestTwoGenresOfAMovie() {
        let taste = Taste(watched: [
            watched("Alien", genres: ["Science Fiction", "Horror"]),
            watched("The Thing", genres: ["Science Fiction", "Horror"]),
            watched("Airplane!", genres: ["Comedy"]),
        ])
        let two = unwatched("Event Horizon", genres: ["Science Fiction", "Horror"])
        let three = unwatched("Galaxy Quest", genres: ["Science Fiction", "Horror", "Comedy"])

        #expect(taste.score(two.item, details: two.details) == taste.score(three.item, details: three.details))
    }

    // MARK: What's left out

    @Test func leavesOutMoviesSharingOnlyALanguage() {
        let taste = Taste(watched: [watched("Amélie", genres: ["Romance"], details(language: "fre"))])

        let best = taste.best(of: [unwatched("La Haine", genres: ["Crime"], details(language: "fre"))], limit: 10)

        #expect(best.isEmpty)
    }

    @Test func leavesOutMoviesSharingNothing() {
        let taste = Taste(watched: [watched("Arrival", genres: ["Science Fiction"])])

        #expect(taste.best(of: [unwatched("Notting Hill", genres: ["Romance"])], limit: 10).isEmpty)
    }

    @Test func leavesOutMoviesWatchedOrStarted() {
        let taste = Taste(watched: [watched("Arrival", genres: ["Science Fiction"])])

        let best = taste.best(of: [
            unwatched("Arrival", genres: ["Science Fiction"]),
            unwatched("Dune", genres: ["Science Fiction"], userData: UserData(isPlayed: true)),
            unwatched("Contact", genres: ["Science Fiction"], userData: UserData(playbackPosition: .seconds(600))),
            unwatched("Interstellar", genres: ["Science Fiction"]),
        ], limit: 10)

        #expect(names(best) == ["Interstellar"])
    }

    // MARK: Order

    @Test func ordersMoviesThatScoreTheSameByRatingThenName() {
        let taste = Taste(watched: [watched("Arrival", genres: ["Science Fiction"])])

        let best = taste.best(of: [
            unwatched("Moon", genres: ["Science Fiction"], rating: 7.8),
            unwatched("Contact", genres: ["Science Fiction"], rating: 7.5),
            unwatched("Annihilation", genres: ["Science Fiction"], rating: 7.5),
        ], limit: 10)

        #expect(names(best) == ["Moon", "Annihilation", "Contact"])
    }

    @Test func listsEachMovieOnceUpToItsLimit() {
        let taste = Taste(watched: [watched("Arrival", genres: ["Science Fiction"])])
        let moon = unwatched("Moon", genres: ["Science Fiction"], rating: 8)

        let best = taste.best(of: [moon, moon, unwatched("Contact", genres: ["Science Fiction"], rating: 7), unwatched("Solaris", genres: ["Science Fiction"], rating: 6)], limit: 2)

        #expect(names(best) == ["Moon", "Contact"])
    }

    @Test func knowsNothingWithoutAnythingWatched() {
        let taste = Taste(watched: [])

        #expect(taste.isEmpty)
        #expect(taste.best(of: [unwatched("Moon", genres: ["Science Fiction"])], limit: 10).isEmpty)
        #expect(taste.leadingPeople(5).isEmpty)
        #expect(taste.leadingGenres(5).isEmpty)
    }

    // MARK: Where to look

    @Test func leadsWithThePeopleAndGenresThatCountMost() {
        let taste = Taste(watched: [
            watched("Arrival", genres: ["Science Fiction", "Drama"], details(directors: ["Villeneuve"], actors: ["Adams", "Renner"])),
            watched("Sicario", genres: ["Thriller", "Drama"], daysBefore: 90, details(directors: ["Villeneuve"], actors: ["Blunt"])),
            watched("Enemy", genres: ["Thriller"], daysBefore: 180, details(directors: ["Villeneuve"], actors: ["Gyllenhaal"])),
        ])

        // The director and the actors of the most recent movie each lead their kind, and a director
        // weighs more than an actor.
        #expect(taste.leadingPeople(3) == ["Villeneuve", "Adams", "Renner"])
        // Drama is in the two most recent, Thriller only in the older two.
        #expect(taste.leadingGenres(3) == ["Drama", "Science Fiction", "Thriller"])
    }

    @Test func namesThePeopleThatCountMostWithWhatTheyCountFor() {
        let taste = Taste(watched: [
            watched("Arrival", details(directors: ["Villeneuve"], actors: ["Adams"])),
            // Someone who directs one and acts in another counts for what counts more.
            watched("Her", daysBefore: 30, details(directors: ["Jonze"], actors: ["Phoenix"])),
            watched("Being John Malkovich", daysBefore: 60, details(directors: ["Jonze"])),
            watched("The Game", daysBefore: 400, details(actors: ["Jonze"])),
        ])

        // Jonze's two films as director outweigh Villeneuve's one, and Adams, an actor, comes between.
        #expect(taste.leadingCredits(4).map(\.name) == ["Jonze", "Adams", "Villeneuve", "Phoenix"])
        #expect(taste.leadingCredits(4).map(\.name) == taste.leadingPeople(4))
        #expect(taste.leadingCredits(4).map(\.kind) == [.director, .actor, .director, .actor])
        #expect(taste.leadingCredits(4).first { $0.name == "Jonze" }?.kind == .director)
        #expect(Taste(watched: []).leadingCredits(5).isEmpty)
    }
}
