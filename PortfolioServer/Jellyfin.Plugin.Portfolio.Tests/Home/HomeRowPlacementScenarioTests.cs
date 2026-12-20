using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>
/// The app's tests that place Home's rows by driving its whole <c>HomeViewModel</c> against mock servers, rebuilt as
/// direct calls with the rows those mocks give it, each source's rows placed in turn as Home places them
/// (<see cref="HomeRowPlacement.Placing"/>, after <see cref="HomeRowPlacement.RowsBesides"/>, cut down to what the
/// source shows with, the group ending with the last source). Each test names the one it's from, and expects the
/// order it does. What each mock gives was read from the app's mocks and row sources, not from running them.
/// </summary>
public sealed class HomeRowPlacementScenarioTests
{
    private static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1_780_000_000);

    /// <summary>From <c>HomeViewModelTests.showsRecommendationsAfterContinueWatchingAndBeforeTheLatest</c>: the
    /// profile watched Arrival (Science Fiction), the server finds six science fiction movies like it, and Heat is
    /// partway through.</summary>
    [Fact]
    public void ShowsRecommendationsAfterContinueWatchingAndBeforeTheLatest()
    {
        var space = Movies("space", 6, "Science Fiction");
        var heat = Movie("heat");
        var home = Place(
            Ranking(movies: new() { ["Science Fiction"] = 1 }),
            ContinueWatching(heat),
            From(HomeRowSource.TailoredForYou, Row("tailored-for-you", HomeRowKind.TailoredForYou, space)),
            From(HomeRowSource.Recommendations(0), Row("recommendation-watched-arrival", HomeRowKind.Recommendation, space)),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [heat, .. space, Movie("arrival", "Science Fiction")])),
            From(HomeRowSource.GenreMovies(0), Row("genre-movies-science-fiction", HomeRowKind.GenreMovies, space)));

        // Every row after Tailored for You has its six movies. The Latest row, which shows with one, goes next without
        // them; the others, which would be left with none, go in as they are once nothing else can, sharing fewest
        // first.
        Assert.Equal(
            ["continue-watching", "tailored-for-you", "latest-movies", "recommendation-watched-arrival", "genre-movies-science-fiction"],
            Ids(home.Placed));
        Assert.Empty(Keys(home.Placed[2]).Intersect(Keys(home.Placed[1])));
        Assert.NotEmpty(home.Placed[2].Titles);
        Assert.Equal(space.Select(title => title.Id), Keys(home.Placed[3]));
    }

    /// <summary>From <c>HomeViewModelMoreRowsTests.showsTheFirstFourRecommendationsFirstAndTheRestFurtherDown</c>: the
    /// profile watched W1 to W5, W1 the most recently, and the server finds six movies like each, the newest of all
    /// of them in the Latest row.</summary>
    [Fact]
    public void ShowsTheFirstFourRecommendationsFirstAndTheRestFurtherDown()
    {
        var like = Enumerable.Range(1, 5).Select(number => Movies($"like-w{number}", 6)).ToList();
        var watched = Enumerable.Range(1, 5).Select(number => Movie($"w{number}")).ToList();
        // The 16 added last.
        HomeTitle[] latest = [.. like[4], watched[4], .. like[3], watched[3], like[2][5], like[2][4]];
        var home = Place(
            Ranking(),
            null,
            From(HomeRowSource.Recommendations(0), [.. Enumerable.Range(0, 4).Select(index => Row($"recommendation-watched-w{index + 1}", HomeRowKind.Recommendation, like[index]))]),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, latest)),
            From(HomeRowSource.Recommendations(1), Row("recommendation-watched-w5", HomeRowKind.Recommendation, like[4])));

        // After the Latest rows, with the first genre's movies, of which there are none; then the Latest row, which
        // shares movies with those before it wherever it goes, once nothing more is to come.
        Assert.Equal([.. Enumerable.Range(1, 5).Select(number => $"recommendation-watched-w{number}"), "latest-movies"], Ids(home.Placed));
    }

    /// <summary>From <c>HomeViewModelMoreRowsTests.ranksTheRowsByTheGenresTheProfileWatches</c>: Romance Films comes
    /// first in the profile's order, but they've watched only science fiction, all six of the server's.</summary>
    [Fact]
    public void RanksTheRowsByTheGenresTheProfileWatches()
    {
        var home = Place(
            Ranking(movies: new() { ["Science Fiction"] = 1 }),
            null,
            From(HomeRowSource.Latest("romance"), Row("latest-romance", HomeRowKind.Latest, Movies("love", 6, "Romance"))),
            From(HomeRowSource.Latest("science-fiction"), Row("latest-science-fiction", HomeRowKind.Latest, Movies("space", 6, "Science Fiction"))));

        Assert.Equal(["latest-science-fiction", "latest-romance"], Ids(home.Placed));
    }

    /// <summary>From <c>HomeViewModelMoreRowsTests.ranksTheCollectionsByTasteLeaningOnTheNewest</c>: the profile
    /// watches science fiction and likes Arrival; Westerns was added today, Space a year ago, though the server lists
    /// Space first. Home ranks its collections before their sources, so Westerns is its first; placed either way,
    /// Westerns goes first.</summary>
    [Fact]
    public void RanksTheCollectionsByTasteLeaningOnTheNewest()
    {
        var westernMovies = Movies("westerns", 3, "Western");
        var spaceMovies = Movies("space", 3, "Science Fiction");
        var arrival = Movie("arrival", "Science Fiction");
        var westerns = Row("collection-westerns", HomeRowKind.Collection, westernMovies) with { CollectionAdded = Now };
        var space = Row("collection-space", HomeRowKind.Collection, spaceMovies) with { CollectionAdded = Now.AddDays(-365) };
        var latest = Row("latest-movies", HomeRowKind.Latest, [.. westernMovies, .. spaceMovies, arrival]);
        var favorites = Row("favorites", HomeRowKind.Favorites, [arrival]);
        var ranking = Ranking(movies: new() { ["Science Fiction"] = 1 });

        foreach (var (first, second) in new[] { (westerns, space), (space, westerns) })
        {
            var home = Place(
                ranking,
                null,
                From(HomeRowSource.Collection(0), first),
                From(HomeRowSource.Latest("movies"), latest),
                From(HomeRowSource.Collection(1), second),
                From(HomeRowSource.Favorites, favorites));

            Assert.Equal("collection-westerns", home.Placed.First(row => row.Kind == HomeRowKind.Collection).Id);
        }
    }

    /// <summary>From <c>HomeViewModelMoreRowsTests.showsAPersonsRowOnceWhereTheServerRecommendsTheirMoviesToo</c>: the
    /// profile watched Arrival, directed by Denis Villeneuve, so the server recommends six movies of his, and he counts
    /// most with them too, which makes the same row again.</summary>
    [Fact]
    public void ShowsAPersonsRowOnceWhereTheServerRecommendsTheirMoviesToo()
    {
        var directed = Movies("directed", 6);
        var row = Row("recommendation-director-Denis Villeneuve", HomeRowKind.Recommendation, directed);
        var home = Place(
            Ranking(),
            null,
            From(HomeRowSource.Recommendations(0), row),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [Movie("arrival"), .. directed])),
            From(HomeRowSource.Person(0), row with { Kind = HomeRowKind.Person }));

        Assert.Single(home.Placed, placed => placed.Id == "recommendation-director-Denis Villeneuve");
    }

    /// <summary>From <c>HomeViewModelMoreRowsTests.ranksTheLatestRowsFavoritesGenresAndCollectionsTogether</c>: the
    /// profile watched Arrival (Science Fiction) last night and Notting Hill (Romance) a month ago, and three episodes
    /// of The Bear (Comedy and Drama) and one of Abbott Elementary (Comedy). They haven't watched 7 movies of Science
    /// Fiction, 6 of Romance and 6 shows of Comedy (Sitcom 1 on, whose first episode is next up), nor Severance
    /// (Drama), a favorite, and they've watched all of The Office (Comedy). Love 1 is a favorite too. The Space
    /// Collection has three movies, and a collection of two has too few for a row; Drama has two shows the profile
    /// hasn't watched, too few for one too.</summary>
    [Fact]
    public void RanksTheLatestRowsFavoritesGenresAndCollectionsTogether()
    {
        var space = Movies("space", 7, "Science Fiction");
        var love = Movies("love", 6, "Romance");
        var severance = Show("severance", "Drama");
        var bear = Show("the-bear", "Comedy", "Drama");
        var abbott = Show("abbott-elementary", "Comedy");
        var sitcoms = Enumerable.Range(1, 6).Select(number => Show($"sitcom-{number}", "Comedy")).ToList();
        var nextUp = new HomeTitle { Id = "sitcom-1-1", ShowId = "sitcom-1", IsShow = true };
        // About as Taste and ShowTaste weigh them: a month earlier counts about four fifths, and The Bear, with three
        // episodes played, counts more than Abbott Elementary.
        var ranking = Ranking(
            movies: new() { ["Science Fiction"] = 1, ["Romance"] = 0.79 },
            shows: new() { ["Comedy"] = 1, ["Drama"] = 0.74 });
        var home = Place(
            ranking,
            ContinueWatching(nextUp),
            From(HomeRowSource.TailoredForYou, Row("tailored-for-you", HomeRowKind.TailoredForYou, [.. space, .. love])),
            From(HomeRowSource.Collection(0), Row("collection-space", HomeRowKind.Collection, space[..3])),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [.. love, .. space, Movie("arrival", "Science Fiction"), Movie("notting-hill", "Romance")])),
            From(HomeRowSource.Latest("shows"), Row("latest-shows", HomeRowKind.Latest, [severance, bear, abbott, Show("the-office", "Comedy"), .. sitcoms])),
            From(HomeRowSource.Favorites, Row("favorites", HomeRowKind.Favorites, [love[0], severance])),
            From(HomeRowSource.GenreMovies(0), Row("genre-movies-science-fiction", HomeRowKind.GenreMovies, space)),
            From(HomeRowSource.GenreShows(0), Row("genre-shows-comedy", HomeRowKind.GenreShows, [bear, abbott, .. sitcoms[1..]])),
            From(HomeRowSource.GenreMovies(1), Row("genre-movies-romance", HomeRowKind.GenreMovies, love)));

        // In a library this small, most rows share titles: Latest Movies, the fullest of the movies the profile likes,
        // first; then those sharing nothing with the two rows before them; where every row left does, the best that
        // still has enough without what it shares, Latest Shows without Comedy Shows' sitcoms; then, with nothing more
        // to come, those that would be left with too few, sharing fewest first.
        Assert.Equal(
            [
                "continue-watching", "latest-movies", "genre-shows-comedy", "latest-shows", "tailored-for-you", "favorites",
                "collection-space", "genre-movies-romance", "genre-movies-science-fiction",
            ],
            Ids(home.Placed));
        var comedy = home.Placed.Single(row => row.Id == "genre-shows-comedy");
        var latestShows = home.Placed.Single(row => row.Id == "latest-shows");
        Assert.Empty(Keys(latestShows).Intersect(Keys(comedy)));
    }

    /// <summary>From <c>HomeViewModelRequestRowsTests.showsSeerrsPopularMoviesAndShowsAndTheGenresWatchedMostRankedByTaste</c>:
    /// the profile watched Arrival ("science fiction", as the server names it) last night, Spirited Away (Anime, which
    /// TMDb has no movie genre for) 10 days ago, and Heat (Crime) 20 days ago, and Severance is on the server. Seerr's
    /// most popular movies beyond the server are "Sci-Fi 1" to 7 (Science Fiction) and "Crime 1" to 6, and its most
    /// popular shows beyond it "Show 1" to 6.</summary>
    [Fact]
    public void ShowsSeerrsPopularMoviesAndShowsAndTheGenresWatchedMostRankedByTaste()
    {
        var sciFi = Enumerable.Range(1, 7).Select(number => Beyond($"seerr-movie-{200 + number}", "Science Fiction")).ToList();
        var crime = Enumerable.Range(1, 6).Select(number => Beyond($"seerr-movie-{300 + number}", "Crime")).ToList();
        var shows = Enumerable.Range(1, 6).Select(number => Beyond($"seerr-tv-{100 + number}") with { IsShow = true }).ToList();
        // About as Taste weighs them, each counting half as much for every 90 days it was played before the last.
        var ranking = Ranking(movies: new() { ["science fiction"] = 1, ["Anime"] = 0.93, ["Crime"] = 0.86 });
        var home = Place(
            ranking,
            null,
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [Movie("arrival", "science fiction"), Movie("spirited-away", "Anime"), Movie("heat", "Crime")])),
            From(HomeRowSource.Latest("shows"), Row("latest-tv-shows", HomeRowKind.Latest, [Show("severance")])),
            From(HomeRowSource.PopularMoviesToRequest, Row("popular-movies-to-request", HomeRowKind.PopularMoviesToRequest, [.. sciFi, .. crime])),
            From(HomeRowSource.PopularShowsToRequest, Row("popular-shows-to-request", HomeRowKind.PopularShowsToRequest, shows)),
            From(HomeRowSource.PopularGenreMoviesToRequest(0), Row("popular-movies-to-request-878", HomeRowKind.PopularGenreMoviesToRequest, sciFi)),
            From(HomeRowSource.PopularGenreMoviesToRequest(1), Row("popular-movies-to-request-80", HomeRowKind.PopularGenreMoviesToRequest, crime)));

        // Anime has no movie genre on TMDb, so Crime's follows Science Fiction's. The server's rows come first, as
        // they always outscore Seerr's; then Popular Movies, of both genres, suits the profile best of Seerr's. The
        // genres' rows share its movies, so they wait two rows, Popular Shows going between; then, with nothing more
        // to come, Crime's, sharing fewer of them.
        Assert.Equal(
            [
                "latest-movies", "latest-tv-shows", "popular-movies-to-request", "popular-shows-to-request",
                "popular-movies-to-request-80", "popular-movies-to-request-878",
            ],
            Ids(home.Placed));
    }

    /// <summary>From <c>HomeViewModelTopMoviesTests.waitsForTheRowsItSharesTitlesWithToBeTwoRowsBack</c>: Gravity is
    /// watched, and the server finds six science fiction movies like it, which suit the profile too; Arrival, partway
    /// through, and Heat are on the server. Trending today, after what Seerr wouldn't offer is passed over: Dune,
    /// Arrival, Contact, Heat, then "Extra 1" on; Seerr's most popular beyond the server are Dune, Contact,
    /// Interstellar and the ten extras.</summary>
    [Fact]
    public void WaitsForTheRowsTheTopTenMoviesSharesTitlesWithToBeTwoRowsBack()
    {
        var space = Movies("space", 6, "Science Fiction");
        var arrival = Movie("arrival");
        var heat = Movie("heat");
        var dune = Beyond("seerr-movie-2");
        var contact = Beyond("seerr-movie-3");
        var extras = Enumerable.Range(0, 10).Select(number => Beyond($"seerr-movie-{100 + number}")).ToList();
        var home = Place(
            Ranking(movies: new() { ["Science Fiction"] = 1 }),
            ContinueWatching(arrival),
            From(HomeRowSource.TailoredForYou, Row("tailored-for-you", HomeRowKind.TailoredForYou, space)),
            From(HomeRowSource.TopMovies, Row("top-movies", HomeRowKind.TopMovies, [dune, arrival, contact, heat, .. extras[..6]])),
            From(HomeRowSource.Recommendations(0), Row("recommendation-watched-gravity", HomeRowKind.Recommendation, space)),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [arrival, heat, .. space, Movie("gravity", "Science Fiction")])),
            From(HomeRowSource.GenreMovies(0), Row("genre-movies-science-fiction", HomeRowKind.GenreMovies, space)),
            From(HomeRowSource.PopularMoviesToRequest, Row("popular-movies-to-request", HomeRowKind.PopularMoviesToRequest, [dune, contact, Beyond("seerr-movie-4"), .. extras])));

        // Below Tailored for You, every row of the server's has the Space movies it has, or Arrival, in Continue
        // Watching, so Popular Movies to Request, sharing nothing, goes next, though it scores lower. The Top 10 has
        // Arrival and Seerr's movies trending today, most of them popular too, so it waits until neither is among the
        // two rows before it; the rest, with nothing more to come, go in sharing fewest first, the fullest of those
        // sharing as few.
        Assert.Equal(
            [
                "continue-watching", "tailored-for-you", "popular-movies-to-request", "latest-movies", "recommendation-watched-gravity",
                "top-movies", "genre-movies-science-fiction",
            ],
            Ids(home.Placed));
    }

    /// <summary>From <c>HomeViewModelTopShowsTests.comesAFewRowsAfterTheTopTenMovies</c>: Gravity is watched, and the
    /// server finds six science fiction movies like it, which suit the profile too; Arrival is partway through, and
    /// Heat, Severance and The Bear are on the server. Dune is the one movie trending today. Trending today among
    /// shows, after what Seerr wouldn't offer or hasn't aired is passed over: Pluribus, Severance, The Bear, Partly
    /// There, then "Extra 1" on, which are Seerr's most popular shows beyond the server but for the two of the
    /// server's.</summary>
    [Fact]
    public void ComesAFewRowsAfterTheTopTenMovies()
    {
        var space = Movies("space", 6, "Science Fiction");
        var arrival = Movie("arrival");
        var severance = Show("severance");
        var bear = Show("the-bear");
        var pluribus = Beyond("seerr-tv-1") with { IsShow = true };
        var partly = Beyond("seerr-tv-34") with { IsShow = true };
        var extras = Enumerable.Range(0, 10).Select(number => Beyond($"seerr-tv-{100 + number}") with { IsShow = true }).ToList();
        var home = Place(
            Ranking(movies: new() { ["Science Fiction"] = 1 }),
            ContinueWatching(arrival),
            From(HomeRowSource.TailoredForYou, Row("tailored-for-you", HomeRowKind.TailoredForYou, space)),
            From(HomeRowSource.TopMovies, Row("top-movies", HomeRowKind.TopMovies, [Beyond("seerr-movie-2")])),
            From(HomeRowSource.Recommendations(0), Row("recommendation-watched-gravity", HomeRowKind.Recommendation, space)),
            From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [Movie("heat"), .. space, Movie("gravity", "Science Fiction"), arrival])),
            From(HomeRowSource.TopShows, Row("top-shows", HomeRowKind.TopShows, [pluribus, severance, bear, partly, .. extras[..6]])),
            From(HomeRowSource.Latest("shows"), Row("latest-tv-shows", HomeRowKind.Latest, [severance, bear])),
            From(HomeRowSource.GenreMovies(0), Row("genre-movies-science-fiction", HomeRowKind.GenreMovies, space)),
            From(HomeRowSource.PopularShowsToRequest, Row("popular-shows-to-request", HomeRowKind.PopularShowsToRequest, [pluribus, partly, .. extras])));

        // A Top 10 counts as what's trending, above the rows of six science fiction movies here, so the Top 10 Movies,
        // the first to have loaded, goes first. The Top 10 Shows comes four rows after it at the least, and two after
        // Latest TV Shows, which has Severance and The Bear too, and Popular Shows to Request, which has the shows of
        // Seerr's it trends with.
        Assert.Equal(
            [
                "continue-watching", "top-movies", "tailored-for-you", "latest-tv-shows", "popular-shows-to-request", "latest-movies",
                "recommendation-watched-gravity", "top-shows", "genre-movies-science-fiction",
            ],
            Ids(home.Placed));
    }

    /// <summary>The owner's case ("the top 10s are stil like past almost all collections", "music videos get ranked way
    /// higher than they should"): a Home of franchise collections, a library of music videos, and the Top 10s, mostly
    /// Seerr's titles trending today, of genres the profile mostly doesn't watch, which the server's own in them come
    /// without. The profile watches action and adventure movies most, and crime dramas.</summary>
    [Fact]
    public void PlacesTheTopTensAmongTheFirstRowsAndTheMusicVideosBelowTheMoviesAndShows()
    {
        var ranking = Ranking(
            movies: new() { ["Action"] = 1, ["Adventure"] = 0.8, ["Science Fiction"] = 0.7, ["Thriller"] = 0.6, ["Drama"] = 0.5, ["Comedy"] = 0.4 },
            shows: new() { ["Drama"] = 1, ["Comedy"] = 0.8, ["Crime"] = 0.6 });
        string[][] trendingMovies = [["Action", "Adventure"], ["Comedy"], ["Horror"], ["Drama"], ["Animation", "Family"], ["Thriller"], ["Science Fiction"], ["Romance"]];
        string[][] trendingShows = [["Drama"], ["Comedy"], ["Crime"], ["Sci-Fi & Fantasy"], ["Reality"], ["Animation"], ["Documentary"]];
        var collections = Enumerable.Range(0, 10).Select(number => From(
            HomeRowSource.Collection(number),
            new HomeRow
            {
                Id = $"collection-{number}",
                Kind = HomeRowKind.Collection,
                Titles = Movies($"franchise-{number}", 3 + (number % 4), "Action"),
                // Two added this week, the rest over the last year.
                CollectionAdded = Now.AddDays(number < 2 ? -2 - number : -30 * number),
            })).ToArray();
        var home = Place(
            ranking,
            ContinueWatching(Movie("heat", "Crime")),
            [
                From(HomeRowSource.TailoredForYou, Row("tailored-for-you", HomeRowKind.TailoredForYou, Titled("tailored", 15, "Action", "Adventure"))),
                From(HomeRowSource.TopMovies, Row("top-movies", HomeRowKind.TopMovies, [Movie("trending-1"), Movie("trending-2"), .. trendingMovies.Select((genres, number) => Beyond($"seerr-movie-{number}", genres))])),
                From(HomeRowSource.Latest("movies"), Row("latest-movies", HomeRowKind.Latest, [.. Titled("latest-drama", 8, "Drama"), .. Titled("latest-comedy", 8, "Comedy", "Romance")])),
                From(HomeRowSource.TopShows, Row("top-shows", HomeRowKind.TopShows, [Show("trending-show-1"), Show("trending-show-2"), Show("trending-show-3"), .. trendingShows.Select((genres, number) => Beyond($"seerr-tv-{number}", genres) with { IsShow = true })])),
                From(HomeRowSource.Latest("shows"), Row("latest-shows", HomeRowKind.Latest, [.. Enumerable.Range(1, 8).Select(number => Show($"crime-drama-{number}", "Drama", "Crime")), .. Enumerable.Range(1, 8).Select(number => Show($"reality-{number}", "Reality"))])),
                From(HomeRowSource.Latest("music-videos"), Row("latest-music-videos", HomeRowKind.Latest, Enumerable.Range(1, 16).Select(number => new HomeTitle { Id = $"video-{number}", IsMovieOrShow = false, Genres = ["Pop"] }))),
                From(HomeRowSource.Favorites, Row("favorites", HomeRowKind.Favorites, Titled("favorite", 8, "Action", "Science Fiction"))),
                From(HomeRowSource.GenreMovies(0), Row("genre-movies-action", HomeRowKind.GenreMovies, Titled("action", 15, "Action", "Thriller"))),
                From(HomeRowSource.GenreShows(0), Row("genre-shows-drama", HomeRowKind.GenreShows, Enumerable.Range(1, 15).Select(number => Show($"drama-{number}", "Drama", "Crime")))),
                From(HomeRowSource.GenreMovies(1), Row("genre-movies-adventure", HomeRowKind.GenreMovies, Titled("adventure", 15, "Adventure", "Comedy"))),
                .. collections,
            ]);

        var ids = Ids(home.Placed);
        // Continue Watching is the first row: the Top 10 Movies, of the special sections the best suited, takes the
        // first special section's place after the rows that suit the profile best, the Top 10 Shows the next, and
        // the collections come after them. Every row of movies and shows on the server goes before the music videos.
        Assert.Equal(
            [
                "continue-watching", "tailored-for-you", "genre-movies-action", "genre-shows-drama", "genre-movies-adventure",
                "top-movies", "favorites", "latest-shows", "latest-movies", "latest-music-videos", "top-shows",
            ],
            ids);
        Assert.Equal(Enumerable.Range(0, 10).Select(number => $"collection-{number}").Order(), home.Waiting.Order());
    }

    /// <summary>The owner's ask, "at most in the top 15": every row of the server's suits the profile better than
    /// either Top 10, of titles they watch nothing like, and a collection added today better still.</summary>
    [Fact]
    public void PlacesTheTopTensByTheFifteenthRowAtTheLatest()
    {
        var home = Place(
            Ranking(movies: new() { ["Action"] = 1, ["Adventure"] = 0.9 }),
            ContinueWatching(Movie("heat")),
            [
                From(HomeRowSource.TopMovies, Row("top-movies", HomeRowKind.TopMovies, Titled("trending", 10, "Musical"))),
                From(HomeRowSource.TopShows, Row("top-shows", HomeRowKind.TopShows, Enumerable.Range(1, 10).Select(number => Show($"trending-show-{number}", "Reality")))),
                NewCollection("collection-new", 0),
                .. WellSuitedRows(0, 17),
            ]);

        var ids = Ids(home.Placed);
        // The collection goes first, as it still leaves the Top 10s their places: the first by the 10th, so the
        // second, five rows on, can still be by the 15th.
        Assert.Equal("collection-new", ids[1]);
        Assert.Equal(10, ids.IndexOf("top-movies") + 1);
        Assert.Equal(15, ids.IndexOf("top-shows") + 1);
        Assert.Equal(21, ids.Count);
    }

    /// <summary>With both Top 10s still to place, a collection that would keep the first from its place, five rows
    /// before the second's, waits until they've both gone, however well it suits the profile.</summary>
    [Fact]
    public void HoldsBackACollectionThatWouldKeepATopTenFromItsPlace()
    {
        var home = Place(
            Ranking(movies: new() { ["Action"] = 1, ["Adventure"] = 0.9 }),
            ContinueWatching(Movie("heat")),
            [
                NewCollection("collection-a", 0),
                NewCollection("collection-b", 1),
                From(HomeRowSource.TopMovies, Row("top-movies", HomeRowKind.TopMovies, Titled("trending", 10, "Musical"))),
                From(HomeRowSource.TopShows, Row("top-shows", HomeRowKind.TopShows, Enumerable.Range(1, 10).Select(number => Show($"trending-show-{number}", "Reality")))),
                .. WellSuitedRows(0, 17),
            ]);

        var ids = Ids(home.Placed);
        // The second collection could go five rows after the first, at the 7th, but that would leave the Top 10s the
        // 12th and the 17th at the soonest.
        Assert.Equal("collection-a", ids[1]);
        Assert.Equal(10, ids.IndexOf("top-movies") + 1);
        Assert.Equal(15, ids.IndexOf("top-shows") + 1);
        Assert.Equal(20, ids.IndexOf("collection-b") + 1);
    }

    /// <summary><paramref name="count"/> rows of the server's from <paramref name="first"/> on, each of 15 movies of the
    /// profile's two strongest genres, as well suited as each other.</summary>
    private static (HomeRowSource Source, HomeRow[] Rows)[] WellSuitedRows(int first, int count) =>
        [.. Enumerable.Range(first, count).Select(number => From(
            HomeRowSource.GenreMovies(number),
            Row($"row-{number}", HomeRowKind.GenreMovies, Titled($"row-{number}", 15, "Action", "Adventure"))))];

    /// <summary>A collection's row of 15 movies of the profile's two strongest genres, added now: better suited than
    /// any other row of them.</summary>
    private static (HomeRowSource Source, HomeRow[] Rows) NewCollection(string id, int rank) => From(
        HomeRowSource.Collection(rank),
        new HomeRow { Id = id, Kind = HomeRowKind.Collection, Titles = Titled(id, 15, "Action", "Adventure"), CollectionAdded = Now });

    private static HomeRowRanking Ranking(Dictionary<string, double>? movies = null, Dictionary<string, double>? shows = null) =>
        new(Now, movies, shows);

    private static HomeTitle Movie(string id, params string[] genres) => new() { Id = id, Genres = genres };

    private static HomeTitle Show(string id, params string[] genres) => new() { Id = id, IsShow = true, Genres = genres };

    /// <summary><paramref name="count"/> movies on the server, "<paramref name="name"/>-1" on, in
    /// <paramref name="genres"/>.</summary>
    private static List<HomeTitle> Titled(string name, int count, params string[] genres) =>
        [.. Enumerable.Range(1, count).Select(number => Movie($"{name}-{number}", genres))];

    /// <summary>A movie beyond the server, Seerr's.</summary>
    private static HomeTitle Beyond(string id, params string[] genres) => new() { Id = id, IsOnServer = false, Genres = genres };

    /// <summary><paramref name="count"/> movies, "<paramref name="name"/>-1" on, in <paramref name="genre"/> if
    /// given.</summary>
    private static List<HomeTitle> Movies(string name, int count, string? genre = null) =>
        [.. Enumerable.Range(1, count).Select(number => genre is null ? Movie($"{name}-{number}") : Movie($"{name}-{number}", genre))];

    private static HomeRow Row(string id, HomeRowKind kind, IEnumerable<HomeTitle> titles) => new() { Id = id, Kind = kind, Titles = [.. titles] };

    /// <summary>Continue Watching, which Home places first, for which the model has no kind of its own: any kind but a
    /// special section's stands in, as placing reads no more of it than its titles.</summary>
    private static HomeRow ContinueWatching(params HomeTitle[] titles) => Row("continue-watching", HomeRowKind.Latest, titles);

    private static (HomeRowSource Source, HomeRow[] Rows) From(HomeRowSource source, params HomeRow[] rows) => (source, rows);

    private static List<string> Ids(IEnumerable<HomeRow> rows) => [.. rows.Select(row => row.Id)];

    private static IEnumerable<string> Keys(HomeRow row) => row.Titles.Select(title => title.TitleKey);

    /// <summary>Each source's rows placed in turn, as Home places them as it loads: each row once, by its identifier,
    /// cut down to what its source shows with, after <paramref name="continueWatching"/> if there is one, the group
    /// ending with the last source, as every source has loaded.</summary>
    private static (IReadOnlyList<HomeRow> Placed, List<string> Waiting) Place(
        HomeRowRanking ranking,
        HomeRow? continueWatching,
        params (HomeRowSource Source, HomeRow[] Rows)[] sources)
    {
        IReadOnlyList<HomeRow> placed = continueWatching is null ? [] : [continueWatching];
        IReadOnlyList<HomeRowPlacement.CandidateRow> candidates = [];
        for (var index = 0; index < sources.Length; index++)
        {
            var (source, rows) = sources[index];
            (placed, candidates) = HomeRowPlacement.Placing(
                HomeRowPlacement.RowsBesides(rows, placed.Concat(candidates.Select(candidate => candidate.Row))),
                placed,
                candidates,
                ranking,
                source.FewestToShow,
                endsGroup: index == sources.Length - 1);
        }

        return (placed, candidates.Select(candidate => candidate.Row.Id).ToList());
    }
}
