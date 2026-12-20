using System.Net;
using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

public sealed class HomeSeerrTests : IDisposable
{
    private const int Account = 4;
    private const string TrendingMovies = "discover/trending?page=1&mediaType=movie";
    private const string TrendingShows = "discover/trending?page=1&mediaType=tv";
    private const string PopularMovies = "discover/movies?page=1&sortBy=popularity.desc";
    private const string PopularShows = "discover/tv?page=1&sortBy=popularity.desc";

    private static readonly Guid OnServer = Guid.Parse("8f0c5e1a-3c4b-4d2e-9a1f-6b7c8d9e0f12");
    private static readonly Guid AlsoOnServer = Guid.Parse("1a2b3c4d-5e6f-4a0b-8c9d-0e1f2a3b4c5d");

    private readonly FakeSeerr _seerr = new();

    // Now is December 13, 2026, 04:00 UTC.
    private readonly ManualTime _time = new();
    private readonly HomeSeerr _home;
    private SeerrSettings? _settings = new(new Uri("http://seerr.local:5055"), FakeSeerr.ApiKey, ImportsUsers: false);

    public HomeSeerrTests()
    {
        var connection = new SeerrConnection(_seerr, _time, NullLogger<SeerrConnection>.Instance, () => _settings);
        _home = new HomeSeerr(connection, new TitleChecks(connection, _time, NullLogger<TitleChecks>.Instance), _time, NullLogger<HomeSeerr>.Instance);
        Answer("genres/movie", Genres((878, "Science Fiction"), (18, "Drama"), (35, "Comedy")));
        Answer("genres/tv", Genres((10765, "Sci-Fi & Fantasy"), (18, "Drama")));
    }

    public void Dispose() => _seerr.Dispose();

    // Top 10s

    [Fact]
    public async Task TopMoviesAreTodaysTrendingInSeerrsOrderWithTheServersOwnInTheirPlace()
    {
        var first = Movie(101, genres: [878, 18, 12]);
        Answer(TrendingMovies, Page(1, 1, first, Movie(102), Movie(103)));

        var top = await _home.TopMoviesAsync(Context(movies: new() { [102] = OnServer }), 10, CancellationToken.None);

        Assert.NotNull(top);
        Assert.Equal(["seerr-movie-101", OnServer.ToString("N"), "seerr-movie-103"], top.Select(title => title.Id));
        var seerrs = top[0];
        Assert.False(seerrs.IsOnServer);
        Assert.False(seerrs.IsShow);
        Assert.Equal(101, seerrs.TmdbId);
        Assert.Equal(["Science Fiction", "Drama"], seerrs.Genres);
        Assert.Equal(JsonSerializer.Serialize(first), seerrs.Seerr!.Value.GetRawText());
        Assert.True(top[1].IsOnServer);
        Assert.False(top[1].IsShow);
        Assert.Null(top[1].ShowId);
        Assert.Null(top[1].TmdbId);
        Assert.Null(top[1].Seerr);
        Assert.Empty(top[1].Genres);
    }

    [Fact]
    public async Task AsksSeerrAsThePersonsAccount()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(101)));

        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(1, Asked(TrendingMovies));
        Assert.Equal(1, Asked("genres/movie"));
        Assert.All(_seerr.Requests, request => Assert.Equal("4", request.Headers["X-API-User"]));
    }

    [Fact]
    public async Task TopMoviesPassOverWhatSeerrWouldntOffer()
    {
        Answer(TrendingMovies, Page(
            1,
            1,
            Movie(201, status: 5),
            Movie(202, status: 4),
            Movie(203, status: 6),
            Movie(204, adult: true),
            Movie(205, poster: null),
            Movie(206, poster: string.Empty),
            Movie(207, status: 2),
            Movie(208, status: 5)));

        var top = await _home.TopMoviesAsync(Context(movies: new() { [208] = OnServer }), 10, CancellationToken.None);

        Assert.Equal(["seerr-movie-207", OnServer.ToString("N")], top!.Select(title => title.Id));
    }

    [Fact]
    public async Task TopMoviesPassOverMoviesNotOutAtHome()
    {
        Answer(TrendingMovies, Page(
            1,
            1,
            Movie(301, releaseDate: null),
            Movie(302, releaseDate: string.Empty),
            Movie(303, releaseDate: "2027-03-01"),
            Movie(304, releaseDate: "2026-10-01"),
            Movie(305, releaseDate: "2026-10-01"),
            Movie(306, releaseDate: "2026-10-01"),
            Movie(307, releaseDate: "2016-11-10")));
        Details(304, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z")]);
        Details(305, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z"), (4, "2026-12-01T00:00:00.000Z")]);
        Details(306, releaseDate: "2026-10-01", releases: [(4, "2026-12-20T00:00:00.000Z")]);

        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(["seerr-movie-305", "seerr-movie-307"], top!.Select(title => title.Id));
        Assert.Equal(0, Asked("movie/301") + Asked("movie/302") + Asked("movie/303") + Asked("movie/307"));
    }

    [Fact]
    public async Task TopMoviesReadOnThroughPagesUntilTheyHaveEnough()
    {
        Answer(TrendingMovies, Page(1, 10, Movie(501), Movie(502, status: 5)));
        Answer(Trending("movie", 2), Page(2, 10, Movie(503), Movie(501)));
        Answer(Trending("movie", 3), Page(3, 10, Movie(504), Movie(505)));

        var top = await _home.TopMoviesAsync(Context(), 3, CancellationToken.None);

        Assert.Equal(["seerr-movie-501", "seerr-movie-503", "seerr-movie-504"], top!.Select(title => title.Id));
        Assert.Equal(0, Asked(Trending("movie", 4)));
    }

    [Fact]
    public async Task TopMoviesReadNoMoreThanFourPagesPastTheFirst()
    {
        for (var page = 1; page <= 6; page++)
        {
            Answer(Trending("movie", page), Page(page, 10, Movie(510 + page)));
        }

        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(5, top!.Count);
        Assert.Equal(0, Asked(Trending("movie", 6)));
    }

    [Fact]
    public async Task TopMoviesReadNoFurtherThanSeerrsLastPage()
    {
        Answer(TrendingMovies, Page(1, 2, Movie(521)));
        Answer(Trending("movie", 2), Page(2, 2, Movie(522)));

        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(2, top!.Count);
        Assert.Equal(0, Asked(Trending("movie", 3)));
    }

    [Fact]
    public async Task TopMoviesKeepOnlyMoviesFromAnOlderSeerrsMixedList()
    {
        Answer(TrendingMovies, Page(1, 1, Show(401), new { id = 402, mediaType = "person", name = "Amy Adams" }, Movie(403), new { id = 404 }));
        Answer(TrendingShows, Page(1, 1, Movie(405), Show(406)));

        var movies = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        var shows = await _home.TopShowsAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(["seerr-movie-403"], movies!.Select(title => title.Id));
        Assert.Equal(["seerr-tv-406"], shows!.Select(title => title.Id));
    }

    [Fact]
    public async Task TopMoviesLeaveOutAdultContentOnlyWhileItsHidden()
    {
        Answer(TrendingMovies, Page(
            1,
            1,
            Movie(601, title: "Hong Kong porno guide"),
            Movie(602, title: "Night Games"),
            Movie(603, title: "The Thomas Crown Affair", voteAverage: 6.8, voteCount: 1_900),
            Movie(604, title: "Arrival"),
            Movie(605, title: "Porno Graffitti Live")));
        Details(602, title: "Night Games", keywords: ["erotic movie"]);
        Details(604, title: "Arrival");

        var hidden = await _home.TopMoviesAsync(Context(hidesAdultContent: true, movies: new() { [605] = OnServer }), 10, CancellationToken.None);
        var shown = await _home.TopMoviesAsync(Context(movies: new() { [605] = OnServer }), 10, CancellationToken.None);

        Assert.Equal(["seerr-movie-603", "seerr-movie-604", OnServer.ToString("N")], hidden!.Select(title => title.Id));
        Assert.Equal(["seerr-movie-601", "seerr-movie-602", "seerr-movie-603", "seerr-movie-604", OnServer.ToString("N")], shown!.Select(title => title.Id));

        // Neither one whose own words say so, nor one rated well by many, is looked up.
        Assert.Equal(0, Asked("movie/601") + Asked("movie/603"));
    }

    [Fact]
    public async Task TopMoviesLeaveOutWhatTheChecksCouldntSayOfWhileAdultContentIsHidden()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(701)));

        var hidden = await _home.TopMoviesAsync(Context(hidesAdultContent: true), 10, CancellationToken.None);
        var shown = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Empty(hidden!);
        Assert.Equal(["seerr-movie-701"], shown!.Select(title => title.Id));
    }

    [Fact]
    public async Task TopShowsAreTodaysTrendingShowsWithTheServersOwnByTheirShowIds()
    {
        Answer(TrendingShows, Page(
            1,
            1,
            Show(801),
            Show(802, genres: [10765, 18]),
            Show(803, firstAirDate: "2027-05-01"),
            Show(804, firstAirDate: null),
            Show(805, status: 4),
            Show(806, status: 5),
            Show(807, status: 6),
            Show(808, poster: null)));

        var top = await _home.TopShowsAsync(Context(movies: new() { [802] = AlsoOnServer }, shows: new() { [801] = OnServer }), 10, CancellationToken.None);

        Assert.Equal([OnServer.ToString("N"), "seerr-tv-802", "seerr-tv-805"], top!.Select(title => title.Id));
        Assert.True(top![1].IsShow);
        Assert.False(top[1].IsOnServer);
        Assert.Equal(802, top[1].TmdbId);
        Assert.Equal(["Sci-Fi & Fantasy", "Drama"], top[1].Genres);
        Assert.Equal(1, Asked("genres/tv"));
        Assert.Equal(0, Asked("genres/movie"));
    }

    [Fact]
    public async Task TopShowsLeaveOutAdultContentByTheirWordsAndTheChecks()
    {
        Answer(TrendingShows, Page(1, 1, Show(901, name: "Erotic Tales"), Show(902, name: "Night Club"), Show(903, name: "Severance")));
        ShowDetails(902, "Night Club", keywords: ["hentai"]);
        ShowDetails(903, "Severance");

        var top = await _home.TopShowsAsync(Context(hidesAdultContent: true), 10, CancellationToken.None);

        Assert.Equal(["seerr-tv-903"], top!.Select(title => title.Id));
        Assert.Equal(0, Asked("tv/901"));
    }

    // Suggestions

    [Fact]
    public async Task SuggestsMoviesLikeOneFromItsRecommendationsThenItsSimilarOnesEachOnce()
    {
        Answer("movie/603/recommendations?page=1", Page(1, 1, Movie(1001, genres: [35]), Movie(1002), Movie(1003), Movie(1004, status: 5)));
        Answer("movie/603/similar?page=1", Page(1, 1, Movie(1002), Movie(1005), Movie(1006, releaseDate: "2026-10-01")));
        Details(1006, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z")]);

        var suggestions = await _home.SuggestionsLikeMovieAsync(Context(movies: new() { [1003] = OnServer }), 603, 20, CancellationToken.None);

        Assert.Equal(["seerr-movie-1001", "seerr-movie-1002", "seerr-movie-1005"], suggestions!.Select(title => title.Id));
        Assert.Equal(["Comedy"], suggestions![0].Genres);
        Assert.All(suggestions, title => Assert.False(title.IsOnServer));
        Assert.Equal("4", _seerr.Requests.Single(request => request.PathAndQuery == "/api/v1/movie/603/similar?page=1").Headers["X-API-User"]);
    }

    [Fact]
    public async Task SuggestsFromTheOtherListWhenOneFails()
    {
        _seerr.Answers["GET movie/603/recommendations?page=1"] = (HttpStatusCode.InternalServerError, """{"message":"Unable to retrieve movie."}""");
        Answer("movie/603/similar?page=1", Page(1, 1, Movie(1101)));

        var suggestions = await _home.SuggestionsLikeMovieAsync(Context(), 603, 20, CancellationToken.None);

        Assert.Equal(["seerr-movie-1101"], suggestions!.Select(title => title.Id));
    }

    [Fact]
    public async Task SuggestsNothingWhenBothListsFail()
    {
        _seerr.Answers["GET movie/603/recommendations?page=1"] = (HttpStatusCode.InternalServerError, """{"message":"Unable to retrieve movie."}""");

        Assert.Null(await _home.SuggestionsLikeMovieAsync(Context(), 603, 20, CancellationToken.None));
    }

    [Fact]
    public async Task ReadsNoneOfAListOfMoviesWithOneThatDoesntReadAsAMovie()
    {
        Answer("movie/603/recommendations?page=1", Page(1, 1, Movie(1111), new { id = 1112, name = "A Show" }));
        Answer("movie/603/similar?page=1", Page(1, 1, Movie(1113)));

        var suggestions = await _home.SuggestionsLikeMovieAsync(Context(), 603, 20, CancellationToken.None);

        Assert.Equal(["seerr-movie-1113"], suggestions!.Select(title => title.Id));
    }

    [Fact]
    public async Task SuggestsNoMoreThanItsLimitAskingOnlyAboutWhatCouldMakeItUp()
    {
        Answer("movie/603/recommendations?page=1", Page(
            1,
            1,
            Movie(1201, releaseDate: "2026-10-01"),
            Movie(1202, releaseDate: "2026-10-01"),
            Movie(1203, releaseDate: "2026-10-01"),
            Movie(1204)));
        Answer("movie/603/similar?page=1", Page(1, 1));
        Details(1201, releaseDate: "2026-10-01", releases: [(3, "2026-10-01T00:00:00.000Z")]);
        Details(1202, releaseDate: "2026-10-01", releases: [(4, "2026-11-01T00:00:00.000Z")]);
        Details(1203, releaseDate: "2026-10-01", releases: [(4, "2026-11-01T00:00:00.000Z")]);

        var suggestions = await _home.SuggestionsLikeMovieAsync(Context(), 603, 1, CancellationToken.None);

        Assert.Equal(["seerr-movie-1202"], suggestions!.Select(title => title.Id));
        Assert.Equal(1, Asked("movie/1201"));
        Assert.Equal(0, Asked("movie/1203"));
    }

    [Fact]
    public async Task SuggestionsLeaveOutAdultContentOnlyWhileItsHidden()
    {
        Answer("movie/603/recommendations?page=1", Page(1, 1, Movie(1211, title: "Sexy Nurses", overview: "A softcore romp."), Movie(1212)));
        Answer("movie/603/similar?page=1", Page(1, 1));
        Details(1212);

        var hidden = await _home.SuggestionsLikeMovieAsync(Context(hidesAdultContent: true), 603, 20, CancellationToken.None);
        var shown = await _home.SuggestionsLikeMovieAsync(Context(), 603, 20, CancellationToken.None);

        Assert.Equal(["seerr-movie-1212"], hidden!.Select(title => title.Id));
        Assert.Equal(["seerr-movie-1211", "seerr-movie-1212"], shown!.Select(title => title.Id));
    }

    [Fact]
    public async Task SuggestsADirectorsMoviesMostPopularFirstEachOnce()
    {
        Answer("person/525/combined_credits", Credits(
            cast: [Credit(1301, popularity: 50)],
            crew:
            [
                Credit(1302, job: "Director", popularity: 10),
                Credit(1303, job: "Director", popularity: 30),
                Credit(1304, job: "Writer", popularity: 99),
                Credit(1305, job: "Director", popularity: 98, mediaType: "tv"),
                Credit(1302, job: "Director", popularity: 10),
                Credit(1306, job: "Director", popularity: 20),
                Credit(1307, job: "Director", popularity: 40, status: 5),
            ]));

        var context = Context(movies: new() { [1306] = OnServer });
        var directed = await _home.SuggestionsByPersonAsync(context, 525, SeerrCreditKind.Director, 20, CancellationToken.None);
        var starring = await _home.SuggestionsByPersonAsync(context, 525, SeerrCreditKind.Actor, 20, CancellationToken.None);

        Assert.Equal(["seerr-movie-1303", "seerr-movie-1302"], directed!.Select(title => title.Id));
        Assert.Equal(["seerr-movie-1301"], starring!.Select(title => title.Id));
        Assert.Equal(1, Asked("person/525/combined_credits"));
        Assert.Equal("Director", directed![0].Seerr!.Value.GetProperty("job").GetString());
        Assert.Equal("person", starring![0].Seerr!.Value.GetProperty("character").GetString());
    }

    [Fact]
    public async Task SuggestsNothingOfSomeoneSeerrCantSayOf()
    {
        _seerr.Answers["GET person/525/combined_credits"] = (HttpStatusCode.InternalServerError, """{"message":"Unable to retrieve person combined credits."}""");

        Assert.Null(await _home.SuggestionsByPersonAsync(Context(), 525, SeerrCreditKind.Director, 20, CancellationToken.None));
    }

    // Rows to request

    [Fact]
    public async Task PopularMoviesAreSeerrsMostPopularBeyondTheServer()
    {
        Answer(PopularMovies, Page(1, 3, Movie(1401), Movie(1402), Movie(1403, status: 5), Movie(1404, releaseDate: "2027-01-01")));
        Answer(PopularMovies + "&genre=878", Page(1, 3, Movie(1405)));

        var context = Context(movies: new() { [1402] = OnServer });
        var popular = await _home.PopularMoviesAsync(context, null, 15, 1, CancellationToken.None);
        var genres = await _home.PopularMoviesAsync(context, new SeerrGenre(878, "Science Fiction"), 15, 1, CancellationToken.None);

        Assert.Equal(["seerr-movie-1401"], popular!.Select(title => title.Id));
        Assert.Equal(["seerr-movie-1405"], genres!.Select(title => title.Id));
        Assert.Equal(0, Asked("discover/movies?page=2&sortBy=popularity.desc"));
    }

    [Fact]
    public async Task PopularMoviesReadOnOnlyWhileTheyHaveFewerThanTheMinimum()
    {
        Answer(PopularMovies, Page(1, 10, Movie(1501), Movie(1502)));
        Answer(Popular(2), Page(2, 10, Movie(1501), Movie(1503), Movie(1504)));
        Answer(Popular(3), Page(3, 10, Movie(1505)));

        var popular = await _home.PopularMoviesAsync(Context(), null, 15, 3, CancellationToken.None);

        Assert.Equal(["seerr-movie-1501", "seerr-movie-1502", "seerr-movie-1503", "seerr-movie-1504"], popular!.Select(title => title.Id));
        Assert.Equal(0, Asked(Popular(3)));
    }

    [Fact]
    public async Task PopularMoviesReadNoMoreThanFourPagesPastThoseTheirLimitCovers()
    {
        for (var page = 1; page <= 7; page++)
        {
            Answer(Popular(page), Page(page, 10, Movie(1510 + page)));
        }

        var few = await _home.PopularMoviesAsync(Context(), null, 15, 6, CancellationToken.None);
        var many = await _home.PopularMoviesAsync(Context(), null, 25, 30, CancellationToken.None);

        Assert.Equal(5, few!.Count);
        Assert.Equal(6, many!.Count);
        Assert.Equal(0, Asked(Popular(7)));
    }

    [Fact]
    public async Task PopularMoviesReadEveryPageTheirLimitCovers()
    {
        Answer(PopularMovies, Page(1, 10, [.. Enumerable.Range(1600, 20).Select(id => Movie(id))]));
        Answer(Popular(2), Page(2, 10, [.. Enumerable.Range(1620, 20).Select(id => Movie(id))]));

        var popular = await _home.PopularMoviesAsync(Context(), null, 25, 6, CancellationToken.None);

        Assert.Equal(25, popular!.Count);
        Assert.Equal(0, Asked(Popular(3)));
    }

    [Fact]
    public async Task PopularShowsAreSeerrsMostPopularBeyondTheServerThatHaveStartedAiring()
    {
        Answer(PopularShows, Page(1, 10, Show(1701, genres: [18]), Show(1702), Show(1703, firstAirDate: "2027-02-01"), Show(1704, status: 5)));
        Answer(PopularShow(2), Page(2, 10, Show(1701), Show(1705)));

        var popular = await _home.PopularShowsAsync(Context(shows: new() { [1702] = OnServer }), 15, 2, CancellationToken.None);

        Assert.Equal(["seerr-tv-1701", "seerr-tv-1705"], popular!.Select(title => title.Id));
        Assert.Equal(["Drama"], popular![0].Genres);
        Assert.Equal(0, Asked(PopularShow(3)));
    }

    [Fact]
    public async Task PopularShowsReadNoMoreThanFourPagesPastTheFirst()
    {
        for (var page = 1; page <= 6; page++)
        {
            Answer(PopularShow(page), Page(page, 10, Show(1710 + page)));
        }

        var popular = await _home.PopularShowsAsync(Context(), 15, 6, CancellationToken.None);

        Assert.Equal(5, popular!.Count);
        Assert.Equal(0, Asked(PopularShow(6)));
    }

    [Fact]
    public async Task PopularShowsLeaveOutAdultContentOnlyWhileItsHidden()
    {
        Answer(PopularShows, Page(
            1,
            1,
            Show(1801, name: "Erotic Tales"),
            Show(1802, name: "Sex Education", voteAverage: 8.3, voteCount: 5_000),
            Show(1803, name: "Night Club")));
        ShowDetails(1803, "Night Club", keywords: ["hentai"]);

        var hidden = await _home.PopularShowsAsync(Context(hidesAdultContent: true), 15, 1, CancellationToken.None);
        var shown = await _home.PopularShowsAsync(Context(), 15, 1, CancellationToken.None);

        Assert.Equal(["seerr-tv-1802"], hidden!.Select(title => title.Id));
        Assert.Equal(["seerr-tv-1801", "seerr-tv-1802", "seerr-tv-1803"], shown!.Select(title => title.Id));
        Assert.Equal(0, Asked("tv/1802"));
    }

    // Genres

    [Fact]
    public async Task FindsSeerrsMovieGenresByNameWhateverTheirCaseAccentsAndWidth()
    {
        Answer("genres/movie", Genres((878, "Science Fiction"), (18, "Drama"), (35, "Comédie"), (99, string.Empty), (10749, "Romance")));

        var genres = await _home.MovieGenresNamedAsync(Context(), ["science fiction", "ＤＲＡＭＡ", "Comedie", "Western", "Drama"], CancellationToken.None);

        Assert.Equal([new SeerrGenre(878, "Science Fiction"), new SeerrGenre(18, "Drama"), new SeerrGenre(35, "Comédie")], genres);
    }

    [Fact]
    public async Task NamesNoGenresSeerrCantList()
    {
        _seerr.Answers["GET genres/movie"] = (HttpStatusCode.InternalServerError, """{"message":"Unable to retrieve movie genres."}""");
        Answer(TrendingMovies, Page(1, 1, Movie(101, genres: [878])));

        var genres = await _home.MovieGenresNamedAsync(Context(), ["Drama"], CancellationToken.None);
        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Null(genres);
        Assert.Empty(Assert.Single(top!).Genres);

        // Asked again each time, as what failed isn't kept.
        Assert.Equal(2, Asked("genres/movie"));
    }

    // Keeping lists

    [Fact]
    public async Task KeepsEachPageForAnHourForEachAccount()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(101)));

        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        Assert.Equal(1, Asked(TrendingMovies));

        await _home.TopMoviesAsync(Context(account: 9), 10, CancellationToken.None);
        Assert.Equal(2, Asked(TrendingMovies));
        Assert.Equal("9", _seerr.Requests.Last(request => request.PathAndQuery == $"/api/v1/{TrendingMovies}").Headers["X-API-User"]);

        _time.Advance(HomeSeerr.ListLifetime - TimeSpan.FromMinutes(1));
        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        Assert.Equal(2, Asked(TrendingMovies));

        _time.Advance(TimeSpan.FromMinutes(1));
        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        Assert.Equal(3, Asked(TrendingMovies));
    }

    [Fact]
    public async Task KeepsSeerrsGenresForADay()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(101)));
        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        _time.Advance(HomeSeerr.ListLifetime);
        await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        await _home.MovieGenresNamedAsync(Context(), ["Drama"], CancellationToken.None);
        Assert.Equal(1, Asked("genres/movie"));

        _time.Advance(HomeSeerr.GenresLifetime);
        await _home.MovieGenresNamedAsync(Context(), ["Drama"], CancellationToken.None);
        Assert.Equal(2, Asked("genres/movie"));
    }

    [Fact]
    public async Task KeepsNothingSeerrCouldntAnswer()
    {
        _seerr.Answers[$"GET {TrendingMovies}"] = (HttpStatusCode.BadGateway, "Bad gateway");

        Assert.Null(await _home.TopMoviesAsync(Context(), 10, CancellationToken.None));

        Answer(TrendingMovies, Page(1, 1, Movie(101)));
        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);

        Assert.Equal(["seerr-movie-101"], top!.Select(title => title.Id));
        Assert.Equal(2, Asked(TrendingMovies));
    }

    [Fact]
    public async Task SharesAnAskOnItsWay()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(101)));
        var held = new TaskCompletionSource();
        _seerr.Holding = held.Task;

        var first = _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        var second = _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        await Task.Delay(50);
        held.SetResult();

        Assert.Equal((await first)!.Select(title => title.Id), (await second)!.Select(title => title.Id));
        Assert.Equal(1, Asked(TrendingMovies));
    }

    [Fact]
    public async Task StopsWaitingWhenCancelledAndKeepsWhatComesForTheNextAsk()
    {
        Answer(TrendingMovies, Page(1, 1, Movie(101)));
        var held = new TaskCompletionSource();
        _seerr.Holding = held.Task;
        using var cancelling = new CancellationTokenSource();

        var cancelled = _home.TopMoviesAsync(Context(), 10, cancelling.Token);
        await cancelling.CancelAsync();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => cancelled);

        held.SetResult();
        var top = await _home.TopMoviesAsync(Context(), 10, CancellationToken.None);
        Assert.Equal(["seerr-movie-101"], top!.Select(title => title.Id));
        Assert.Equal(1, Asked(TrendingMovies));
    }

    // When Seerr can't say

    [Fact]
    public async Task AnswersNothingWhileSeerrCantBeReached()
    {
        _seerr.IsReachable = false;

        await AssertEachAnswersNothing();
    }

    [Fact]
    public async Task AnswersNothingWhenSeerrAnswersAnError()
    {
        foreach (var route in new[] { TrendingMovies, TrendingShows, PopularMovies, PopularShows, "genres/movie", "genres/tv", "person/525/combined_credits", "movie/603/recommendations?page=1", "movie/603/similar?page=1" })
        {
            _seerr.Answers[$"GET {route}"] = (HttpStatusCode.InternalServerError, """{"message":"Something went wrong."}""");
        }

        await AssertEachAnswersNothing();
    }

    [Fact]
    public async Task AnswersNothingWithoutASeerr()
    {
        _settings = null;

        await AssertEachAnswersNothing();
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task AnswersNothingForAnAnswerThatIsntSeerrs()
    {
        Answer(TrendingMovies, "<html>Not Seerr</html>");
        Answer(TrendingShows, """{"page":1}""");

        Assert.Null(await _home.TopMoviesAsync(Context(), 10, CancellationToken.None));
        Assert.Null(await _home.TopShowsAsync(Context(), 10, CancellationToken.None));
    }

    private async Task AssertEachAnswersNothing()
    {
        var context = Context();
        Assert.Null(await _home.TopMoviesAsync(context, 10, CancellationToken.None));
        Assert.Null(await _home.TopShowsAsync(context, 10, CancellationToken.None));
        Assert.Null(await _home.SuggestionsLikeMovieAsync(context, 603, 20, CancellationToken.None));
        Assert.Null(await _home.SuggestionsByPersonAsync(context, 525, SeerrCreditKind.Actor, 20, CancellationToken.None));
        Assert.Null(await _home.PopularMoviesAsync(context, null, 15, 6, CancellationToken.None));
        Assert.Null(await _home.PopularShowsAsync(context, 15, 6, CancellationToken.None));
        Assert.Null(await _home.MovieGenresNamedAsync(context, ["Drama"], CancellationToken.None));
    }

    // Seerr as a test has it

    private HomeSeerrContext Context(bool hidesAdultContent = false, Dictionary<int, Guid>? movies = null, Dictionary<int, Guid>? shows = null, int account = Account) =>
        new(account, hidesAdultContent, movies ?? [], shows ?? [], _time.Now);

    private void Answer(string route, string body) => _seerr.Answers[$"GET {route}"] = (HttpStatusCode.OK, body);

    private int Asked(string route) => _seerr.Requests.Count(request => request.PathAndQuery == $"/api/v1/{route}");

    private static string Trending(string mediaType, int page) => $"discover/trending?page={page}&mediaType={mediaType}";

    private static string Popular(int page) => $"discover/movies?page={page}&sortBy=popularity.desc";

    private static string PopularShow(int page) => $"discover/tv?page={page}&sortBy=popularity.desc";

    /// <summary>A page of one of Seerr's lists, as it answers them.</summary>
    private static string Page(int page, int totalPages, params object[] results) =>
        JsonSerializer.Serialize(new { page, totalPages, totalResults = totalPages * 20, results });

    /// <summary>Seerr's genres, as <c>/genres/movie</c> and <c>/genres/tv</c> list them.</summary>
    private static string Genres(params (int Id, string Name)[] genres) =>
        JsonSerializer.Serialize(genres.Select(genre => new { id = genre.Id, name = genre.Name }));

    /// <summary>A movie as Seerr's lists have it (<c>MovieResult</c>), with its record of it for a status.</summary>
    private static Dictionary<string, object?> Movie(
        int id,
        string? title = null,
        string? overview = "A story.",
        string? releaseDate = "2016-11-10",
        string? poster = "/poster.jpg",
        bool adult = false,
        int? status = null,
        double voteAverage = 7,
        int voteCount = 100,
        int[]? genres = null)
    {
        title ??= $"Movie {id}";
        var movie = new Dictionary<string, object?>
        {
            ["id"] = id,
            ["mediaType"] = "movie",
            ["adult"] = adult,
            ["genreIds"] = genres ?? [878],
            ["originalLanguage"] = "en",
            ["originalTitle"] = title,
            ["overview"] = overview,
            ["popularity"] = 100.5,
            ["releaseDate"] = releaseDate,
            ["title"] = title,
            ["video"] = false,
            ["voteAverage"] = voteAverage,
            ["voteCount"] = voteCount,
            ["backdropPath"] = "/backdrop.jpg",
            ["posterPath"] = poster,
        };
        if (status is { } recorded)
        {
            movie["mediaInfo"] = new { id = 1, tmdbId = id, status = recorded, status4k = 1 };
        }

        return movie;
    }

    /// <summary>A show as Seerr's lists have it (<c>TvResult</c>).</summary>
    private static Dictionary<string, object?> Show(
        int id,
        string? name = null,
        string? firstAirDate = "2016-07-15",
        string? poster = "/poster.jpg",
        int? status = null,
        double voteAverage = 7,
        int voteCount = 100,
        int[]? genres = null)
    {
        name ??= $"Show {id}";
        var show = new Dictionary<string, object?>
        {
            ["id"] = id,
            ["mediaType"] = "tv",
            ["firstAirDate"] = firstAirDate,
            ["genreIds"] = genres ?? [10765],
            ["name"] = name,
            ["originalName"] = name,
            ["overview"] = "A story.",
            ["popularity"] = 80.25,
            ["voteAverage"] = voteAverage,
            ["voteCount"] = voteCount,
            ["backdropPath"] = "/backdrop.jpg",
            ["posterPath"] = poster,
        };
        if (status is { } recorded)
        {
            show["mediaInfo"] = new { id = 1, tmdbId = id, status = recorded, status4k = 1 };
        }

        return show;
    }

    /// <summary>Someone's credit on a title, as <c>/person/{id}/combined_credits</c> lists it.</summary>
    private static Dictionary<string, object?> Credit(int id, string? job = null, double popularity = 10, string mediaType = "movie", int? status = null)
    {
        var credit = Movie(id, status: status);
        credit["mediaType"] = mediaType;
        credit["popularity"] = popularity;
        credit["creditId"] = $"credit-{id}-{job}";
        if (mediaType == "tv")
        {
            credit.Remove("title");
            credit["name"] = $"Show {id}";
        }

        if (job is null)
        {
            credit["character"] = "person";
        }
        else
        {
            credit["job"] = job;
            credit["department"] = "Directing";
        }

        return credit;
    }

    private static string Credits(object[] cast, object[] crew) => JsonSerializer.Serialize(new { id = 525, cast, crew });

    /// <summary>A movie's details, as Seerr answers <c>/movie/{id}</c>, which the checks read.</summary>
    private void Details(
        int id,
        string title = "A Movie",
        string? releaseDate = "2016-11-10",
        (int Type, string Date)[]? releases = null,
        string[]? keywords = null)
    {
        var details = new
        {
            id,
            adult = false,
            title,
            originalTitle = title,
            overview = "A story.",
            voteAverage = 7.0,
            voteCount = 100,
            releaseDate,
            keywords = (keywords ?? []).Select((name, index) => new { id = index + 1, name }),
            releases = new
            {
                results = new[]
                {
                    new { iso_3166_1 = "US", release_dates = (releases ?? []).Select(release => new { type = release.Type, release_date = release.Date }) },
                },
            },
        };
        _seerr.Answers[$"GET movie/{id}"] = (HttpStatusCode.OK, JsonSerializer.Serialize(details));
    }

    /// <summary>A show's details, as Seerr answers <c>/tv/{id}</c>.</summary>
    private void ShowDetails(int id, string name, string[]? keywords = null)
    {
        var details = new
        {
            id,
            name,
            originalName = name,
            overview = "A story.",
            voteAverage = 7.0,
            voteCount = 100,
            firstAirDate = "2016-07-15",
            keywords = (keywords ?? []).Select((keyword, index) => new { id = index + 1, name = keyword }),
        };
        _seerr.Answers[$"GET tv/{id}"] = (HttpStatusCode.OK, JsonSerializer.Serialize(details));
    }
}
