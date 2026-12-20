using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>Tailored for You's scoring, with fixed movies: the app's own cases (<c>TasteTests</c>, every one of
/// them here, with the same movies and what they expect), so the two score alike.</summary>
public sealed class TasteTests
{
    /// <summary>When the most recent of the movies below was played.</summary>
    private static readonly DateTimeOffset LastNight = DateTimeOffset.FromUnixTimeSeconds(1_780_000_000);

    // What counts

    [Fact]
    public void PicksMoviesInTheGenresWatchedMost()
    {
        var taste = new Taste(
        [
            Watched("Arrival", ["Science Fiction"]),
            Watched("Dune", ["Science Fiction"]),
            Watched("Notting Hill", ["Romance"]),
        ]);

        var best = taste.Best([Unwatched("Before Sunrise", ["Romance"]), Unwatched("Interstellar", ["Science Fiction"])], limit: 10);

        Assert.Equal(["Interstellar", "Before Sunrise"], Names(best));
    }

    [Fact]
    public void CountsMoviesPlayedRecentlyMoreThanOlderOnes()
    {
        var taste = new Taste(
        [
            Watched("Hereditary", ["Horror"], daysBefore: 0),
            Watched("Superbad", ["Comedy"], daysBefore: 365),
        ]);

        var best = taste.Best([Unwatched("Booksmart", ["Comedy"]), Unwatched("Midsommar", ["Horror"])], limit: 10);

        Assert.Equal(["Midsommar", "Booksmart"], Names(best));
    }

    [Fact]
    public void CountsAMovieHalfAsMuchForEachNinetyDaysBeforeTheMostRecentPlay()
    {
        var movie = Watched("Heat", daysBefore: 90);

        Assert.Equal(0.5, Taste.Weight(movie, LastNight, null));
        Assert.Equal(0.25, Taste.Weight(Watched("Heat", daysBefore: 180), LastNight, null));
        Assert.Equal(1, Taste.Weight(Watched("Heat", daysBefore: 0), LastNight, null));
    }

    [Fact]
    public void CountsRewatchedMoviesMore()
    {
        var taste = new Taste(
        [
            Watched("Superbad", ["Comedy"], playCount: 1),
            Watched("Alien", ["Horror"], playCount: 4),
        ]);

        var best = taste.Best([Unwatched("Booksmart", ["Comedy"]), Unwatched("Aliens", ["Horror"])], limit: 10);

        Assert.Equal(["Aliens", "Booksmart"], Names(best));
        // Once more for each doubling of how many times it's been played.
        Assert.Equal(2, Taste.Weight(Watched("Alien", playCount: 2), LastNight, null));
        Assert.Equal(3, Taste.Weight(Watched("Alien", playCount: 4), LastNight, null));
        // A movie marked watched without playing it counts once.
        Assert.Equal(1, Taste.Weight(Watched("Alien", playCount: 0), LastNight, null));
    }

    [Fact]
    public void CountsAMovieWithNoDateAsPlayedWhenTheOldestWithOneWas()
    {
        var undated = Watched("Alien", daysBefore: null);
        var oldest = LastNight.AddDays(-90);

        Assert.Equal(0.5, Taste.Weight(undated, LastNight, oldest));
        // With none dated, every movie counts as played together.
        Assert.Equal(1, Taste.Weight(undated, null, null));
    }

    [Fact]
    public void FavorsMoviesByTheDirectorsWatched()
    {
        var taste = new Taste(
        [
            Watched("Arrival", ["Drama"], details: Details(directors: ["Denis Villeneuve"])),
            Watched("Lady Bird", ["Drama"], details: Details(directors: ["Greta Gerwig"])),
            Watched("Sicario", ["Drama"], details: Details(directors: ["Denis Villeneuve"])),
        ]);

        var best = taste.Best(
        [
            Unwatched("Manchester by the Sea", ["Drama"], rating: 9),
            Unwatched("Prisoners", ["Drama"], details: Details(directors: ["Denis Villeneuve"])),
        ], limit: 10);

        Assert.Equal(["Prisoners", "Manchester by the Sea"], Names(best));
    }

    [Fact]
    public void FavorsMoviesWithTheActorsWatched()
    {
        var taste = new Taste(
        [
            Watched("Drive", ["Thriller"], details: Details(actors: ["Ryan Gosling", "Carey Mulligan"])),
            Watched("Nightcrawler", ["Thriller"], details: Details(actors: ["Jake Gyllenhaal"])),
        ]);

        var best = taste.Best(
        [
            Unwatched("Zodiac", ["Thriller"], rating: 9, details: Details(actors: ["Mark Ruffalo"])),
            Unwatched("The Nice Guys", ["Comedy"], details: Details(actors: ["Ryan Gosling"])),
            Unwatched("Blade Runner 2049", ["Thriller"], details: Details(actors: ["Ryan Gosling"])),
        ], limit: 10);

        Assert.Equal(["Blade Runner 2049", "Zodiac", "The Nice Guys"], Names(best));
    }

    [Fact]
    public void FavorsMoviesFromTheStudiosWatched()
    {
        var taste = new Taste(
        [
            Watched("Up", ["Animation"], details: Details(studios: ["Pixar"])),
            Watched("Shrek", ["Animation"], details: Details(studios: ["DreamWorks"])),
            Watched("Coco", ["Animation"], details: Details(studios: ["Pixar"])),
        ]);

        var best = taste.Best(
        [
            Unwatched("Kung Fu Panda", ["Animation"], rating: 9, details: Details(studios: ["DreamWorks"])),
            Unwatched("Inside Out", ["Animation"], details: Details(studios: ["Pixar"])),
        ], limit: 10);

        Assert.Equal(["Inside Out", "Kung Fu Panda"], Names(best));
    }

    [Fact]
    public void FavorsMoviesInTheAudioLanguageWatched()
    {
        var taste = new Taste(
        [
            Watched("Oldboy", ["Thriller"], details: Details(language: "kor")),
            Watched("The Handmaiden", ["Thriller"], details: Details(language: "kor")),
            Watched("Se7en", ["Thriller"], details: Details(language: "eng")),
        ]);

        var best = taste.Best(
        [
            Unwatched("Gone Girl", ["Thriller"], rating: 9, details: Details(language: "eng")),
            Unwatched("Memories of Murder", ["Thriller"], details: Details(language: "KOR")),
        ], limit: 10);

        Assert.Equal(["Memories of Murder", "Gone Girl"], Names(best));
    }

    [Fact]
    public void TakesAMoviesLanguageFromItsDefaultAudioTrack()
    {
        var movie = new TasteMovie { Id = "oldboy", Name = "Oldboy" };

        Assert.Equal("kor", Assert.Single(Taste.Traits(Taste.Kind.Language, movie with { Audio = [new("eng"), new("kor", IsDefault: true)] })));
        // Else its first, and none for a language its server doesn't know.
        Assert.Equal("fre", Assert.Single(Taste.Traits(Taste.Kind.Language, movie with { Audio = [new("fre")] })));
        Assert.Empty(Taste.Traits(Taste.Kind.Language, movie with { Audio = [new("und")] }));
    }

    [Fact]
    public void CountsOnlyTheStrongestTwoGenresOfAMovie()
    {
        var taste = new Taste(
        [
            Watched("Alien", ["Science Fiction", "Horror"]),
            Watched("The Thing", ["Science Fiction", "Horror"]),
            Watched("Airplane!", ["Comedy"]),
        ]);
        var two = Unwatched("Event Horizon", ["Science Fiction", "Horror"]);
        var three = Unwatched("Galaxy Quest", ["Science Fiction", "Horror", "Comedy"]);

        Assert.Equal(taste.Score(two), taste.Score(three));
    }

    // What's left out

    [Fact]
    public void LeavesOutMoviesSharingOnlyALanguage()
    {
        var taste = new Taste([Watched("Amélie", ["Romance"], details: Details(language: "fre"))]);

        var best = taste.Best([Unwatched("La Haine", ["Crime"], details: Details(language: "fre"))], limit: 10);

        Assert.Empty(best);
    }

    [Fact]
    public void LeavesOutMoviesSharingNothing()
    {
        var taste = new Taste([Watched("Arrival", ["Science Fiction"])]);

        Assert.Empty(taste.Best([Unwatched("Notting Hill", ["Romance"])], limit: 10));
    }

    [Fact]
    public void LeavesOutMoviesWatchedOrStarted()
    {
        var taste = new Taste([Watched("Arrival", ["Science Fiction"])]);

        var best = taste.Best(
        [
            Unwatched("Arrival", ["Science Fiction"]),
            Unwatched("Dune", ["Science Fiction"]) with { IsPlayed = true },
            Unwatched("Contact", ["Science Fiction"]) with { PlaybackPosition = TimeSpan.FromSeconds(600) },
            Unwatched("Interstellar", ["Science Fiction"]),
        ], limit: 10);

        Assert.Equal(["Interstellar"], Names(best));
    }

    // Order

    [Fact]
    public void OrdersMoviesThatScoreTheSameByRatingThenName()
    {
        var taste = new Taste([Watched("Arrival", ["Science Fiction"])]);

        var best = taste.Best(
        [
            Unwatched("Moon", ["Science Fiction"], rating: 7.8),
            Unwatched("Contact", ["Science Fiction"], rating: 7.5),
            Unwatched("Annihilation", ["Science Fiction"], rating: 7.5),
        ], limit: 10);

        Assert.Equal(["Moon", "Annihilation", "Contact"], Names(best));
    }

    [Fact]
    public void ListsEachMovieOnceUpToItsLimit()
    {
        var taste = new Taste([Watched("Arrival", ["Science Fiction"])]);
        var moon = Unwatched("Moon", ["Science Fiction"], rating: 8);

        var best = taste.Best([moon, moon, Unwatched("Contact", ["Science Fiction"], rating: 7), Unwatched("Solaris", ["Science Fiction"], rating: 6)], limit: 2);

        Assert.Equal(["Moon", "Contact"], Names(best));
    }

    [Fact]
    public void KnowsNothingWithoutAnythingWatched()
    {
        var taste = new Taste([]);

        Assert.True(taste.IsEmpty);
        Assert.Empty(taste.Best([Unwatched("Moon", ["Science Fiction"])], limit: 10));
        Assert.Empty(taste.LeadingPeople(5));
        Assert.Empty(taste.LeadingGenres(5));
    }

    // Where to look

    [Fact]
    public void LeadsWithThePeopleAndGenresThatCountMost()
    {
        var taste = new Taste(
        [
            Watched("Arrival", ["Science Fiction", "Drama"], details: Details(directors: ["Villeneuve"], actors: ["Adams", "Renner"])),
            Watched("Sicario", ["Thriller", "Drama"], daysBefore: 90, details: Details(directors: ["Villeneuve"], actors: ["Blunt"])),
            Watched("Enemy", ["Thriller"], daysBefore: 180, details: Details(directors: ["Villeneuve"], actors: ["Gyllenhaal"])),
        ]);

        // The director and the actors of the most recent movie each lead their kind, and a director weighs more
        // than an actor.
        Assert.Equal(["Villeneuve", "Adams", "Renner"], taste.LeadingPeople(3));
        // Drama is in the two most recent, Thriller only in the older two.
        Assert.Equal(["Drama", "Science Fiction", "Thriller"], taste.LeadingGenres(3));
    }

    [Fact]
    public void NamesThePeopleThatCountMostWithWhatTheyCountFor()
    {
        var taste = new Taste(
        [
            Watched("Arrival", details: Details(directors: ["Villeneuve"], actors: ["Adams"])),
            // Someone who directs one and acts in another counts for what counts more.
            Watched("Her", daysBefore: 30, details: Details(directors: ["Jonze"], actors: ["Phoenix"])),
            Watched("Being John Malkovich", daysBefore: 60, details: Details(directors: ["Jonze"])),
            Watched("The Game", daysBefore: 400, details: Details(actors: ["Jonze"])),
        ]);

        // Jonze's two films as director outweigh Villeneuve's one, and Adams, an actor, comes between.
        Assert.Equal(["Jonze", "Adams", "Villeneuve", "Phoenix"], taste.LeadingCredits(4).Select(credit => credit.Name));
        Assert.Equal(taste.LeadingPeople(4), taste.LeadingCredits(4).Select(credit => credit.Name));
        Assert.Equal(
            [TasteCreditKind.Director, TasteCreditKind.Actor, TasteCreditKind.Director, TasteCreditKind.Actor],
            taste.LeadingCredits(4).Select(credit => credit.Kind));
        Assert.Equal(TasteCreditKind.Director, taste.LeadingCredits(4).FirstOrDefault(credit => credit.Name == "Jonze")?.Kind);
        Assert.Empty(new Taste([]).LeadingCredits(5));
    }

    // What Home ranks its rows by

    [Fact]
    public void GivesEachGenreWatchedItsAffinityTheStrongestOne()
    {
        var taste = new Taste(
        [
            Watched("Arrival", ["Science Fiction", "Drama"]),
            Watched("Dune", ["Science Fiction"]),
        ]);

        Assert.Equal(new Dictionary<string, double> { ["Science Fiction"] = 1, ["Drama"] = 0.5 }, taste.GenreAffinities);
    }

    /// <summary>A movie someone watched <paramref name="daysBefore"/> last night (never, for null),
    /// <paramref name="playCount"/> times.</summary>
    private static TasteMovie Watched(
        string name,
        string[]? genres = null,
        double? daysBefore = 0,
        int playCount = 1,
        MovieDetails? details = null) =>
        Movie(name, genres, details) with
        {
            IsPlayed = true,
            PlayCount = playCount,
            LastPlayed = daysBefore is { } days ? LastNight.AddSeconds(-days * 24 * 60 * 60) : null,
        };

    /// <summary>A movie someone hasn't watched.</summary>
    private static TasteMovie Unwatched(string name, string[]? genres = null, double? rating = null, MovieDetails? details = null) =>
        Movie(name, genres, details) with { CommunityRating = rating };

    private static TasteMovie Movie(string name, string[]? genres, MovieDetails? details) => new()
    {
        Id = name,
        Name = name,
        Genres = genres ?? [],
        Credits = details?.Credits ?? [],
        Studios = details?.Studios ?? [],
        Audio = details?.Audio ?? [],
    };

    /// <summary>What a movie's details say of it: each person credited by their name, which is also their
    /// identifier, and its language as its only audio track, the default.</summary>
    private static MovieDetails Details(string[]? directors = null, string[]? actors = null, string[]? studios = null, string? language = null) => new(
        [
            .. (directors ?? []).Select(director => new TasteCredit(director, director, TasteCreditKind.Director)),
            .. (actors ?? []).Select(actor => new TasteCredit(actor, actor, TasteCreditKind.Actor)),
        ],
        studios ?? [],
        language is null ? [] : [new TasteAudio(language, IsDefault: true)]);

    private static IEnumerable<string> Names(IEnumerable<TasteMovie> movies) => movies.Select(movie => movie.Name);

    /// <summary>What the app's tests give as a movie's <c>MediaItemDetails</c>.</summary>
    private sealed record MovieDetails(IReadOnlyList<TasteCredit> Credits, IReadOnlyList<string> Studios, IReadOnlyList<TasteAudio> Audio);
}
