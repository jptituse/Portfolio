using System.Net;
using System.Text;
using System.Text.Json;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

/// <summary>
/// Seerr's API as the plugin asks it, read from Seerr 3.5.2's source: its users by Jellyfin account, its
/// Jellyfin's users, importing them, and any other route answered with what a test gives it. Records each
/// request with its headers and body.
/// </summary>
public sealed class FakeSeerr : HttpMessageHandler, IHttpClientFactory
{
    public const string ApiKey = "seerr-api-key";

    /// <summary>Seerr's users with a Jellyfin account, by that account's identifier as Seerr keeps it.</summary>
    public Dictionary<string, int> Users { get; } = [];

    /// <summary>Who Seerr's Jellyfin lists, by identifier, as Jellyfin writes them.</summary>
    public List<string> JellyfinUsers { get; } = [];

    /// <summary>What other routes answer, by method and path under <c>/api/v1</c>, with its query.</summary>
    public Dictionary<string, (HttpStatusCode Status, string Body)> Answers { get; } = [];

    private readonly List<Recorded> _requests = [];
    private int _answering;

    /// <summary>Every request, in the order they came.</summary>
    public List<Recorded> Requests
    {
        get
        {
            lock (_requests)
            {
                return [.. _requests];
            }
        }
    }

    /// <summary>What other routes wait for before they answer, if anything.</summary>
    public Task? Holding { get; set; }

    /// <summary>The most other routes have answered at once.</summary>
    public int MostAtOnce { get; private set; }

    public bool IsReachable { get; set; } = true;

    /// <summary>Whether its CSRF protection is on, when <c>/status</c> sets its secret and token.</summary>
    public bool ProtectsAgainstCsrf { get; set; }

    /// <summary>Whether it's set up with Plex, so it has no Jellyfin to list.</summary>
    public bool HasNoJellyfin { get; set; }

    public int NextUserId { get; set; } = 10;

    public HttpClient CreateClient(string name) => new(this, disposeHandler: false);

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        if (!IsReachable)
        {
            throw new HttpRequestException("No route to host");
        }

        var body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
        var recorded = new Recorded(
            request.Method.Method,
            request.RequestUri!.PathAndQuery,
            request.Headers.ToDictionary(header => header.Key, header => string.Join(", ", header.Value), StringComparer.OrdinalIgnoreCase),
            body);
        lock (_requests)
        {
            _requests.Add(recorded);
        }

        if (!recorded.Headers.TryGetValue("X-Api-Key", out var key) || key != ApiKey)
        {
            return Answer(HttpStatusCode.Forbidden, """{"error":"You do not have permission to access this endpoint"}""");
        }

        var route = recorded.PathAndQuery["/api/v1/".Length..];
        switch (request.Method.Method, route)
        {
            case ("GET", "status"):
                var status = Answer(HttpStatusCode.OK, """{"version":"3.5.2"}""");
                if (ProtectsAgainstCsrf)
                {
                    status.Headers.Add("Set-Cookie", "_csrf=s%3Asecret; Path=/; HttpOnly; SameSite=Strict");
                    status.Headers.Add("Set-Cookie", "XSRF-TOKEN=tok%2Fen; Path=/; SameSite=Strict");
                }

                return status;
            case ("GET", _) when route.StartsWith("user/jellyfin/", StringComparison.Ordinal):
                return Users.TryGetValue(route["user/jellyfin/".Length..], out var id)
                    ? Answer(HttpStatusCode.OK, $$"""{"id":{{id}},"displayName":"Someone"}""")
                    : Answer(HttpStatusCode.NotFound, """{"message":"User not found."}""");
            case ("GET", "settings/jellyfin/users"):
                return HasNoJellyfin
                    ? Answer(HttpStatusCode.InternalServerError, """{"message":"Jellyfin isn't set up."}""")
                    : Answer(HttpStatusCode.OK, JsonSerializer.Serialize(JellyfinUsers.Select(user => new { id = user, username = "someone" })));
            case ("POST", "user/import-from-jellyfin") when Csrf(recorded):
                using (var document = JsonDocument.Parse(body!))
                {
                    foreach (var user in document.RootElement.GetProperty("jellyfinUserIds").EnumerateArray())
                    {
                        // As Seerr's import, which makes someone of an identifier its Jellyfin doesn't list too.
                        Users.TryAdd(user.GetString()!, NextUserId++);
                    }
                }

                return Answer(HttpStatusCode.Created, "[]");
            case ({ } method, _) when method != "GET" && !Csrf(recorded):
                return Answer(HttpStatusCode.Forbidden, """{"message":"invalid csrf token"}""");
            default:
                var atOnce = Interlocked.Increment(ref _answering);
                lock (_requests)
                {
                    MostAtOnce = Math.Max(MostAtOnce, atOnce);
                }

                try
                {
                    if (Holding is { } holding)
                    {
                        await holding.WaitAsync(cancellationToken);
                    }

                    return Answers.TryGetValue($"{request.Method.Method} {route}", out var answer)
                        ? Answer(answer.Status, answer.Body)
                        : Answer(HttpStatusCode.NotFound, """{"message":"Not found."}""");
                }
                finally
                {
                    Interlocked.Decrement(ref _answering);
                }
        }
    }

    private bool Csrf(Recorded request) =>
        !ProtectsAgainstCsrf
        || (request.Headers.TryGetValue("Cookie", out var cookie) && cookie == "_csrf=s%3Asecret"
            && request.Headers.TryGetValue("X-XSRF-TOKEN", out var token) && token == "tok/en");

    private static HttpResponseMessage Answer(HttpStatusCode status, string body) => new(status)
    {
        Content = new StringContent(body, Encoding.UTF8, "application/json"),
    };

    public sealed record Recorded(string Method, string PathAndQuery, Dictionary<string, string> Headers, string? Body);
}
