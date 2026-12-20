using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>Where Home's rows come from, in order (<see cref="HomeRowSource"/>): the app's own cases that call its
/// order of sources and the server's recommendations' chunks and turn directly (in <c>HomeViewModelMoreRowsTests</c>),
/// every one, and what the app's tests of kept rows read of each source, so the two go alike.</summary>
public sealed class HomeRowSourceTests
{
    [Fact]
    public void TakesItsSourcesInOrderAsPlainData()
    {
        const string Library = "movies";
        const string Shows = "shows";

        // The Top 10 Shows a few rows after the Top 10 Movies: after the first library's latest, at least. A
        // collection between the two, and one after the Top 10 Shows, never one before the Top 10 Movies.
        Assert.Equal(
            [
                HomeRowSource.TailoredForYou, HomeRowSource.TopMovies, HomeRowSource.Recommendations(0), HomeRowSource.Collection(0),
                HomeRowSource.Latest(Library), HomeRowSource.TopShows, HomeRowSource.Collection(1), HomeRowSource.Latest(Shows),
                HomeRowSource.Favorites,
            ],
            HomeRowSource.Sources([Library, Shows]).Take(9));
        Assert.Equal(
            [
                HomeRowSource.TailoredForYou, HomeRowSource.TopMovies, HomeRowSource.Recommendations(0), HomeRowSource.Collection(0),
                HomeRowSource.TopShows, HomeRowSource.Collection(1), HomeRowSource.Favorites,
            ],
            HomeRowSource.Sources([]).Take(7));
        var sources = HomeRowSource.Sources([Library]);

        Assert.Equal(
            [
                HomeRowSource.TailoredForYou, HomeRowSource.TopMovies, HomeRowSource.Recommendations(0), HomeRowSource.Collection(0),
                HomeRowSource.Latest(Library), HomeRowSource.TopShows, HomeRowSource.Collection(1), HomeRowSource.Favorites,
            ],
            sources.Take(8));
        // By turns: a genre's movies, two more recommendations, a genre's shows, a director's or an actor's movies,
        // one of Seerr's rows, a collection.
        Assert.Equal(
            [
                HomeRowSource.GenreMovies(0), HomeRowSource.Recommendations(1), HomeRowSource.GenreShows(0), HomeRowSource.Person(0),
                HomeRowSource.PopularMoviesToRequest, HomeRowSource.Collection(2),
                HomeRowSource.GenreMovies(1), HomeRowSource.Recommendations(2), HomeRowSource.GenreShows(1), HomeRowSource.Person(1),
                HomeRowSource.PopularShowsToRequest, HomeRowSource.Collection(3),
                HomeRowSource.GenreMovies(2), HomeRowSource.Recommendations(3), HomeRowSource.GenreShows(2), HomeRowSource.Person(2),
                HomeRowSource.PopularGenreMoviesToRequest(0), HomeRowSource.Collection(4),
            ],
            sources.Skip(8).Take(18));
        // Every genre, person, recommendation and collection, up to each kind's bound.
        int Count(HomeRowKind kind) => sources.Count(source => source.Kind == kind);
        Assert.Equal(HomeRowSource.GenreRowCount, Count(HomeRowKind.GenreMovies));
        Assert.Equal(HomeRowSource.GenreRowCount, Count(HomeRowKind.GenreShows));
        Assert.Equal(HomeRowSource.RequestGenreRowCount, Count(HomeRowKind.PopularGenreMoviesToRequest));
        Assert.Equal(HomeRowSource.PersonRowCount, Count(HomeRowKind.Person));
        Assert.Equal(HomeRowSource.RecommendationChunkCount, Count(HomeRowKind.Recommendation));
        Assert.Equal(HomeRowSource.CollectionRowLimit, Count(HomeRowKind.Collection));
        // The rest of the collections once the others have run out: Seerr's rows run longest, the popular movies,
        // the popular shows and each genre's, each turn ending with a collection.
        var lastOther = sources.ToList().FindLastIndex(source => source.Kind != HomeRowKind.Collection);
        Assert.NotEqual(-1, lastOther);
        Assert.Equal(HomeRowSource.PopularGenreMoviesToRequest(HomeRowSource.RequestGenreRowCount - 1), sources[lastOther]);
        var collectionsAfter = HomeRowSource.RequestGenreRowCount + 3;
        Assert.Equal(
            Enumerable.Range(collectionsAfter, HomeRowSource.CollectionRowLimit - collectionsAfter).Select(HomeRowSource.Collection),
            sources.Skip(lastOther + 1));
    }

    [Fact]
    public void SplitsTheServersRecommendationsIntoChunks()
    {
        Assert.Equal(0..4, HomeRowSource.RecommendationRange(0));
        Assert.Equal(4..6, HomeRowSource.RecommendationRange(1));
        Assert.Equal(38..40, HomeRowSource.RecommendationRange(18));
        Assert.Equal(19, HomeRowSource.RecommendationChunkCount);
        Assert.Equal(40, HomeRowSource.RecommendationCount);
    }

    [Fact]
    public void TakesTheServersRecommendationsInTheTurnItTookThem()
    {
        var watched = Enumerable.Range(1, 4).Select(number => new Recommendation($"w{number}", HomeRowReason.Watched)).ToList();
        var liked = Enumerable.Range(1, 3).Select(number => new Recommendation($"l{number}", HomeRowReason.Liked)).ToList();
        var directed = new Recommendation("d", HomeRowReason.DirectedBy);
        var starring = new Recommendation("a", HomeRowReason.Starring);

        // As Jellyfin lists them: by kind.
        var inTurn = HomeRowSource.InTurn([.. watched, .. liked, directed, starring], recommendation => recommendation.Reason);

        Assert.Equal(
            [watched[0], watched[1], liked[0], liked[1], directed, starring, watched[2], watched[3], liked[2]],
            inTurn);
    }

    /// <summary>What <c>HomeViewModelMoreRowsTests</c>' <c>showsTheRowsThatChangeSlowlyAgainWithoutAskingForThem</c>
    /// and <c>asksForTheRowsThatFollowWhatsWatchedAgainOnceSomethingHasPlayed</c> read of each source, as the app
    /// keeps and asks again for their rows: genres, people, Seerr's rows to request, collections and the server's
    /// recommendations past the first chunk are kept, and Your Favorites, which changes as the profile marks them,
    /// isn't; the genres', people's and recommendations' rows follow what's watched, and collections don't.</summary>
    [Fact]
    public void KeepsTheRowsThatChangeSlowlyAndAsksAgainForThoseThatFollowWhatsWatched()
    {
        HomeRowSource[] kept =
        [
            HomeRowSource.GenreMovies(0), HomeRowSource.GenreShows(1), HomeRowSource.PopularMoviesToRequest, HomeRowSource.PopularShowsToRequest,
            HomeRowSource.PopularGenreMoviesToRequest(0), HomeRowSource.Person(2), HomeRowSource.Collection(0), HomeRowSource.Recommendations(1),
        ];
        HomeRowSource[] askedAgain =
        [
            HomeRowSource.TailoredForYou, HomeRowSource.TopMovies, HomeRowSource.TopShows, HomeRowSource.Recommendations(0),
            HomeRowSource.Latest("movies"), HomeRowSource.Favorites,
        ];
        Assert.All(kept, source => Assert.True(source.IsKept));
        Assert.All(askedAgain, source => Assert.False(source.IsKept));

        HomeRowSource[] following =
            [HomeRowSource.GenreMovies(0), HomeRowSource.GenreShows(1), HomeRowSource.Person(2), HomeRowSource.Recommendations(0), HomeRowSource.Recommendations(1)];
        HomeRowSource[] notFollowing =
        [
            HomeRowSource.TailoredForYou, HomeRowSource.TopMovies, HomeRowSource.TopShows, HomeRowSource.Latest("movies"), HomeRowSource.Favorites,
            HomeRowSource.PopularMoviesToRequest, HomeRowSource.PopularShowsToRequest, HomeRowSource.PopularGenreMoviesToRequest(0),
            HomeRowSource.Collection(0),
        ];
        Assert.All(following, source => Assert.True(source.FollowsWatching));
        Assert.All(notFollowing, source => Assert.False(source.FollowsWatching));
    }

    /// <summary>What <c>HomeViewModelMoreRowsTests</c>' <c>asksForNoCollectionsPastThoseItCouldShow</c> reads of each
    /// source: only the Top 10s and the collections give nothing but special sections, so once one is waiting and only
    /// those are left, nothing they give could show.</summary>
    [Fact]
    public void SaysWhichSourcesGiveOnlySpecialSections()
    {
        Assert.All([HomeRowSource.TopMovies, HomeRowSource.TopShows, HomeRowSource.Collection(5)], source => Assert.True(source.GivesOnlySpecialSections));
        Assert.All(
            [
                HomeRowSource.TailoredForYou, HomeRowSource.Recommendations(0), HomeRowSource.Latest("movies"), HomeRowSource.Favorites,
                HomeRowSource.GenreMovies(0), HomeRowSource.GenreShows(0), HomeRowSource.Person(0), HomeRowSource.PopularMoviesToRequest,
                HomeRowSource.PopularShowsToRequest, HomeRowSource.PopularGenreMoviesToRequest(0),
            ],
            source => Assert.False(source.GivesOnlySpecialSections));
    }

    private sealed record Recommendation(string Id, HomeRowReason Reason);
}
