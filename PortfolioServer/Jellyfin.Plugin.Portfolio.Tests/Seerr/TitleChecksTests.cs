using System.Net;
using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Api;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

public sealed class TitleChecksTests : IDisposable
{
    private static readonly TitleKey Arrival = new(TitleKind.Movie, 329865);
    private static readonly TitleKey Dune = new(TitleKind.Movie, 438631);
    private static readonly TitleKey Severance = new(TitleKind.Show, 95396);

    private readonly FakeSeerr _seerr = new();
    private readonly ManualTime _time = new();
    private SeerrSettings? _settings = new(new Uri("http://seerr.local:5055"), FakeSeerr.ApiKey, ImportsUsers: false);

    public void Dispose() => _seerr.Dispose();

    private SeerrConnection Connection() => new(_seerr, _time, NullLogger<SeerrConnection>.Instance, () => _settings);

    private TitleChecks Checks(TimeSpan? wait = null) =>
        new(Connection(), _time, NullLogger<TitleChecks>.Instance) { WaitLimit = wait ?? TitleChecks.Wait };

    /// <summary>A movie's details, as Seerr answers <c>/movie/{id}</c>, from what a test gives.</summary>
    private void Movie(
        TitleKey movie,
        string title = "Arrival",
        string? originalTitle = null,
        string? overview = "A linguist works with the military to communicate with aliens.",
        string[]? keywords = null,
        bool adult = false,
        double voteAverage = 7.6,
        int voteCount = 18_000,
        string? releaseDate = "2016-11-10",
        (int Type, string Date)[]? releases = null)
    {
        var details = new
        {
            id = movie.TmdbId,
            adult,
            title,
            originalTitle = originalTitle ?? title,
            overview,
            voteAverage,
            voteCount,
            releaseDate,
            keywords = (keywords ?? []).Select((name, index) => new { id = index + 1, name }),
            releases = new
            {
                results = new[]
                {
                    new { iso_3166_1 = "US", release_dates = (releases ?? []).Select(release => new { type = release.Type, release_date = release.Date }) },
                },
            },
            mediaInfo = new { status = 5, requests = new[] { new { id = 1 } } },
        };
        _seerr.Answers[$"GET movie/{movie.TmdbId}"] = (HttpStatusCode.OK, JsonSerializer.Serialize(details));
    }

    /// <summary>A show's details, as Seerr answers <c>/tv/{id}</c>.</summary>
    private void Show(TitleKey show, string name, string? overview, string[]? keywords = null, int voteCount = 10)
    {
        var details = new
        {
            id = show.TmdbId,
            name,
            originalName = name,
            overview,
            voteAverage = 7.0,
            voteCount,
            firstAirDate = "2022-02-17",
            keywords = (keywords ?? []).Select((keyword, index) => new { id = index + 1, name = keyword }),
        };
        _seerr.Answers[$"GET tv/{show.TmdbId}"] = (HttpStatusCode.OK, JsonSerializer.Serialize(details));
    }

    private int Lookups(TitleKey title) =>
        _seerr.Requests.Count(request => request.PathAndQuery == $"/api/v1/{(title.Kind == TitleKind.Movie ? "movie" : "tv")}/{title.TmdbId}");

    [Fact]
    public async Task SaysAMovieWithNothingAdultAboutItIsntAdultContent()
    {
        Movie(Arrival);

        var check = Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None));

        Assert.Equal(new TitleCheck("Movie", Arrival.TmdbId, IsAdultContent: false, IsOutAtHome: true, HomeReleaseDate: null), check);
    }

    [Fact]
    public async Task ReadsTmdbsKeywordsForIt()
    {
        Movie(Arrival, title: "Night Games", overview: "A woman.", keywords: ["time travel", "erotic movie"], voteCount: 40);

        var check = Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None));

        Assert.True(check.IsAdultContent);
    }

    [Fact]
    public async Task ReadsItsWordsAndItsOriginalTitle()
    {
        Movie(Arrival, title: "Hong Kong porno guide", overview: null, voteCount: 3);
        Movie(Dune, title: "Pleasure Campus", originalTitle: "快楽学園　淫らな遊び", overview: null, voteCount: 3);

        var checks = await Checks().CheckAsync([Arrival, Dune], CancellationToken.None);

        Assert.All(checks, check => Assert.True(check.IsAdultContent));
    }

    [Fact]
    public async Task TrustsATitleRatedWellByManyWhateverItsWordsSay()
    {
        Movie(Arrival, title: "The Thomas Crown Affair", overview: "A billionaire steals a painting.", keywords: ["erotic thriller"], voteAverage: 6.8, voteCount: 1_900);
        Movie(Dune, title: "The Thomas Crown Affair", overview: "A billionaire steals a painting.", voteAverage: 6.8, voteCount: 400);

        var checks = await Checks().CheckAsync([Arrival, Dune], CancellationToken.None);

        Assert.False(checks[0].IsAdultContent);
        Assert.True(checks[1].IsAdultContent);
    }

    [Fact]
    public async Task TakesWhatTmdbMarksAdultForAdultContentHoweverItsRated()
    {
        Movie(Arrival, adult: true, voteCount: 50_000);

        Assert.True(Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None)).IsAdultContent);
    }

    [Fact]
    public async Task ReadsAShowsWordsAndKeywordsButSaysNothingOfItBeingOutAtHome()
    {
        Show(Severance, "Severance", "Mark leads a team of office workers.");
        var hentai = new TitleKey(TitleKind.Show, 1);
        Show(hentai, "Night Club", "A story.", keywords: ["hentai"]);

        var checks = await Checks().CheckAsync([Severance, hentai], CancellationToken.None);

        Assert.Equal(new TitleCheck("Show", Severance.TmdbId, IsAdultContent: false, IsOutAtHome: null, HomeReleaseDate: null), checks[0]);
        Assert.True(checks[1].IsAdultContent);
    }

    [Fact]
    public async Task SaysAMovieOutMoreThanSixMonthsAgoIsOutAtHome()
    {
        Movie(Arrival, releaseDate: "2026-06-12");

        Assert.True(Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None)).IsOutAtHome);
    }

    [Fact]
    public async Task SaysAMovieOutSinceIsOutAtHomeOnlyOnceItsOnDigitalOrDisc()
    {
        // Now is December 13, 2026.
        Movie(Arrival, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z"), (4, "2026-12-01T00:00:00.000Z"), (5, "2027-01-20T00:00:00.000Z")]);
        Movie(Dune, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z"), (4, "2026-12-20T00:00:00.000Z")]);

        var checks = await Checks().CheckAsync([Arrival, Dune], CancellationToken.None);

        Assert.True(checks[0].IsOutAtHome);
        Assert.Equal(new DateTimeOffset(2026, 12, 1, 0, 0, 0, TimeSpan.Zero), checks[0].HomeReleaseDate);
        Assert.False(checks[1].IsOutAtHome);
        Assert.Equal(new DateTimeOffset(2026, 12, 20, 0, 0, 0, TimeSpan.Zero), checks[1].HomeReleaseDate);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("2027-03-01")]
    public async Task SaysAMovieWithNoReleaseOrOneStillToComeIsntOutAtHome(string? releaseDate)
    {
        Movie(Arrival, releaseDate: releaseDate, releases: [(4, "2026-01-01T00:00:00.000Z")]);

        Assert.False(Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None)).IsOutAtHome);
    }

    [Fact]
    public async Task LooksATitleUpOnceForEveryone()
    {
        Movie(Arrival);
        var checks = Checks();

        await checks.CheckAsync([Arrival, Arrival], CancellationToken.None);
        await checks.CheckAsync([Arrival], CancellationToken.None);
        _time.Advance(TitleChecks.FactsLifetime - TimeSpan.FromMinutes(1));
        await checks.CheckAsync([Arrival], CancellationToken.None);

        Assert.Equal(1, Lookups(Arrival));
    }

    [Fact]
    public async Task LooksATitleUpAgainOnceWhatsKeptIsOld()
    {
        Movie(Arrival);
        var checks = Checks();
        await checks.CheckAsync([Arrival], CancellationToken.None);

        _time.Advance(TitleChecks.FactsLifetime);
        await checks.CheckAsync([Arrival], CancellationToken.None);

        Assert.Equal(2, Lookups(Arrival));
    }

    [Fact]
    public async Task LooksAMovieNotOutAtHomeYetUpAgainEveryDay()
    {
        Movie(Arrival, releaseDate: "2026-11-01");
        var checks = Checks();
        Assert.False(Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None)).IsOutAtHome);

        Movie(Arrival, releaseDate: "2026-11-01", releases: [(4, "2026-12-13T00:00:00.000Z")]);
        _time.Advance(TitleChecks.NotOutLifetime);
        var check = Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None));

        Assert.True(check.IsOutAtHome);
        Assert.Equal(2, Lookups(Arrival));
    }

    [Fact]
    public async Task SaysNothingOfATitleSeerrCantDescribeAndAsksAgainLater()
    {
        _seerr.Answers[$"GET movie/{Arrival.TmdbId}"] = (HttpStatusCode.InternalServerError, """{"message":"Unable to retrieve movie."}""");
        var checks = Checks();

        var check = Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None));
        await checks.CheckAsync([Arrival], CancellationToken.None);

        Assert.Equal(new TitleCheck("Movie", Arrival.TmdbId, null, null, null), check);
        Assert.Equal(1, Lookups(Arrival));

        Movie(Arrival);
        _time.Advance(TitleChecks.FailureLifetime);
        Assert.False(Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None)).IsAdultContent);
    }

    [Fact]
    public async Task SaysNothingWhileSeerrCantBeReached()
    {
        _seerr.IsReachable = false;

        var check = Assert.Single(await Checks().CheckAsync([Arrival], CancellationToken.None));

        Assert.Null(check.IsAdultContent);
        Assert.Null(check.IsOutAtHome);
    }

    [Fact]
    public async Task WaitsNoLongerThanItsLimitAndGoesOnLookingUp()
    {
        Movie(Arrival);
        var held = new TaskCompletionSource();
        _seerr.Holding = held.Task;
        var checks = Checks(wait: TimeSpan.FromMilliseconds(100));

        var first = Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None));
        held.SetResult();
        TitleCheck again = first;
        for (var tries = 0; tries < 100 && again.IsAdultContent is null; tries++)
        {
            await Task.Delay(10);
            again = Assert.Single(await checks.CheckAsync([Arrival], CancellationToken.None));
        }

        Assert.Null(first.IsAdultContent);
        Assert.False(again.IsAdultContent);
        Assert.Equal(1, Lookups(Arrival));
    }

    [Fact]
    public async Task LooksUpAFewAtOnceWithTheApiKeyAlone()
    {
        var titles = Enumerable.Range(1, 30).Select(id => new TitleKey(TitleKind.Movie, id)).ToList();
        foreach (var title in titles)
        {
            Movie(title);
        }

        var held = new TaskCompletionSource();
        _seerr.Holding = held.Task;
        var checking = Checks().CheckAsync(titles, CancellationToken.None);
        await Task.Delay(100);
        held.SetResult();
        var checks = await checking;

        Assert.All(checks, check => Assert.False(check.IsAdultContent));
        Assert.Equal(TitleChecks.LookupWidth, _seerr.MostAtOnce);
        Assert.All(_seerr.Requests, request => Assert.False(request.Headers.ContainsKey("X-API-User")));
    }

    [Fact]
    public async Task AnswersAnAppsAskInItsOrder()
    {
        Movie(Arrival);
        Show(Severance, "Severance", "Office workers.");

        var answer = await Controller().Check(Request(("Show", Severance.TmdbId), ("movie", Arrival.TmdbId)), CancellationToken.None);

        var titles = Assert.IsType<TitleChecksAnswer>(answer.Value).Titles;
        Assert.Equal(["Show", "Movie"], titles.Select(title => title.Kind));
        Assert.Equal([Severance.TmdbId, Arrival.TmdbId], titles.Select(title => title.TmdbId));
    }

    [Theory]
    [InlineData("Person", 1)]
    [InlineData("Movie", 0)]
    [InlineData(null, 1)]
    public async Task TurnsAwayWhatIsntAMovieOrAShowOnTmdb(string? kind, int id)
    {
        var answer = await Controller().Check(Request((kind, id)), CancellationToken.None);

        Assert.IsType<BadRequestResult>(answer.Result);
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task TurnsAwayAnAskOfTooMany()
    {
        var titles = Enumerable.Range(1, SeerrController.MaximumChecks + 1).Select(id => ((string?)"Movie", id)).ToArray();

        var answer = await Controller().Check(Request(titles), CancellationToken.None);

        Assert.IsType<BadRequestResult>(answer.Result);
    }

    [Fact]
    public async Task AnswersNotFoundWithoutASeerr()
    {
        _settings = null;

        var answer = await Controller().Check(Request(("Movie", Arrival.TmdbId)), CancellationToken.None);

        Assert.IsType<NotFoundResult>(answer.Result);
    }

    [Fact]
    public void SaysItChecksTitlesOnceSeerrIsSetUp()
    {
        Assert.Contains("TitleChecks", PortfolioController.Features(streamsTrailers: false, hasSeerr: true));
        Assert.DoesNotContain("TitleChecks", PortfolioController.Features(streamsTrailers: true, hasSeerr: false));
    }

    private SeerrController Controller()
    {
        var connection = Connection();
        return new SeerrController(connection, new TitleChecks(connection, _time, NullLogger<TitleChecks>.Instance), new SignedIn());
    }

    private static TitleChecksRequest Request(params (string? Kind, int TmdbId)[] titles) => new()
    {
        Titles = [.. titles.Select(title => new TitleCheckRequest { Kind = title.Kind, TmdbId = title.TmdbId })],
    };
}
