using System.Net.Mime;
using Jellyfin.Plugin.Portfolio.Seerr;
using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.Portfolio.Api;

/// <summary>
/// Seerr's API, as the Seerr the admin set up for the server answers it, for Portfolio's apps, under
/// <c>/Portfolio/Seerr/api/v1</c>: each request goes on to Seerr as whoever is signed in to the server, as
/// their own Seerr account (<see cref="SeerrConnection"/>), so the apps reach Seerr with their sign-in to the
/// server alone. Only the routes the apps ask are passed on (<see cref="SeerrRoutes"/>), with their query and
/// body, and only Seerr's status and body come back, never its cookies.
/// </summary>
[ApiController]
[Authorize]
[Route("Portfolio/Seerr")]
public class SeerrController : ControllerBase
{
    /// <summary>The most a request's body may be, mine: a request with its seasons is well under a kilobyte.</summary>
    internal const int MaximumBodyLength = 64 * 1024;

    /// <summary>What the plugin answers, under <c>error</c>, for someone with no Seerr account, who couldn't be
    /// given one.</summary>
    internal const string NoAccount = "NoSeerrAccount";

    /// <summary>The most titles one ask of <see cref="Check"/> may name, mine: a page of Seerr's lists is 20.</summary>
    internal const int MaximumChecks = 200;

    private readonly SeerrConnection _seerr;
    private readonly TitleChecks _checks;
    private readonly IAuthorizationContext _authorization;

    /// <summary>Initializes a new instance of the <see cref="SeerrController"/> class.</summary>
    /// <param name="seerr">The Seerr that goes with the server.</param>
    /// <param name="checks">Says whether titles are adult content, and whether movies are out at home.</param>
    /// <param name="authorization">Says who is signed in.</param>
    public SeerrController(SeerrConnection seerr, TitleChecks checks, IAuthorizationContext authorization)
    {
        _seerr = seerr;
        _checks = checks;
        _authorization = authorization;
    }

    /// <summary>
    /// Whether each title is adult content, and whether each movie is out to watch at home, as Portfolio's rules
    /// decide them, from each title's details on Seerr, kept for everyone on the server (<see cref="TitleChecks"/>):
    /// for leaving them out of what the apps suggest and find, in one ask a list. A title it couldn't find out about
    /// says nothing, and is asked again later.
    /// </summary>
    /// <param name="request">The titles, movies and shows by their IDs on TMDb.</param>
    /// <param name="cancellationToken">The app giving up.</param>
    /// <response code="200">What's said of each, in their order.</response>
    /// <response code="400">More than <see cref="MaximumChecks"/> titles, or one that isn't a movie or a show on TMDb.</response>
    /// <response code="404">Seerr isn't set up for the server.</response>
    /// <returns>What's said of each.</returns>
    [HttpPost("Checks")]
    [Consumes(MediaTypeNames.Application.Json)]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<TitleChecksAnswer>> Check([FromBody] TitleChecksRequest request, CancellationToken cancellationToken)
    {
        if (!_seerr.IsConfigured)
        {
            return NotFound();
        }

        if (request.Titles is not { Count: <= MaximumChecks } titles)
        {
            return BadRequest();
        }

        var keys = new List<TitleKey>(titles.Count);
        foreach (var title in titles)
        {
            TitleKind? kind = title.Kind?.ToUpperInvariant() switch
            {
                "MOVIE" => TitleKind.Movie,
                "SHOW" => TitleKind.Show,
                _ => null,
            };
            if (kind is null || title.TmdbId <= 0)
            {
                return BadRequest();
            }

            keys.Add(new TitleKey(kind.Value, title.TmdbId));
        }

        return new TitleChecksAnswer(await _checks.CheckAsync(keys, cancellationToken).ConfigureAwait(false));
    }

    /// <summary>Passes a request on to Seerr as whoever is signed in, as their own Seerr account.</summary>
    /// <param name="path">The route under Seerr's <c>/api/v1</c>, such as <c>movie/603</c>.</param>
    /// <param name="cancellationToken">The app giving up.</param>
    /// <response code="200">Seerr's answer, with its status.</response>
    /// <response code="403">Someone signed in with the server's API key, or with no Seerr account, which the
    /// plugin couldn't give them; else Seerr's own answer.</response>
    /// <response code="404">Seerr isn't set up for the server, or that route isn't passed on.</response>
    /// <response code="413">The body is too large.</response>
    /// <response code="502">Seerr couldn't be reached.</response>
    /// <returns>Seerr's answer.</returns>
    [HttpGet("api/v1/{**path}")]
    [HttpPost("api/v1/{**path}")]
    [HttpPut("api/v1/{**path}")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    [ProducesResponseType(StatusCodes.Status413PayloadTooLarge)]
    [ProducesResponseType(StatusCodes.Status502BadGateway)]
    public async Task<ActionResult> Forward([FromRoute] string path, CancellationToken cancellationToken)
    {
        if (!_seerr.IsConfigured || !SeerrRoutes.IsAllowed(Request.Method, path))
        {
            return NotFound();
        }

        // Never as Seerr's admin: someone signed in with the server's own API key is nobody in particular.
        var signedIn = await _authorization.GetAuthorizationInfo(HttpContext).ConfigureAwait(false);
        if (signedIn.IsApiKey || signedIn.UserId == Guid.Empty)
        {
            return Failure(StatusCodes.Status403Forbidden, NoAccount);
        }

        byte[]? body = null;
        if (!HttpMethods.IsGet(Request.Method))
        {
            body = await ReadBody(cancellationToken).ConfigureAwait(false);
            if (body is null)
            {
                return Failure(StatusCodes.Status413PayloadTooLarge, "TooLarge");
            }
        }

        try
        {
            if (await _seerr.AccountOfAsync(signedIn.UserId, cancellationToken).ConfigureAwait(false) is not { } account)
            {
                return Failure(StatusCodes.Status403Forbidden, NoAccount);
            }

            var pathAndQuery = path + ForwardedQuery(Request.QueryString.Value);
            var method = new HttpMethod(Request.Method.ToUpperInvariant());
            using var answer = await _seerr.SendAsync(method, pathAndQuery, body, Request.ContentType, account, cancellationToken).ConfigureAwait(false);
            return new ContentResult
            {
                StatusCode = (int)answer.StatusCode,
                Content = await answer.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false),
                ContentType = answer.Content.Headers.ContentType?.ToString() ?? MediaTypeNames.Application.Json,
            };
        }
        catch (SeerrUnavailableException)
        {
            return Failure(StatusCodes.Status502BadGateway, "SeerrUnavailable");
        }
    }

    /// <summary>
    /// A request's query as it came, raw, so Seerr reads it as the app encoded it, without the server's own
    /// sign-in (<c>ApiKey</c> or <c>api_key</c>), which isn't Seerr's.
    /// </summary>
    /// <param name="query">The query, with its leading <c>?</c>, if any.</param>
    /// <returns>The query to pass on, with its leading <c>?</c>, else empty.</returns>
    internal static string ForwardedQuery(string? query)
    {
        if (string.IsNullOrEmpty(query) || query == "?")
        {
            return string.Empty;
        }

        var kept = query.TrimStart('?').Split('&').Where(pair =>
        {
            var name = Uri.UnescapeDataString(pair.Split('=', 2)[0]);
            return pair.Length > 0
                && !name.Equals("ApiKey", StringComparison.OrdinalIgnoreCase)
                && !name.Equals("api_key", StringComparison.OrdinalIgnoreCase);
        }).ToList();
        return kept.Count == 0 ? string.Empty : "?" + string.Join('&', kept);
    }

    /// <summary>What a request carries, unless it's larger than <see cref="MaximumBodyLength"/>.</summary>
    private async Task<byte[]?> ReadBody(CancellationToken cancellationToken)
    {
        if (Request.ContentLength > MaximumBodyLength)
        {
            return null;
        }

        using var body = new MemoryStream();
        var buffer = new byte[8192];
        int read;
        while ((read = await Request.Body.ReadAsync(buffer, cancellationToken).ConfigureAwait(false)) > 0)
        {
            if (body.Length + read > MaximumBodyLength)
            {
                return null;
            }

            body.Write(buffer, 0, read);
        }

        return body.ToArray();
    }

    /// <summary>A failure of the plugin's own, as Seerr words one: under <c>error</c>.</summary>
    private static ContentResult Failure(int status, string error) => new()
    {
        StatusCode = status,
        Content = $"{{\"error\":\"{error}\"}}",
        ContentType = MediaTypeNames.Application.Json + "; charset=utf-8",
    };
}

/// <summary>What an app asks of <see cref="SeerrController.Check"/>: the titles.</summary>
public sealed class TitleChecksRequest
{
    /// <summary>Gets or sets the titles.</summary>
    public IReadOnlyList<TitleCheckRequest>? Titles { get; set; }
}

/// <summary>A title an app asks about.</summary>
public sealed class TitleCheckRequest
{
    /// <summary>Gets or sets its kind: <c>Movie</c> or <c>Show</c>.</summary>
    public string? Kind { get; set; }

    /// <summary>Gets or sets its ID on TMDb.</summary>
    public int TmdbId { get; set; }
}

/// <summary>What <see cref="SeerrController.Check"/> answers.</summary>
/// <param name="Titles">What's said of each title, in the order asked.</param>
public sealed record TitleChecksAnswer(IReadOnlyList<TitleCheck> Titles);
