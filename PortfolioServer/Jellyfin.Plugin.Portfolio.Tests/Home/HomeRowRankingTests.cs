using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>How well each of Home's rows suits the profile (<see cref="HomeRowRanking"/>): by its titles' genres, how
/// full it is, and for a collection, how recently it was added: the app's own cases (<c>HomeRowRankingTests</c>), from
/// before Home's ranking moved to the server, and the server's since.</summary>
public sealed class HomeRowRankingTests
{
    private static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1_780_000_000);

    private readonly HomeRowRanking _ranking = new(
        Now,
        new Dictionary<string, double> { ["Science Fiction"] = 1, ["Drama"] = 0.5, ["Comedy"] = 0.2 },
        new Dictionary<string, double> { ["Crime"] = 1 });

    [Fact]
    public void ScoresATitleByItsTwoStrongestGenresHalfEach()
    {
        Assert.Equal(0.5, _ranking.Affinity(Movie("arrival", ["Science Fiction"])));
        Assert.Equal(0.75, _ranking.Affinity(Movie("dune", ["Drama", "Science Fiction", "Comedy"])));
        Assert.Equal(0, _ranking.Affinity(Movie("cats", ["Musical"])));
    }

    [Fact]
    public void ScoresAShowAndAnEpisodeByTheGenresTheProfileWatchesShowsIn()
    {
        var show = new HomeTitle { Id = "wire", IsShow = true, Genres = ["Crime", "Drama"] };
        var episode = new HomeTitle { Id = "wire-1", ShowId = "wire", IsShow = true, Genres = ["Crime"] };

        // Drama counts only among movies.
        Assert.Equal(0.5, _ranking.Affinity(show));
        Assert.Equal(0.5, _ranking.Affinity(episode));
    }

    [Fact]
    public void MatchesGenresWhateverTheirCaseAccentsAndWidth()
    {
        var ranking = new HomeRowRanking(Now, new Dictionary<string, double> { ["Comédie"] = 1 });

        Assert.Equal(0.5, ranking.Affinity(Movie("amelie", ["comedie"])));
    }

    [Fact]
    public void ScoresARowByItsTitlesOnAverage()
    {
        var full = Movies(15, ["Science Fiction"]).Concat(Movies(15, ["Musical"]));

        // Half of the way from the server's floor for the science fiction, the floor for the musicals.
        Assert.Equal(0.625, _ranking.Score(Row(full)));
    }

    [Fact]
    public void CountsATitleBeyondTheServerForLessThanOneOnIt()
    {
        var onServer = Movies(15, ["Science Fiction"]);
        var beyond = Movies(15, ["Science Fiction"], isOnServer: false);

        Assert.Equal(0.75, _ranking.Score(Row(onServer)));
        Assert.Equal(0.125, _ranking.Score(Row(beyond)));
        // A row mixing them falls between.
        var mixed = _ranking.Score(Row(onServer.Take(9).Concat(beyond.Take(6))));
        Assert.True(Math.Abs(mixed - (((9 * 0.75) + (6 * 0.125)) / 15)) < 0.000_001);
    }

    [Fact]
    public void NeverScoresARowOfTheServersTitlesBelowOneBeyondIt()
    {
        // The profile watches only these two genres, so a title in both suits them as well as can be.
        var ranking = new HomeRowRanking(Now, new Dictionary<string, double> { ["Science Fiction"] = 1, ["Drama"] = 1 });
        var leastOnServer = ranking.Score(Row([Movie("cats", ["Musical"])]));
        var mostBeyond = ranking.Score(Row(Movies(30, ["Science Fiction", "Drama"], isOnServer: false)));

        Assert.Equal(HomeRowRanking.BeyondServerCeiling, mostBeyond);
        Assert.True(leastOnServer > mostBeyond);
        // Nor a collection of the server's, however old.
        var old = Row([Movie("cats", ["Musical"])], HomeRowKind.Collection, Now.AddDays(-3650));
        Assert.True(ranking.Score(old) > mostBeyond);
    }

    [Fact]
    public void ScoresAFullerRowHigherForTheSameTaste()
    {
        var few = _ranking.Score(Row(Movies(3, ["Science Fiction"])));
        var many = _ranking.Score(Row(Movies(15, ["Science Fiction"])));
        var more = _ranking.Score(Row(Movies(30, ["Science Fiction"])));

        Assert.True(few < many);
        // Full at 15.
        Assert.Equal(many, more);
        Assert.Equal(HomeRowRanking.EmptyRowWeight, HomeRowRanking.SizeWeight(Row([])));
    }

    [Theory]
    [InlineData(HomeRowKind.TopMovies)]
    [InlineData(HomeRowKind.TopShows)]
    public void ScoresATop10AsWhatsTrendingWhereverItsTitlesAre(HomeRowKind kind)
    {
        var beyond = Row(Movies(10, ["Science Fiction"], isOnServer: false), kind);
        var onServer = Row(Movies(10, ["Science Fiction"]), kind);

        Assert.Equal(1, HomeRowRanking.SizeWeight(beyond));
        Assert.Equal(1, HomeRowRanking.SizeWeight(Row(Movies(4, ["Science Fiction"]), kind)));
        // Its floor and its titles' taste, Seerr's counting as the server's.
        Assert.Equal(HomeRowRanking.TopTenFloor + ((1 - HomeRowRanking.TopTenFloor) * 0.5), _ranking.Score(beyond), 12);
        Assert.Equal(_ranking.Score(onServer), _ranking.Score(beyond));
        // Of no taste, exactly its floor, whatever how many: summed title by title, ten came to a hair more than one.
        Assert.Equal(HomeRowRanking.TopTenFloor, _ranking.Score(Row(Movies(10, ["Musical"], isOnServer: false), kind)));
        Assert.Equal(HomeRowRanking.TopTenFloor, _ranking.Score(Row(Movies(1, ["Musical"]), kind)));
        // Above the fullest row to request of the same taste, which it scored as before, and a year-old collection's.
        Assert.True(_ranking.Score(beyond) > _ranking.Score(Row(Movies(15, ["Science Fiction"], isOnServer: false), HomeRowKind.PopularMoviesToRequest)));
        Assert.True(_ranking.Score(beyond) > _ranking.Score(Row(Movies(15, ["Science Fiction"]), HomeRowKind.Collection, Now.AddDays(-365))));
        // Below a full row of the server's more to the profile's taste.
        Assert.True(_ranking.Score(Row(Movies(15, ["Science Fiction", "Drama"]), HomeRowKind.TailoredForYou)) > _ranking.Score(beyond));
    }

    [Fact]
    public void CountsAMusicVideoLessThanAnyMovieOrShowOnTheServerWhateverItsGenres()
    {
        var musicVideos = Enumerable.Range(0, 15)
            .Select(index => new HomeTitle { Id = $"video-{index}", IsMovieOrShow = false, Genres = index % 2 == 0 ? ["Pop"] : ["Science Fiction"] });
        var latest = Row(musicVideos, HomeRowKind.Latest);

        Assert.Equal(HomeRowRanking.OtherKindWeight, _ranking.Score(latest), 12);
        // Below a full row of movies on the server the profile likes nothing like, where it scored as much.
        Assert.True(_ranking.Score(Row(Movies(15, ["Musical"]), HomeRowKind.Latest)) > _ranking.Score(latest));
        // Above the fullest row to request that suits them best.
        Assert.True(_ranking.Score(latest) > _ranking.Score(Row(Movies(15, ["Science Fiction", "Drama"], isOnServer: false), HomeRowKind.PopularMoviesToRequest)));
        Assert.True(HomeRowRanking.OtherKindWeight > HomeRowRanking.BeyondServerCeiling);
    }

    [Fact]
    public void LeansHeavilyOnHowRecentlyACollectionWasAdded()
    {
        var newComedies = _ranking.Score(Row(Movies(15, ["Comedy"]), HomeRowKind.Collection, Now));
        var oldSciFi = _ranking.Score(Row(Movies(15, ["Science Fiction"]), HomeRowKind.Collection, Now.AddDays(-365)));
        var monthOld = _ranking.Recency(Now.AddDays(-30));

        // New and less to their taste beats a year old and more.
        Assert.True(newComedies > oldSciFi);
        Assert.True(Math.Abs(monthOld - 0.5) < 0.000_001);
        Assert.Equal(0, _ranking.Recency(null));
    }

    [Fact]
    public void RanksOnlyByWhatsOnTheServerKnowingNothingOfTheProfile()
    {
        var ranking = new HomeRowRanking(Now);

        Assert.True(ranking.IsEmpty);
        // However full, so the server's rows keep their sources' order.
        Assert.Equal(HomeRowRanking.OnServerFloor, ranking.Score(Row(Movies(15, ["Science Fiction"]))));
        Assert.Equal(HomeRowRanking.OnServerFloor, ranking.Score(Row(Movies(3, ["Science Fiction"]))));
        Assert.Equal(0, ranking.Score(Row(Movies(15, ["Science Fiction"], isOnServer: false))));
        Assert.Equal(0, ranking.Score(Row([])));
    }

    private static HomeTitle Movie(string id, string[] genres, bool isOnServer = true) =>
        new() { Id = id, Genres = genres, IsOnServer = isOnServer };

    /// <summary>A row of <paramref name="titles"/>: a row of posters unless it's a collection's, added
    /// <paramref name="collectionAdded"/>.</summary>
    private static HomeRow Row(IEnumerable<HomeTitle> titles, HomeRowKind kind = HomeRowKind.Recommendation, DateTimeOffset? collectionAdded = null) =>
        new() { Id = "row", Kind = kind, Titles = [.. titles], CollectionAdded = collectionAdded };

    /// <summary><paramref name="count"/> movies in <paramref name="genres"/>, on the server unless they're
    /// Seerr's.</summary>
    private static List<HomeTitle> Movies(int count, string[] genres, bool isOnServer = true) =>
        [.. Enumerable.Range(0, count).Select(index => Movie($"{index}", genres, isOnServer))];
}
