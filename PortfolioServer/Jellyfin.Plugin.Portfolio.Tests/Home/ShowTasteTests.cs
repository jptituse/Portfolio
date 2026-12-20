using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>The genres a profile watches shows in most, from the episodes they've played, with fixed shows: the app's
/// own cases (<c>ShowTasteTests</c>, every one of them here, with the same shows and what they expect), so the two
/// weigh alike.</summary>
public sealed class ShowTasteTests
{
    /// <summary>When the most recent of the episodes below was played.</summary>
    private static readonly DateTimeOffset LastNight = DateTimeOffset.FromUnixTimeSeconds(1_780_000_000);

    private static readonly TasteGenre Drama = new("drama", "Drama");
    private static readonly TasteGenre Comedy = new("comedy", "Comedy");
    private static readonly TasteGenre Crime = new("crime", "Crime");
    private static readonly TasteGenre SciFi = new("sci-fi", "Sci-Fi & Fantasy");

    [Fact]
    public void LeadsWithTheGenresOfTheShowsWatchedMost()
    {
        var taste = new ShowTaste(
            [.. Episodes("the-bear", count: 8), .. Episodes("abbott", count: 1)],
            Genres(("the-bear", [Drama, Comedy]), ("abbott", [Comedy])));

        // Comedy is in both; Drama in the one watched most.
        Assert.Equal([Comedy, Drama], taste.LeadingGenres(3));
    }

    [Fact]
    public void CountsAShowWatchedLongAgoForLess()
    {
        var taste = new ShowTaste(
            [.. Episodes("severance", count: 4), .. Episodes("the-wire", count: 4, daysBefore: 365)],
            Genres(("severance", [SciFi]), ("the-wire", [Crime])));

        Assert.Equal([SciFi, Crime], taste.LeadingGenres(2));
    }

    [Fact]
    public void CountsAShowWithMoreEpisodesWatchedForMore()
    {
        var taste = new ShowTaste(
            [.. Episodes("abbott", count: 1), .. Episodes("the-wire", count: 10, daysBefore: 1)],
            Genres(("abbott", [Comedy]), ("the-wire", [Crime])));

        // A day older, but ten episodes against one.
        Assert.Equal([Crime], taste.LeadingGenres(1));
    }

    [Fact]
    public void GoesByTheShowsOwnGenresWithTheServersIdentifiers()
    {
        var taste = new ShowTaste(Episodes("severance"), Genres(("severance", [SciFi, Drama])));

        Assert.True(taste.LeadingGenres(5).ToHashSet().SetEquals([SciFi, Drama]));
        Assert.All(taste.LeadingGenres(5), genre => Assert.Contains(genre.Id, new[] { "sci-fi", "drama" }));
    }

    [Fact]
    public void KnowsNothingWithoutEpisodesOfShowsWithGenres()
    {
        var withoutShow = new TasteEpisode(ShowId: null, LastNight);

        Assert.True(new ShowTaste([], Genres()).IsEmpty);
        Assert.True(new ShowTaste([withoutShow], Genres()).IsEmpty);
        Assert.True(new ShowTaste(Episodes("severance"), Genres(("severance", []))).IsEmpty);
        Assert.Empty(new ShowTaste(Episodes("severance"), Genres()).LeadingGenres(3));
    }

    [Fact]
    public void GivesEachGenreWatchedItsAffinityByNameTheStrongestOne()
    {
        var taste = new ShowTaste(
            [.. Episodes("the-bear", count: 3), .. Episodes("abbott", count: 3)],
            Genres(("the-bear", [Drama, Comedy]), ("abbott", [Comedy])));

        // Comedy is in both shows, watched as much; Drama in one.
        Assert.Equal(new Dictionary<string, double> { ["Comedy"] = 1, ["Drama"] = 0.5 }, taste.GenreAffinities);
        Assert.Empty(new ShowTaste([], Genres()).GenreAffinities);
    }

    /// <summary><paramref name="count"/> episodes of <paramref name="show"/>, the last played
    /// <paramref name="daysBefore"/> last night, each a day before the next.</summary>
    private static TasteEpisode[] Episodes(string show, int count = 1, double daysBefore = 0) =>
        [.. Enumerable.Range(0, count).Select(index => new TasteEpisode(show, LastNight.AddSeconds(-(daysBefore + index) * 24 * 60 * 60)))];

    /// <summary>Each show's genres, by the show's identifier.</summary>
    private static Dictionary<string, IReadOnlyList<TasteGenre>> Genres(params (string Show, TasteGenre[] Genres)[] shows) =>
        shows.ToDictionary(show => show.Show, show => (IReadOnlyList<TasteGenre>)show.Genres);
}
