using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

public class HomeRowMakerTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 13, 4, 0, 0, TimeSpan.Zero);
    private static readonly Guid User = Guid.NewGuid();

    // MARK: Continue Watching

    [Fact]
    public async Task ListsWhatTheyrePartwayThroughThenTheNextEpisodesOfOtherShows()
    {
        var library = new FakeHomeLibrary();
        var arrival = FakeHomeLibrary.Movie("Arrival");
        var severance = Guid.NewGuid();
        var bear = Guid.NewGuid();
        var severanceTwo = Episode("Severance 2", severance);
        library.Resume.AddRange([arrival, severanceTwo]);
        library.NextUp.AddRange([Episode("Severance 3", severance), severanceTwo, Episode("The Bear 1", bear)]);

        var row = await Maker(library).ContinueWatchingAsync();

        Assert.Equal(["Arrival", "Severance 2", "The Bear 1"], Names(row, library, arrival, severanceTwo, library.NextUp[2]));
    }

    // MARK: The library's rows

    [Fact]
    public async Task TitlesALatestRowByItsLibrary()
    {
        var library = new FakeHomeLibrary();
        var movies = new LibraryView(Guid.NewGuid(), "Films", "movies");
        library.Libraries.Add(movies);
        library.Latest[movies.Id] = [FakeHomeLibrary.Movie("Heat")];

        var (rows, isComplete) = await Maker(library).RowsAsync(HomeRowSource.Latest(movies.Id.ToString("N")));

        var row = Assert.Single(rows);
        Assert.True(isComplete);
        Assert.Equal($"latest-{movies.Id:N}", row.Id);
        Assert.Equal(HomeRowKind.Latest, row.Kind);
        Assert.Equal("Films", row.Name);
    }

    [Fact]
    public async Task ShowsTheFavoritesWithOne()
    {
        var library = new FakeHomeLibrary();
        var maker = Maker(library);
        Assert.Empty((await maker.RowsAsync(HomeRowSource.Favorites)).Rows);

        library.Favorites = [FakeHomeLibrary.Movie("Dune")];

        var row = Assert.Single((await Maker(library).RowsAsync(HomeRowSource.Favorites)).Rows);
        Assert.Equal("favorites", row.Id);
    }

    [Fact]
    public async Task LeavesWhatsWatchedAndInContinueWatchingOutOfAGenresRow()
    {
        var library = new FakeHomeLibrary();
        library.Watched.Add(FakeHomeLibrary.Watch(FakeHomeLibrary.Movie("Gravity", "Science Fiction")));
        var scienceFiction = new LibraryGenre(Guid.NewGuid(), "Science Fiction");
        library.MovieGenres.Add(scienceFiction);
        var movies = Enumerable.Range(1, 8).Select(number => FakeHomeLibrary.Movie($"Space {number}", "Science Fiction")).ToList();
        movies[0] = FakeHomeLibrary.Watch(movies[0]);
        library.Resume.Add(movies[1]);
        library.InGenre[scienceFiction.Id] = movies;

        var row = Assert.Single((await Maker(library).RowsAsync(HomeRowSource.GenreMovies(0))).Rows);

        Assert.Equal($"genre-movies-{scienceFiction.Id:N}", row.Id);
        Assert.Equal("Science Fiction", row.Name);
        Assert.Equal(movies.Skip(2).Select(movie => movie.Id.ToString("N")), row.Titles.Select(title => title.Id));
    }

    [Fact]
    public async Task LeavesOutAGenresRowWithTooFew()
    {
        var library = new FakeHomeLibrary();
        library.Watched.Add(FakeHomeLibrary.Watch(FakeHomeLibrary.Movie("Gravity", "Science Fiction")));
        var scienceFiction = new LibraryGenre(Guid.NewGuid(), "Science Fiction");
        library.MovieGenres.Add(scienceFiction);
        library.InGenre[scienceFiction.Id] = [.. Enumerable.Range(1, 5).Select(number => FakeHomeLibrary.Movie($"Space {number}"))];

        var (rows, isComplete) = await Maker(library).RowsAsync(HomeRowSource.GenreMovies(0));

        Assert.Empty(rows);
        Assert.True(isComplete);
    }

    [Fact]
    public async Task AsksWhatTheyWatchedOnceForEveryRowThatReadsIt()
    {
        var library = new FakeHomeLibrary();
        library.Watched.Add(FakeHomeLibrary.Watch(FakeHomeLibrary.Movie("Gravity", "Science Fiction")));
        var maker = Maker(library);

        await Task.WhenAll(
            maker.RowsAsync(HomeRowSource.TailoredForYou),
            maker.RowsAsync(HomeRowSource.GenreMovies(0)),
            maker.RowsAsync(HomeRowSource.GenreMovies(1)),
            maker.RowsAsync(HomeRowSource.Person(0)));

        Assert.Equal(1, library.Asks(nameof(IHomeLibrary.WatchedMoviesAsync)));
        Assert.Equal(1, library.Asks(nameof(IHomeLibrary.MovieGenresAsync)));
    }

    // MARK: Recommendations

    [Fact]
    public void KeepsSixPlacesForSeerrsSuggestionsInARecommendationsRow()
    {
        var recommendation = new LibraryRecommendation(
            HomeRowReason.Watched,
            "Arrival",
            Guid.NewGuid(),
            [.. Enumerable.Range(1, 12).Select(number => FakeHomeLibrary.Movie($"Server {number}"))]);
        var suggestions = Enumerable.Range(1, 10).Select(number => FakeHomeSeerr.Movie(number, $"Seerr {number}")).ToList();

        var row = HomeRowMaker.RecommendationRow(recommendation, suggestions, HomeRowKind.Recommendation)!;

        Assert.Equal(15, row.Titles.Count);
        Assert.Equal(9, row.Titles.Count(title => title.IsOnServer));
        Assert.Equal($"recommendation-watched-{recommendation.BaselineId:N}", row.Id);
        Assert.Equal("Arrival", row.Name);
        Assert.Equal(HomeRowReason.Watched, row.Reason);
    }

    [Fact]
    public void FillsARecommendationsRowWithSeerrsWhereTheServerHasFew()
    {
        var watched = FakeHomeLibrary.Watch(FakeHomeLibrary.Movie("Seen"));
        var dune = FakeHomeLibrary.Movie("Dune") with { TmdbId = 1 };
        var recommendation = new LibraryRecommendation(HomeRowReason.DirectedBy, "Denis Villeneuve", null, [watched, dune, FakeHomeLibrary.Movie("Sicario")]);
        // Dune's on the server, so Seerr's copy is left out.
        var suggestions = Enumerable.Range(1, 12).Select(number => FakeHomeSeerr.Movie(number, $"Seerr {number}")).ToList();

        var row = HomeRowMaker.RecommendationRow(recommendation, suggestions, HomeRowKind.Recommendation)!;

        Assert.Equal(["Dune", "Sicario"], row.Titles.Take(2).Select(title => title.Id == dune.Id.ToString("N") ? "Dune" : "Sicario"));
        Assert.Equal(13, row.Titles.Count);
        Assert.DoesNotContain(row.Titles, title => title.Id == watched.Id.ToString("N") || title.Id == "seerr-movie-1");
        Assert.Equal("recommendation-director-Denis Villeneuve", row.Id);
    }

    [Fact]
    public void LeavesOutARecommendationsRowWithTooFew()
    {
        var recommendation = new LibraryRecommendation(HomeRowReason.Starring, "Amy Adams", null, [.. Enumerable.Range(1, 3).Select(number => FakeHomeLibrary.Movie($"Movie {number}"))]);

        Assert.Null(HomeRowMaker.RecommendationRow(recommendation, [FakeHomeSeerr.Movie(1, "One"), FakeHomeSeerr.Movie(2, "Two")], HomeRowKind.Recommendation));
        Assert.NotNull(HomeRowMaker.RecommendationRow(recommendation, [.. Enumerable.Range(1, 3).Select(number => FakeHomeSeerr.Movie(number, "Seerr"))], HomeRowKind.Recommendation));
    }

    [Fact]
    public async Task GoesOnWithSeerrsSuggestionsLikeTheMovieWatched()
    {
        var library = new FakeHomeLibrary();
        var arrival = FakeHomeLibrary.Movie("Arrival");
        library.MovieTmdbIds[329865] = arrival.Id;
        library.Recommendations.Add(new LibraryRecommendation(HomeRowReason.Watched, "Arrival", arrival.Id, [.. Enumerable.Range(1, 4).Select(number => FakeHomeLibrary.Movie($"Server {number}"))]));
        var seerr = new FakeHomeSeerr();
        seerr.LikeMovie[329865] = [FakeHomeSeerr.Movie(1, "Contact"), FakeHomeSeerr.Movie(2, "Interstellar")];

        var row = Assert.Single((await Maker(library, seerr).RowsAsync(HomeRowSource.Recommendations(0))).Rows);

        Assert.Equal(["seerr-movie-1", "seerr-movie-2"], row.Titles.Skip(4).Select(title => title.Id));
        Assert.Equal(HomeRowKind.Recommendation, row.Kind);
    }

    [Fact]
    public async Task MakesNoRowForSomeoneTheServerRecommendsMoviesOfAlready()
    {
        var library = new FakeHomeLibrary();
        var villeneuve = new LibraryCredit(Guid.NewGuid(), "Denis Villeneuve", LibraryCreditKind.Director);
        library.Watched.Add(FakeHomeLibrary.Watch(FakeHomeLibrary.Movie("Arrival", "Science Fiction") with { People = [villeneuve] }));
        library.Crediting[villeneuve.PersonId] = [.. Enumerable.Range(1, 8).Select(number => FakeHomeLibrary.Movie($"Villeneuve {number}"))];
        var maker = Maker(library);

        var row = Assert.Single((await maker.RowsAsync(HomeRowSource.Person(0))).Rows);
        Assert.Equal("recommendation-director-Denis Villeneuve", row.Id);
        Assert.Equal(HomeRowKind.Person, row.Kind);
        Assert.Equal(HomeRowReason.DirectedBy, row.Reason);

        library.Recommendations.Add(new LibraryRecommendation(HomeRowReason.DirectedBy, "Denis Villeneuve", null, []));

        Assert.Empty((await Maker(library).RowsAsync(HomeRowSource.Person(0))).Rows);
    }

    [Fact]
    public async Task MarksTheRowsNotCompleteWhereTheServerCouldntRecommend()
    {
        var library = new FakeHomeLibrary { FailsRecommendations = true };
        var maker = Maker(library);

        var (rows, isComplete) = await maker.RowsAsync(HomeRowSource.Recommendations(0));

        Assert.Empty(rows);
        Assert.False(isComplete);
        Assert.False(maker.IsComplete);
    }

    // MARK: Seerr's rows

    [Fact]
    public async Task FillsATopTenWithTheServersItemsInTheirPlaces()
    {
        var library = new FakeHomeLibrary();
        var dune = library.Visible([FakeHomeLibrary.Movie("Dune")])[0];
        var seerr = new FakeHomeSeerr
        {
            // The last is one the person can't see on the server.
            TopMovies = [new HomeTitle { Id = dune.Id.ToString("N") }, FakeHomeSeerr.Movie(1, "Wicked"), new HomeTitle { Id = Guid.NewGuid().ToString("N") }],
        };

        var row = Assert.Single((await Maker(library, seerr).RowsAsync(HomeRowSource.TopMovies)).Rows);

        Assert.Equal("top-movies", row.Id);
        Assert.Equal([dune.Id.ToString("N"), "seerr-movie-1"], row.Titles.Select(title => title.Id));
    }

    [Fact]
    public async Task MakesNoneOfSeerrsRowsWithoutSeerr()
    {
        var library = new FakeHomeLibrary();
        var seerr = new FakeHomeSeerr { TopMovies = [FakeHomeSeerr.Movie(1, "Wicked")] };
        var maker = new HomeRowMaker(library, seerr, _ => Task.FromResult<HomeSeerrContext?>(null), User, Now, CancellationToken.None);

        var (rows, isComplete) = await maker.RowsAsync(HomeRowSource.TopMovies);

        Assert.Empty(rows);
        Assert.True(isComplete);
        Assert.Empty(seerr.Contexts);
    }

    [Fact]
    public async Task MarksARowNotCompleteWhereSeerrCouldntSay()
    {
        var library = new FakeHomeLibrary();
        var seerr = new FakeHomeSeerr { PopularMovies = null };
        var maker = Maker(library, seerr);

        var (rows, isComplete) = await maker.RowsAsync(HomeRowSource.PopularMoviesToRequest);

        Assert.Empty(rows);
        Assert.False(isComplete);
        Assert.False(maker.IsComplete);
    }

    [Fact]
    public async Task AsksSeerrAsTheirAccountWithWhatsOnTheServer()
    {
        var library = new FakeHomeLibrary();
        var seerr = new FakeHomeSeerr { PopularMovies = [.. Enumerable.Range(1, 6).Select(number => FakeHomeSeerr.Movie(number, "Seerr"))] };
        var context = new HomeSeerrContext(7, true, new Dictionary<int, Guid>(), new Dictionary<int, Guid>(), Now);
        var asked = 0;
        var maker = new HomeRowMaker(library, seerr, _ => Task.FromResult<HomeSeerrContext?>(context with { Account = ++asked + 6 }), User, Now, CancellationToken.None);

        var row = Assert.Single((await maker.RowsAsync(HomeRowSource.PopularMoviesToRequest)).Rows);
        await maker.RowsAsync(HomeRowSource.PopularShowsToRequest);

        Assert.Equal("popular-movies-to-request", row.Id);
        Assert.Equal(1, asked);
        Assert.All(seerr.Contexts, asking => Assert.Equal(7, asking.Account));
    }

    // MARK: Collections

    [Fact]
    public async Task MakesACollectionsRowWithThreeOfItsItems()
    {
        var library = new FakeHomeLibrary();
        var space = new LibraryItem { Id = Guid.NewGuid(), Name = "Space", Kind = LibraryItemKind.BoxSet, DateCreated = Now.AddDays(-1) };
        var westerns = new LibraryItem { Id = Guid.NewGuid(), Name = "Westerns", Kind = LibraryItemKind.BoxSet, DateCreated = Now.AddDays(-2) };
        library.Collections.AddRange([space, westerns]);
        library.CollectionItems[space.Id] = [.. Enumerable.Range(1, 3).Select(number => FakeHomeLibrary.Movie($"Space {number}"))];
        library.CollectionItems[westerns.Id] = [.. Enumerable.Range(1, 2).Select(number => FakeHomeLibrary.Movie($"Western {number}"))];
        var maker = Maker(library);

        var row = Assert.Single((await maker.RowsAsync(HomeRowSource.Collection(0))).Rows);
        var (second, _) = await maker.RowsAsync(HomeRowSource.Collection(1));

        Assert.Equal($"collection-{space.Id:N}", row.Id);
        Assert.Equal(space.Id.ToString("N"), row.ItemId);
        Assert.Equal("Space", row.Name);
        Assert.Empty(second);
        Assert.Equal(1, library.Asks(nameof(IHomeLibrary.CollectionsAsync)));
    }

    // MARK: Helpers

    private static HomeRowMaker Maker(FakeHomeLibrary library, FakeHomeSeerr? seerr = null)
    {
        var context = new HomeSeerrContext(7, true, library.MovieTmdbIds, library.ShowTmdbIds, Now);
        return new HomeRowMaker(library, seerr ?? new FakeHomeSeerr(), _ => Task.FromResult<HomeSeerrContext?>(context), User, Now, CancellationToken.None);
    }

    private static LibraryItem Episode(string name, Guid show) => new()
    {
        Id = Guid.NewGuid(),
        Name = name,
        Kind = LibraryItemKind.Episode,
        ShowId = show,
    };

    private static List<string> Names(HomeRow row, FakeHomeLibrary library, params LibraryItem[] items)
    {
        var names = items.ToDictionary(item => item.Id.ToString("N"), item => item.Name);
        return [.. row.Titles.Select(title => names.GetValueOrDefault(title.Id, "?"))];
    }
}
