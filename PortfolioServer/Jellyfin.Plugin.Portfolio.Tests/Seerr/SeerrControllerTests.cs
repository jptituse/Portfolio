using System.Net;
using System.Text;
using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Plugin.Portfolio.Api;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

public sealed class SeerrControllerTests : IDisposable
{
    private readonly FakeSeerr _seerr = new();
    private readonly SignedIn _signedIn = new();
    private SeerrSettings? _settings = new(new Uri("http://seerr.local:5055"), FakeSeerr.ApiKey, ImportsUsers: false);

    public SeerrControllerTests()
    {
        _signedIn.Info.User = new User("sam", "provider", "reset");
        _seerr.Users[_signedIn.Info.User.Id.ToString("N")] = 4;
    }

    public void Dispose() => _seerr.Dispose();

    [Theory]
    [InlineData("GET", "movie/603")]
    [InlineData("GET", "movie/603/ratings")]
    [InlineData("GET", "tv/1399/recommendations")]
    [InlineData("GET", "person/525/combined_credits")]
    [InlineData("GET", "collection/263")]
    [InlineData("GET", "discover/trending")]
    [InlineData("GET", "search")]
    [InlineData("GET", "service/sonarr/2")]
    [InlineData("GET", "request/12")]
    [InlineData("GET", "auth/me")]
    [InlineData("GET", "settings/public")]
    [InlineData("POST", "request")]
    [InlineData("POST", "request/12/approve")]
    [InlineData("POST", "request/12/decline")]
    [InlineData("PUT", "request/12")]
    [InlineData("POST", "issue")]
    [InlineData("GET", "issue/12")]
    public void PassesOnWhatTheAppsAsk(string method, string path)
    {
        Assert.True(SeerrRoutes.IsAllowed(method, path));
    }

    [Theory]
    [InlineData("GET", "settings/main")]
    [InlineData("GET", "settings/jellyfin/users")]
    [InlineData("GET", "user")]
    [InlineData("GET", "user/jellyfin/abc")]
    [InlineData("POST", "auth/logout")]
    [InlineData("POST", "auth/jellyfin")]
    [InlineData("POST", "user/import-from-jellyfin")]
    [InlineData("POST", "request/12")]
    [InlineData("DELETE", "request/12")]
    [InlineData("PUT", "request")]
    [InlineData("GET", "issue")]
    [InlineData("POST", "issue/12/comment")]
    [InlineData("POST", "issue/12/resolved")]
    [InlineData("GET", "issue/12/comment")]
    [InlineData("DELETE", "issue/12")]
    [InlineData("GET", "movie/603/../../settings/main")]
    [InlineData("GET", "movie/abc")]
    public void TurnsAwayTheRest(string method, string path)
    {
        Assert.False(SeerrRoutes.IsAllowed(method, path));
    }

    [Theory]
    [InlineData(null, "")]
    [InlineData("?", "")]
    [InlineData("?query=the%20matrix&page=1", "?query=the%20matrix&page=1")]
    [InlineData("?ApiKey=abc&page=2", "?page=2")]
    [InlineData("?page=2&api_key=abc", "?page=2")]
    [InlineData("?apikey=abc", "")]
    public void PassesOnTheQueryWithoutTheServersOwnSignIn(string? query, string forwarded)
    {
        Assert.Equal(forwarded, SeerrController.ForwardedQuery(query));
    }

    [Fact]
    public async Task PassesARequestOnAsWhoeverIsSignedIn()
    {
        _seerr.Answers["GET search?query=the%20matrix&page=1"] = (HttpStatusCode.OK, """{"page":1,"results":[]}""");

        var answer = await Forward("GET", "search", "?query=the%20matrix&page=1&ApiKey=jellyfin-token");

        Assert.Equal(200, answer.StatusCode);
        Assert.Equal("""{"page":1,"results":[]}""", answer.Content);
        var request = _seerr.Requests.Last();
        Assert.Equal("/api/v1/search?query=the%20matrix&page=1", request.PathAndQuery);
        Assert.Equal("4", request.Headers["X-API-User"]);
    }

    [Fact]
    public async Task PassesOnARequestsBody()
    {
        _seerr.Answers["POST request"] = (HttpStatusCode.Created, """{"id":1}""");

        var answer = await Forward("POST", "request", body: """{"mediaType":"movie","mediaId":603}""");

        Assert.Equal(201, answer.StatusCode);
        Assert.Equal("""{"mediaType":"movie","mediaId":603}""", _seerr.Requests.Last().Body);
    }

    [Fact]
    public async Task PassesOnSeerrsFailures()
    {
        _seerr.Answers["POST request"] = (HttpStatusCode.Forbidden, """{"message":"Request quota exceeded."}""");

        var answer = await Forward("POST", "request", body: "{}");

        Assert.Equal(403, answer.StatusCode);
        Assert.Equal("""{"message":"Request quota exceeded."}""", answer.Content);
    }

    [Fact]
    public async Task TurnsAwayARouteItDoesntPassOn()
    {
        var answer = await Forward("GET", "settings/main");

        Assert.Equal(404, answer.StatusCode);
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task TurnsAwayEverythingWhileSeerrIsntSetUp()
    {
        _settings = null;

        Assert.Equal(404, (await Forward("GET", "auth/me")).StatusCode);
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task NeverActsAsSeerrsAdminForTheServersApiKey()
    {
        _signedIn.Info.User = null;
        _signedIn.Info.IsApiKey = true;

        var answer = await Forward("GET", "auth/me");

        Assert.Equal(403, answer.StatusCode);
        Assert.Equal("""{"error":"NoSeerrAccount"}""", answer.Content);
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task SaysSomeoneHasNoSeerrAccount()
    {
        _seerr.Users.Clear();

        var answer = await Forward("GET", "auth/me");

        Assert.Equal(403, answer.StatusCode);
        Assert.Equal("""{"error":"NoSeerrAccount"}""", answer.Content);
        Assert.DoesNotContain(_seerr.Requests, request => request.PathAndQuery.EndsWith("auth/me", StringComparison.Ordinal));
    }

    [Fact]
    public async Task SaysSeerrCantBeReached()
    {
        _seerr.IsReachable = false;

        Assert.Equal(502, (await Forward("GET", "auth/me")).StatusCode);
    }

    [Fact]
    public async Task TurnsAwayABodyTooLarge()
    {
        var answer = await Forward("POST", "request", body: new string('a', SeerrController.MaximumBodyLength + 1));

        Assert.Equal(413, answer.StatusCode);
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public void SaysItOffersSeerrOnceItsSetUp()
    {
        Assert.Equal(["TrailerStreams", "Seerr", "TitleChecks"], PortfolioController.Features(streamsTrailers: true, hasSeerr: true));
        Assert.Equal(["Seerr", "TitleChecks"], PortfolioController.Features(streamsTrailers: false, hasSeerr: true));
        Assert.Empty(PortfolioController.Features(streamsTrailers: false, hasSeerr: false));
    }

    private async Task<ContentResult> Forward(string method, string path, string query = "", string? body = null)
    {
        var context = new DefaultHttpContext();
        context.Request.Method = method;
        context.Request.QueryString = new QueryString(query.Length == 0 ? null : query);
        if (body is not null)
        {
            var bytes = Encoding.UTF8.GetBytes(body);
            context.Request.Body = new MemoryStream(bytes);
            context.Request.ContentType = "application/json";
        }

        var connection = new SeerrConnection(_seerr, new ManualTime(), NullLogger<SeerrConnection>.Instance, () => _settings);
        var controller = new SeerrController(connection, new TitleChecks(connection, new ManualTime(), NullLogger<TitleChecks>.Instance), _signedIn) { ControllerContext = new ControllerContext { HttpContext = context } };
        return await controller.Forward(path, CancellationToken.None) switch
        {
            NotFoundResult => new ContentResult { StatusCode = 404 },
            var result => Assert.IsType<ContentResult>(result),
        };
    }
}
