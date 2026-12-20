using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>Home keeping four rows between its special sections, the Top 10s and the collections' rows
/// (<see cref="HomeRowPlacement.Placing"/>). The app's own cases (<c>HomeSpecialSectionsTests</c>), every one, so the
/// two place alike.</summary>
public sealed class HomeSpecialSectionsTests
{
    [Fact]
    public void KeepsFourRowsBetweenSpecialSections()
    {
        // In the order Home's sources give them, with two libraries.
        var home = Placed([
            [Row("continue")],
            [Row("tailored")],
            [Row("top-movies", HomeRowKind.TopMovies)],
            [Row("because-1"), Row("because-2"), Row("because-3"), Row("because-4")],
            [Row("collection-1", HomeRowKind.Collection)],
            [Row("latest-movies")],
            [Row("top-shows", HomeRowKind.TopShows)],
            [Row("collection-2", HomeRowKind.Collection)],
            [Row("latest-shows")],
            [Row("favorites")],
            [Row("science-fiction-movies")],
            [Row("because-5"), Row("because-6")],
        ]);

        // The first collection comes four rows after the Top 10 Movies, the Top 10 Shows waits for three rows more,
        // and the second collection, with too few rows left to come after it, doesn't go in.
        Assert.Equal(
            [
                "continue", "tailored", "top-movies", "because-1", "because-2", "because-3", "because-4", "collection-1",
                "latest-movies", "latest-shows", "favorites", "science-fiction-movies", "top-shows", "because-5", "because-6",
            ],
            home.Placed);
        Assert.Equal(["collection-2"], home.Waiting);
    }

    [Fact]
    public void PlacesASpecialSectionAtOnceWithNoneBeforeIt()
    {
        var home = Placed([[Row("top-movies", HomeRowKind.TopMovies)], [Row("latest-movies")]]);

        Assert.Equal(["top-movies", "latest-movies"], home.Placed);
    }

    [Fact]
    public void HoldsASpecialSectionUntilFourRowsHaveComeAfterTheLast()
    {
        // With nothing between the two Top 10s, as when the server has no recommendations and one library.
        var home = Placed([
            [Row("top-movies", HomeRowKind.TopMovies)],
            [Row("collection-1", HomeRowKind.Collection)],
            [Row("latest-movies")],
            [Row("top-shows", HomeRowKind.TopShows)],
        ]);

        Assert.Equal(["top-movies", "latest-movies"], home.Placed);
        Assert.Equal(["collection-1", "top-shows"], home.Waiting);

        // Three rows more let the first in; the second waits for four after it.
        var later = Placed([
            [Row("top-movies", HomeRowKind.TopMovies)],
            [Row("collection-1", HomeRowKind.Collection)],
            [Row("latest-movies")],
            [Row("top-shows", HomeRowKind.TopShows)],
            [Row("favorites"), Row("science-fiction-movies"), Row("drama-shows")],
        ]);
        Assert.Equal(["top-movies", "latest-movies", "favorites", "science-fiction-movies", "drama-shows", "collection-1"], later.Placed);
        Assert.Equal(["top-shows"], later.Waiting);
    }

    [Fact]
    public void CarriesASpecialSectionThatCantKeepItsDistanceOverToTheNextGroup()
    {
        HomeRow[][] sources =
        [
            [Row("top-movies", HomeRowKind.TopMovies)],
            [Row("collection-1", HomeRowKind.Collection)],
            [Row("latest-movies")],
            [Row("favorites")],
            [Row("science-fiction-movies")],
            [Row("drama-shows")],
            [Row("because-1")],
        ];

        // The first group, the first three, has room for one special section only; the collection goes in the next,
        // once four rows are between it and the Top 10.
        var home = Placed(sources, groupEnds: [2, 6]);
        Assert.Equal(
            ["top-movies", "latest-movies", "favorites", "science-fiction-movies", "drama-shows", "collection-1", "because-1"],
            home.Placed);
        Assert.Empty(home.Waiting);

        // While the next is gathering, it waits.
        Assert.Equal(["collection-1", "favorites"], Placed(sources[..4], groupEnds: [2]).Waiting);
    }

    [Fact]
    public void NoTwoSpecialSectionsAreWithinFourRowsOfEachOther()
    {
        // Specials and other rows mixed every which way, one source at a time.
        HomeRowKind[] kinds =
        [
            HomeRowKind.TopMovies, HomeRowKind.Latest, HomeRowKind.Collection, HomeRowKind.Collection, HomeRowKind.Latest,
            HomeRowKind.TopMovies, HomeRowKind.Latest, HomeRowKind.Latest, HomeRowKind.Latest, HomeRowKind.Collection,
            HomeRowKind.Latest, HomeRowKind.Latest, HomeRowKind.Latest,
        ];
        var rows = kinds.Select((kind, index) => Row($"{index}", kind)).ToList();
        var home = Placed([.. rows.Select(row => new[] { row })]);
        var special = rows.Where(row => row.IsSpecialSection).Select(row => row.Id).ToHashSet();

        var positions = home.Placed.Select((id, index) => (id, index)).Where(placed => special.Contains(placed.id)).Select(placed => placed.index).ToList();
        foreach (var (earlier, later) in positions.Zip(positions.Skip(1)))
        {
            Assert.True(later - earlier > HomeRowPlacement.SpecialSectionSpacing);
        }

        // Every row shows once, but the special sections that can't keep their distance.
        Assert.Equal(kinds.Length, home.Placed.Count + home.Waiting.Count);
    }

    /// <summary>A row with nothing in it, of posters unless it's a special section's: Continue Watching among them,
    /// for which the model has no kind of its own, and which any kind but a special section's stands in for.</summary>
    private static HomeRow Row(string id, HomeRowKind kind = HomeRowKind.Latest) => new() { Id = id, Kind = kind };

    /// <summary>Each source's rows placed in turn, as Home adds them while they load, knowing nothing of the profile: a
    /// group ending with each of <paramref name="groupEnds"/>, else with the last source, as every source has
    /// loaded.</summary>
    private static (List<string> Placed, List<string> Waiting) Placed(HomeRow[][] sources, HashSet<int>? groupEnds = null)
    {
        IReadOnlyList<HomeRow> placed = [];
        IReadOnlyList<HomeRowPlacement.CandidateRow> candidates = [];
        for (var index = 0; index < sources.Length; index++)
        {
            (placed, candidates) = HomeRowPlacement.Placing(
                sources[index],
                placed,
                candidates,
                new HomeRowRanking(DateTimeOffset.UnixEpoch),
                endsGroup: groupEnds?.Contains(index) ?? index == sources.Length - 1);
        }

        return (placed.Select(row => row.Id).ToList(), candidates.Select(candidate => candidate.Row.Id).ToList());
    }
}
