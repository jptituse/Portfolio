using System.Net;
using Jellyfin.Plugin.Portfolio.Configuration;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

public sealed class SeerrConnectionTests : IDisposable
{
    private static readonly Guid Sam = new("5f0c8a0e-1b2c-4d3e-8f90-a1b2c3d4e5f6");
    private const string SamInSeerr = "5f0c8a0e1b2c4d3e8f90a1b2c3d4e5f6";

    private readonly FakeSeerr _seerr = new();
    private readonly ManualTime _time = new();
    private SeerrSettings? _settings = new(new Uri("http://seerr.local:5055"), FakeSeerr.ApiKey, ImportsUsers: true);

    public void Dispose() => _seerr.Dispose();

    private SeerrConnection Connection() =>
        new(_seerr, _time, NullLogger<SeerrConnection>.Instance, () => _settings);

    [Theory]
    [InlineData("", "key")]
    [InlineData("http://seerr.local:5055", "")]
    [InlineData("ftp://seerr.local", "key")]
    [InlineData("seerr.local:5055", "key")]
    public void IsntSetUpWithoutAnAddressOverHttpAndAKey(string address, string key)
    {
        Assert.Null(SeerrSettings.From(new PluginConfiguration { SeerrUrl = address, SeerrApiKey = key }));
    }

    [Fact]
    public void ReadsItsSettingsWithoutATrailingSlash()
    {
        var settings = SeerrSettings.From(new PluginConfiguration { SeerrUrl = " https://seerr.example.com/ ", SeerrApiKey = " key ", ImportsSeerrUsers = false });

        Assert.Equal(new SeerrSettings(new Uri("https://seerr.example.com"), "key", ImportsUsers: false), settings);
    }

    [Fact]
    public async Task FindsSomeonesAccountByTheirJellyfinAccount()
    {
        _seerr.Users[SamInSeerr] = 4;

        Assert.Equal(4, await Connection().AccountOfAsync(Sam, CancellationToken.None));
        Assert.Equal($"/api/v1/user/jellyfin/{SamInSeerr}", Assert.Single(_seerr.Requests).PathAndQuery);
        Assert.False(_seerr.Requests[0].Headers.ContainsKey("X-API-User"));
    }

    [Fact]
    public async Task KeepsWhoHasWhichAccountForAWhile()
    {
        _seerr.Users[SamInSeerr] = 4;
        var connection = Connection();
        await connection.AccountOfAsync(Sam, CancellationToken.None);

        _seerr.Users[SamInSeerr] = 5;
        Assert.Equal(4, await connection.AccountOfAsync(Sam, CancellationToken.None));
        _time.Advance(SeerrConnection.AccountLifetime);
        Assert.Equal(5, await connection.AccountOfAsync(Sam, CancellationToken.None));
    }

    [Fact]
    public async Task GivesSomeoneWithNoAccountOneOnceSeerrsJellyfinListsThem()
    {
        _seerr.JellyfinUsers.Add("5F0C8A0E-1B2C-4D3E-8F90-A1B2C3D4E5F6");

        Assert.Equal(10, await Connection().AccountOfAsync(Sam, CancellationToken.None));
        var import = Assert.Single(_seerr.Requests, request => request.Method == "POST");
        Assert.Equal("/api/v1/user/import-from-jellyfin", import.PathAndQuery);
        Assert.Equal($$"""{"jellyfinUserIds":["{{SamInSeerr}}"]}""", import.Body);
    }

    [Fact]
    public async Task GivesNobodyAnAccountSeerrsJellyfinDoesntList()
    {
        _seerr.JellyfinUsers.Add("00000000000000000000000000000001");

        Assert.Null(await Connection().AccountOfAsync(Sam, CancellationToken.None));
        Assert.DoesNotContain(_seerr.Requests, request => request.Method == "POST");
        Assert.Empty(_seerr.Users);
    }

    [Fact]
    public async Task GivesNobodyAnAccountWithImportingOff()
    {
        _settings = _settings! with { ImportsUsers = false };
        _seerr.JellyfinUsers.Add(SamInSeerr);

        Assert.Null(await Connection().AccountOfAsync(Sam, CancellationToken.None));
        Assert.Single(_seerr.Requests);
    }

    [Fact]
    public async Task GivesNobodyAnAccountOnASeerrWithNoJellyfin()
    {
        _seerr.HasNoJellyfin = true;

        Assert.Null(await Connection().AccountOfAsync(Sam, CancellationToken.None));
        Assert.DoesNotContain(_seerr.Requests, request => request.Method == "POST");
    }

    [Fact]
    public async Task ImportsWithSeerrsCsrfTokenWhileItsProtectionIsOn()
    {
        _seerr.ProtectsAgainstCsrf = true;
        _seerr.JellyfinUsers.Add(SamInSeerr);

        Assert.Equal(10, await Connection().AccountOfAsync(Sam, CancellationToken.None));
    }

    [Fact]
    public async Task AsksAgainAfterAWhileWhetherSomeoneWithNoAccountHasOne()
    {
        _settings = _settings! with { ImportsUsers = false };
        var connection = Connection();
        Assert.Null(await connection.AccountOfAsync(Sam, CancellationToken.None));

        _seerr.Users[SamInSeerr] = 4;
        Assert.Null(await connection.AccountOfAsync(Sam, CancellationToken.None));
        _time.Advance(SeerrConnection.NoAccountLifetime);
        Assert.Equal(4, await connection.AccountOfAsync(Sam, CancellationToken.None));
    }

    [Fact]
    public async Task ForgetsWhoHasWhichAccountAsItsSettingsChange()
    {
        _settings = _settings! with { ImportsUsers = false };
        var connection = Connection();
        Assert.Null(await connection.AccountOfAsync(Sam, CancellationToken.None));

        _seerr.Users[SamInSeerr] = 4;
        connection.ForgetAccounts();
        Assert.Equal(4, await connection.AccountOfAsync(Sam, CancellationToken.None));
    }

    [Fact]
    public async Task SaysSeerrCantBeReached()
    {
        _seerr.IsReachable = false;

        await Assert.ThrowsAsync<SeerrUnavailableException>(() => Connection().AccountOfAsync(Sam, CancellationToken.None));
    }

    [Fact]
    public async Task HasNoAccountsWhileSeerrIsntSetUp()
    {
        _settings = null;

        Assert.False(Connection().IsConfigured);
        Assert.Null(await Connection().AccountOfAsync(Sam, CancellationToken.None));
        Assert.Empty(_seerr.Requests);
    }

    [Fact]
    public async Task SendsARequestAsSomeonesOwnAccount()
    {
        _seerr.Answers["GET movie/603?language=en"] = (HttpStatusCode.OK, """{"id":603}""");

        using var answer = await Connection().SendAsync(HttpMethod.Get, "movie/603?language=en", null, null, 4, CancellationToken.None);

        Assert.Equal(HttpStatusCode.OK, answer.StatusCode);
        var request = Assert.Single(_seerr.Requests);
        Assert.Equal("4", request.Headers["X-API-User"]);
        Assert.Equal(FakeSeerr.ApiKey, request.Headers["X-Api-Key"]);
        Assert.False(request.Headers.ContainsKey("Cookie"));
    }

    [Fact]
    public async Task SendsAChangeWithSeerrsCsrfTokenWhileItsProtectionIsOn()
    {
        _seerr.ProtectsAgainstCsrf = true;
        _seerr.Answers["POST request"] = (HttpStatusCode.Created, """{"id":1}""");

        using var answer = await Connection().SendAsync(HttpMethod.Post, "request", """{"mediaType":"movie","mediaId":603}"""u8.ToArray(), "application/json", 4, CancellationToken.None);

        Assert.Equal(HttpStatusCode.Created, answer.StatusCode);
        var request = _seerr.Requests.Last();
        Assert.Equal("_csrf=s%3Asecret", request.Headers["Cookie"]);
        Assert.Equal("tok/en", request.Headers["X-XSRF-TOKEN"]);
        Assert.Equal("""{"mediaType":"movie","mediaId":603}""", request.Body);
    }

    [Fact]
    public async Task SendsAChangeAsItIsWhileSeerrsCsrfProtectionIsOff()
    {
        _seerr.Answers["POST request/7/approve"] = (HttpStatusCode.OK, """{"id":7}""");

        using var answer = await Connection().SendAsync(HttpMethod.Post, "request/7/approve", null, null, 4, CancellationToken.None);

        Assert.Equal(HttpStatusCode.OK, answer.StatusCode);
        Assert.False(_seerr.Requests.Last().Headers.ContainsKey("X-XSRF-TOKEN"));
    }

    [Fact]
    public void ReadsTheCookiesAnAnswerSets()
    {
        using var answer = new HttpResponseMessage(HttpStatusCode.OK);
        answer.Headers.Add("Set-Cookie", "_csrf=s%3Aabc; Path=/; HttpOnly");
        answer.Headers.Add("Set-Cookie", "XSRF-TOKEN=x%2Fy; Path=/");

        var cookies = SeerrConnection.Cookies(answer);

        Assert.Equal("s%3Aabc", cookies["_csrf"]);
        Assert.Equal("x%2Fy", cookies["XSRF-TOKEN"]);
    }
}
