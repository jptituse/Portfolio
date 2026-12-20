using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>Home ranking its rows in groups by how well they suit the profile, and keeping rows that share titles
/// apart: a row never has a title one of the two rows before it has, one that can't go anywhere else leaves out the
/// titles it shares if it still has enough, and else goes at the end of its group
/// (<see cref="HomeRowPlacement.Placing"/>). The app's own cases (<c>HomeRowCollisionsTests</c>), every one, so the
/// two place alike.</summary>
public sealed class HomeRowCollisionsTests
{
    /// <summary>How much each genre counts with the profile: a row's titles in "Liked" suit them best.</summary>
    private readonly HomeRowRanking _ranking = new(
        DateTimeOffset.FromUnixTimeSeconds(1_780_000_000),
        new Dictionary<string, double> { ["Liked"] = 1, ["Fine"] = 0.4 });

    // Titles shared

    [Fact]
    public void ARowSharingATitleWithTheRowBeforeItWaitsUntilTwoRowsAreBetweenThem()
    {
        var home = Placed([[Row("a", ["1", "2"])], [Row("b", ["2", "3"])], [Row("c", ["4"])], [Row("d", ["5"])]]);

        Assert.Equal(["a", "c", "d", "b"], home.Placed);
        Assert.Empty(home.Candidates);
    }

    [Fact]
    public void ARowSharingATitleWithTheRowTwoBeforeItWaitsToo()
    {
        // As full as each other, so they'd go in as they loaded.
        var home = Placed([[Row("a", ["1", "a"])], [Row("b", ["2", "b"])], [Row("c", ["3", "1"])], [Row("d", ["4", "d"])]]);

        Assert.Equal(["a", "b", "d", "c"], home.Placed);
    }

    [Fact]
    public void RowsSharingNothingStayInOrder()
    {
        var home = Placed([[Row("a", ["1"])], [Row("b", ["2"]), Row("c", ["3"])], [Row("d", ["1"])]]);

        // The last shares a title with the first, three rows before it.
        Assert.Equal(["a", "b", "c", "d"], home.Placed);
    }

    [Fact]
    public void ARowThatCanGoNowhereElseGoesAtTheEndOfItsGroup()
    {
        HomeRow[][] group = [[Row("a", ["1", "2"])], [Row("b", ["1", "2"])], [Row("c", ["1"])], [Row("d", ["3"])]];
        var home = Placed(group);

        // B and C share with A, and with each other: D goes between, then C, sharing fewer, then B.
        Assert.Equal(["a", "d", "c", "b"], home.Placed);
        Assert.Empty(home.Candidates);

        // Before the next group's rows, though they share nothing.
        var next = Placed([.. group, [Row("e", ["4"])], [Row("f", ["5"])]], groupEnds: [3, 5]);
        Assert.Equal(["a", "d", "c", "b", "e", "f"], next.Placed);
    }

    // Titles left out

    [Fact]
    public void ARowThatCanGoNowhereElseLeavesOutTheTitlesItSharesIfItStillHasEnough()
    {
        var home = PlacedRows([[Row("a", ["1", "2", "3"])], [Row("b", ["1", "4", "5"])]], fewestToShow: 2);

        Assert.Equal(["a", "b"], home.Placed.Select(row => row.Id));
        Assert.Equal(["4", "5"], Titles(home.Placed)["b"]);
    }

    [Fact]
    public void ARowWaitsForAPlaceClearOfWhatItSharesBeforeItLeavesAnythingOut()
    {
        var home = PlacedRows(
            [[Row("a", ["1", "2", "3"])], [Row("b", ["1", "4", "5"])], [Row("c", ["6", "7", "8"])], [Row("d", ["9", "10", "11"])]],
            fewestToShow: 2);

        Assert.Equal(["a", "c", "d", "b"], home.Placed.Select(row => row.Id));
        Assert.Equal(["1", "4", "5"], Titles(home.Placed)["b"]);
    }

    [Fact]
    public void ARowThatWouldBeLeftWithTooFewGoesAtTheEndOfItsGroupAsItIs()
    {
        // B would be left with one title, too few; C with two.
        var home = PlacedRows([[Row("a", ["1", "2", "3"])], [Row("b", ["1", "2", "4"])], [Row("c", ["1", "5", "6"])]], fewestToShow: 2);

        Assert.Equal(["a", "c", "b"], home.Placed.Select(row => row.Id));
        Assert.Equal(["5", "6"], Titles(home.Placed)["c"]);
        Assert.Equal(["1", "2", "4"], Titles(home.Placed)["b"]);
    }

    [Fact]
    public void LeavesTheTitlesOfBothRowsBeforeOut()
    {
        var home = PlacedRows(
            // As full as each other, so they'd go in as they loaded.
            [[Row("a", ["1", "2", "7", "8"])], [Row("b", ["3", "4", "9", "10"])], [Row("c", ["1", "3", "5", "6"])]],
            fewestToShow: 2);

        Assert.Equal(["a", "b", "c"], home.Placed.Select(row => row.Id));
        Assert.Equal(["5", "6"], Titles(home.Placed)["c"]);
    }

    [Theory]
    [InlineData(HomeRowKind.TopMovies)]
    [InlineData(HomeRowKind.Collection)]
    public void NeverCutsDownASpecialSection(HomeRowKind kind)
    {
        // A full row to the profile's taste, so it goes first: a Top 10 counts as full.
        string[] full = [.. Enumerable.Range(1, HomeRowRanking.FullRowCount).Select(number => $"{number}")];
        var home = PlacedRows([[Row("a", full, genre: "Liked")], [Row("special", ["1", "77", "78"], kind)]], fewestToShow: 1);

        // A Top 10's places and a collection's movies are what they are.
        Assert.Equal(["a", "special"], home.Placed.Select(row => row.Id));
        Assert.Equal(["1", "77", "78"], Titles(home.Placed)["special"]);
    }

    [Fact]
    public void CutsDownOnlyTheRowsOfSourcesThatShowWithFewer()
    {
        Assert.Null(HomeRowSource.TopMovies.FewestToShow);
        Assert.Null(HomeRowSource.TopShows.FewestToShow);
        Assert.Null(HomeRowSource.Collection(0).FewestToShow);
        Assert.Equal(HomeRows.FavoritesMinimumCount, HomeRowSource.Favorites.FewestToShow);
        Assert.Equal(HomeRows.MinimumRowCount, HomeRowSource.Recommendations(1).FewestToShow);
        Assert.Equal(HomeRows.MinimumRowCount, HomeRowSource.GenreMovies(0).FewestToShow);
        Assert.Equal(HomeRows.MinimumRowCount, HomeRowSource.Person(0).FewestToShow);
        Assert.Equal(HomeRows.MinimumRowCount, HomeRowSource.PopularMoviesToRequest.FewestToShow);
    }

    [Fact]
    public void AnEpisodeCountsAsItsShow()
    {
        var show = new HomeTitle { Id = "show", IsShow = true };
        var episode = new HomeTitle { Id = "episode", ShowId = "show", IsShow = true };
        var home = Placed([
            // Continue Watching, for which the model has no kind of its own: any kind but a special section's stands in.
            [new HomeRow { Id = "continue", Kind = HomeRowKind.Latest, Titles = [episode] }],
            [new HomeRow { Id = "latest-shows", Kind = HomeRowKind.Latest, Titles = [show] }],
            [Row("b", ["2"])],
            [Row("c", ["3"])],
        ]);

        Assert.Equal(["continue", "b", "c", "latest-shows"], home.Placed);
    }

    [Fact]
    public void ASpecialSectionKeepsItsDistanceAsItWaits()
    {
        var home = Placed([
            [Row("top-movies", ["1"], HomeRowKind.TopMovies)],
            [Row("tailored", ["1"])],
            [Row("collection", ["2"], HomeRowKind.Collection)],
            [Row("latest", ["3"])],
            [Row("favorites", ["4"])],
            [Row("because", ["5"])],
        ]);

        // Tailored for You waits for two rows that share nothing with the Top 10, and the collection, too soon after
        // the Top 10, waits for four.
        Assert.Equal(["top-movies", "latest", "favorites", "tailored", "because", "collection"], home.Placed);
    }

    [Fact]
    public void KeepsTheRowsOfAWatchedMovieAndItsDirectorApart()
    {
        // As the owner saw: a movie's recommendations and its director's sharing two movies, and the Top 10 the movie
        // itself.
        var home = Placed([
            [Row("top-movies", ["matrix", "dune"], HomeRowKind.TopMovies, genre: "Fine")],
            [Row("because-reloaded", ["matrix", "revolutions", "speed-racer", "dark-city"], genre: "Liked")],
            [Row("directed-by-wachowski", ["revolutions", "speed-racer", "bound", "cloud-atlas"], genre: "Liked")],
            [Row("latest", ["arrival"], genre: "Fine")],
            [Row("favorites", ["heat"], genre: "Fine")],
        ]);

        // The Top 10, which counts as full, suits them best, so it goes first, and the director's row, which shares
        // nothing with it; Because You Watched, which shares a movie with each, waits for two rows that don't.
        Assert.Equal(["top-movies", "directed-by-wachowski", "latest", "favorites", "because-reloaded"], home.Placed);
    }

    // Ranking

    [Fact]
    public void PlacesTheRowThatSuitsTheProfileBestFirst()
    {
        var home = Placed([[Row("fine", ["1"], genre: "Fine")], [Row("unknown", ["2"])], [Row("liked", ["3"], genre: "Liked")]]);

        Assert.Equal(["liked", "fine", "unknown"], home.Placed);
    }

    [Fact]
    public void KeepsTheOrderTheyLoadedInForRowsThatSuitTheProfileAlike()
    {
        var home = Placed([[Row("b", ["1"], genre: "Fine")], [Row("a", ["2"], genre: "Fine"), Row("c", ["3"], genre: "Fine")]]);

        Assert.Equal(["b", "a", "c"], home.Placed);
    }

    [Fact]
    public void RanksRowsOnceAGroupOfTwentyHasGathered()
    {
        HomeRow[] liked = [Row("liked", ["liked"], genre: "Liked")];
        var fewer = Placed([.. Others(HomeRowPlacement.RankingGroupSize - 2), liked], groupEnds: []);

        // One short of a group, nothing goes in yet.
        Assert.Empty(fewer.Placed);
        Assert.Equal(HomeRowPlacement.RankingGroupSize - 1, fewer.Candidates.Count);

        var enough = Placed([.. Others(HomeRowPlacement.RankingGroupSize - 1), liked], groupEnds: []);

        // The whole group goes in, the row that suits the profile best first, though it loaded last.
        Assert.Equal(HomeRowPlacement.RankingGroupSize, enough.Placed.Count);
        Assert.Equal("liked", enough.Placed[0]);
        Assert.Empty(enough.Candidates);
    }

    [Fact]
    public void RanksEachGroupOnItsOwnAfterThoseBefore()
    {
        var size = HomeRowPlacement.RankingGroupSize;
        HomeRow[] liked = [Row("liked", ["liked"], genre: "Liked")];
        // The first group of plain rows, then the next, whose last suits the profile best.
        var home = Placed([.. Others(size), .. Others(size - 1, from: 200), liked], groupEnds: []);

        Assert.Equal(2 * size, home.Placed.Count);
        Assert.Equal(Enumerable.Range(100, size).Select(number => $"row-{number}"), home.Placed.Take(size));
        // It leads its own group, but never comes before the group ranked before it.
        Assert.Equal("liked", home.Placed[size]);
    }

    private static HomeTitle Movie(string id, string? genre) => new() { Id = id, Genres = genre is null ? [] : [genre] };

    /// <summary>A row of <paramref name="titles"/>, of posters unless it's a special section's, each title in
    /// <paramref name="genre"/> if given.</summary>
    private static HomeRow Row(string id, string[] titles, HomeRowKind kind = HomeRowKind.Recommendation, string? genre = null) =>
        new() { Id = id, Kind = kind, Titles = [.. titles.Select(title => Movie(title, genre))] };

    /// <summary>Each placed row's titles, by its identifier.</summary>
    private static Dictionary<string, List<string>> Titles(IEnumerable<HomeRow> rows) =>
        rows.ToDictionary(row => row.Id, row => row.Titles.Select(title => title.Id).ToList());

    /// <summary><paramref name="count"/> rows of one title each, none shared, each its own source.</summary>
    private static IEnumerable<HomeRow[]> Others(int count, int from = 100) =>
        Enumerable.Range(from, count).Select(number => new[] { Row($"row-{number}", [$"{number}"]) });

    /// <summary>Each source's rows placed in turn, as Home adds them while they load: a group ending with each of
    /// <paramref name="groupEnds"/>, else with the last source, as every source has loaded. Rows can be cut down to
    /// <paramref name="fewestToShow"/> titles, if given.</summary>
    private (IReadOnlyList<HomeRow> Placed, List<string> Candidates) PlacedRows(
        HomeRow[][] sources,
        int? fewestToShow = null,
        HashSet<int>? groupEnds = null)
    {
        IReadOnlyList<HomeRow> placed = [];
        IReadOnlyList<HomeRowPlacement.CandidateRow> candidates = [];
        for (var index = 0; index < sources.Length; index++)
        {
            (placed, candidates) = HomeRowPlacement.Placing(
                sources[index],
                placed,
                candidates,
                _ranking,
                fewestToShow,
                endsGroup: groupEnds?.Contains(index) ?? index == sources.Length - 1);
        }

        return (placed, candidates.Select(candidate => candidate.Row.Id).ToList());
    }

    private (List<string> Placed, List<string> Candidates) Placed(HomeRow[][] sources, HashSet<int>? groupEnds = null)
    {
        var home = PlacedRows(sources, groupEnds: groupEnds);
        return (home.Placed.Select(row => row.Id).ToList(), home.Candidates);
    }
}
