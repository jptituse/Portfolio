using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Tests.Home;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Jellyfin.Plugin.Portfolio.Web;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Web;

public class WebHomeTests
{
    // MARK: Sections

    [Theory]
    [InlineData(1, "PortfolioHomeRow01")]
    [InlineData(20, "PortfolioHomeRow20")]
    public void NamesEachRowsSectionByItsPlace(int slot, string id)
    {
        Assert.Equal(id, WebHome.SectionId(slot));
        Assert.Equal(slot, WebHome.SlotOf(id));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("PortfolioHomeRow")]
    [InlineData("PortfolioHomeRow00")]
    [InlineData("PortfolioHomeRow21")]
    [InlineData("PortfolioHomeRow1")]
    [InlineData("PortfolioHomeRow001")]
    [InlineData("PortfolioHomeRow-1")]
    [InlineData("ContinueWatching")]
    public void KnowsNoOtherSectionAsOneOfItsRows(string? id)
    {
        Assert.Null(WebHome.SlotOf(id));
    }

    // MARK: Titles

    public static TheoryData<HomeRowKind, string?, HomeRowReason?, string?> RowTitles() => new()
    {
        { HomeRowKind.TailoredForYou, null, null, "We Think You'll Love These" },
        { HomeRowKind.TopMovies, null, null, "Top 10 Movies Today" },
        { HomeRowKind.TopShows, null, null, "Top 10 Shows Today" },
        { HomeRowKind.Recommendation, "Arrival", HomeRowReason.Watched, "Because You Watched Arrival" },
        { HomeRowKind.Recommendation, "Dune", HomeRowReason.Liked, "Because You Liked Dune" },
        { HomeRowKind.Person, "Denis Villeneuve", HomeRowReason.DirectedBy, "Directed by Denis Villeneuve" },
        { HomeRowKind.Person, "Amy Adams", HomeRowReason.Starring, "Starring Amy Adams" },
        { HomeRowKind.Recommendation, null, HomeRowReason.Watched, null },
        { HomeRowKind.Recommendation, "Arrival", null, null },
        { HomeRowKind.Latest, "Movies", null, "Latest Movies" },
        { HomeRowKind.Favorites, null, null, "Your Favorites" },
        { HomeRowKind.GenreMovies, "Science Fiction", null, "Science Fiction Movies" },
        { HomeRowKind.GenreShows, "Drama", null, "Drama Shows" },
        { HomeRowKind.PopularMoviesToRequest, null, null, "Popular Movies to Request" },
        { HomeRowKind.PopularShowsToRequest, null, null, "Popular Shows to Request" },
        { HomeRowKind.PopularGenreMoviesToRequest, "Science Fiction", null, "Popular Science Fiction Movies to Request" },
        { HomeRowKind.Collection, "The Dark Knight Collection", null, "The Dark Knight Collection" },
    };

    [Theory]
    [MemberData(nameof(RowTitles))]
    public void TitlesEachRowAsTheAppsDo(HomeRowKind kind, string? name, HomeRowReason? reason, string? title)
    {
        Assert.Equal(title, WebHome.Title(new HomeRow { Id = "row", Kind = kind, Name = name, Reason = reason }));
    }

    [Fact]
    public void TitlesTheRowsByPlaceFromOne()
    {
        var titles = WebHome.Titles(
        [
            new HomeRow { Id = "a", Kind = HomeRowKind.Favorites },
            new HomeRow { Id = "b", Kind = HomeRowKind.Latest },
        ]);

        Assert.Equal(new Dictionary<int, string> { [1] = "Your Favorites", [2] = string.Empty }, titles);
    }

    // MARK: Seerr's titles

    [Fact]
    public void GivesTheScriptWhatItDrawsOfAMovie()
    {
        var seerr = JsonSerializer.SerializeToElement(new
        {
            id = 603,
            mediaType = "movie",
            title = "The Matrix",
            releaseDate = "1999-03-31",
            posterPath = "/poster.jpg",
            backdropPath = "/backdrop.jpg",
            overview = "A hacker learns the truth.",
            mediaInfo = new { status = 2 },
        });

        Assert.Equal(
            new WebSeerrTitle("movie", 603, "The Matrix", 1999, "/poster.jpg", "/backdrop.jpg", "A hacker learns the truth.", 2),
            WebHome.SeerrTitle(seerr, isShow: false));
    }

    [Fact]
    public void GivesTheScriptWhatItDrawsOfAShow()
    {
        var seerr = JsonSerializer.SerializeToElement(new { id = 1399, mediaType = "tv", name = "Severance", firstAirDate = "2022-02-18" });

        Assert.Equal(new WebSeerrTitle("tv", 1399, "Severance", 2022, null, null, null, null), WebHome.SeerrTitle(seerr, isShow: true));
    }

    [Fact]
    public void LeavesOutATitleWithoutAnIdOrAName()
    {
        Assert.Null(WebHome.SeerrTitle(JsonSerializer.SerializeToElement(new { title = "No ID" }), isShow: false));
        Assert.Null(WebHome.SeerrTitle(JsonSerializer.SerializeToElement(new { id = 1 }), isShow: false));
        // A show is named by its name, not a title.
        Assert.Null(WebHome.SeerrTitle(JsonSerializer.SerializeToElement(new { id = 1, title = "Severance" }), isShow: true));
    }

    [Fact]
    public void GivesTheScriptOnlyTheRowsWithSeerrsTitlesInThem()
    {
        var arrival = Guid.NewGuid();
        var dune = Guid.NewGuid();
        var answer = WebHome.Answer(
        [
            new HomeRow { Id = "a", Kind = HomeRowKind.Latest, Titles = [new HomeTitle { Id = arrival.ToString() }] },
            new HomeRow
            {
                Id = "b",
                Kind = HomeRowKind.Recommendation,
                Titles = [FakeHomeSeerr.Movie(603, "The Matrix"), new HomeTitle { Id = dune.ToString() }],
            },
        ]);

        var row = Assert.Single(answer.Rows);
        Assert.Equal(2, row.Slot);
        Assert.Equal([null, dune.ToString("N")], row.Titles.Select(title => title.ItemId));
        Assert.Equal("The Matrix", row.Titles[0].Seerr?.Name);
    }

    // MARK: The web client's page

    [Fact]
    public void PutsTheScriptInThePageOnceBeforeTheEndOfItsHead()
    {
        var page = WebHome.WithScript("<html><head><title>Jellyfin</title></head><body></body></html>", "/jellyfin", "1.2.3.4");

        Assert.Equal(
            "<html><head><title>Jellyfin</title><script plugin=\"Portfolio\" defer=\"defer\" src=\"/jellyfin/Portfolio/Web/HomeRows.js?v=1.2.3.4\"></script></head><body></body></html>",
            page);
        Assert.Equal(page, WebHome.WithScript(page, "/jellyfin", "1.2.3.4"));
    }

    [Fact]
    public void LeavesAFileWithoutAHeadAsItIs()
    {
        // The web client's chunk for an item's page, drawn from its own index.html: the script added to its end broke it.
        const string chunk = "\"use strict\";(self.webpackChunk=self.webpackChunk||[]).push([[1234],{5678:e=>{e.exports='<div id=\"itemDetailPage\"></div>'}}]);";

        Assert.Equal(chunk, WebHome.WithScript(chunk, string.Empty, "1"));
        Assert.Equal("<body></body>", WebHome.WithScript("<body></body>", string.Empty, "1"));
    }

    [Theory]
    [InlineData("index.html", true)]
    [InlineData("itemDetails-index-html.6f0c2b1e9a3d4c5b8e7f.chunk.js", false)]
    [InlineData("playback-video-index-html.0a1b2c3d4e5f60718293.chunk.js", false)]
    [InlineData("index.html.map", false)]
    [InlineData("components/index.html", false)]
    [InlineData("index_html", false)]
    public void TellsFileTransformationOfThePageAlone(string path, bool isPage)
    {
        // As File Transformation searches each path under /web/, without its leading slash, for a pattern.
        Assert.Equal(isPage, System.Text.RegularExpressions.Regex.IsMatch(path, WebHome.PagePattern));
    }

    [Fact]
    public void CarriesTheScriptWhereItsServedFrom()
    {
        using var script = typeof(WebHome).Assembly.GetManifestResourceStream($"{typeof(WebHome).Namespace}.homeRows.js");

        Assert.NotNull(script);
        Assert.Contains("PortfolioHomeRow", new StreamReader(script).ReadToEnd(), StringComparison.Ordinal);
    }

    [Theory]
    [InlineData(null, "")]
    [InlineData(" ", "")]
    [InlineData("jellyfin", "/jellyfin")]
    [InlineData("/jellyfin/", "/jellyfin")]
    public void StartsTheScriptsPathWithTheServersOwn(string? baseUrl, string path)
    {
        Assert.Equal(path, WebHome.PathOf(baseUrl));
    }

    // MARK: A row's content

    [Fact]
    public async Task GivesHomeScreenSectionsTheServersItemsOfTheRowAtItsPlace()
    {
        var library = HomeRowsServiceWebTests.MakeLibrary(latestCount: 2);
        using var rows = Service(library);
        var user = Guid.NewGuid();
        await rows.StartWebVisitAsync(WebHome.Key(user, true, true), null, WebHome.SlotCount, CancellationToken.None);

        var second = WebHome.Results(rows, new WebHomeSettings(true, true), user, "2", NullLogger.Instance);

        Assert.Equal(["Movie 2"], second.Items.Select(item => item.Name));
        Assert.Empty(WebHome.Results(rows, new WebHomeSettings(true, true), user, "3", NullLogger.Instance).Items);
    }

    [Theory]
    [InlineData(false, "1")]
    [InlineData(true, null)]
    [InlineData(true, "0")]
    [InlineData(true, "21")]
    [InlineData(true, "one")]
    public void GivesNothingWhileTheRowsArentShownOrForAnotherSection(bool isOn, string? additionalData)
    {
        using var rows = Service(HomeRowsServiceWebTests.MakeLibrary(latestCount: 1));

        Assert.Empty(WebHome.Results(rows, new WebHomeSettings(isOn, true), Guid.NewGuid(), additionalData, NullLogger.Instance).Items);
        Assert.Empty(WebHome.Results(null, new WebHomeSettings(true, true), Guid.NewGuid(), "1", NullLogger.Instance).Items);
    }

    private static HomeRowsService Service(FakeHomeLibrary library) =>
        new(library, new FakeHomeSeerr(), (_, _) => Task.FromResult<int?>(7), () => true, new ManualTime(), NullLogger<HomeRowsService>.Instance);
}
