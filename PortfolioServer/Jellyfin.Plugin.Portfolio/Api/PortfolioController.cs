using System.Net.Mime;
using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Trailers;
using Jellyfin.Plugin.Portfolio.Web;
using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.Portfolio.Api;

/// <summary>What the plugin offers, for the app to tell whether the server has it.</summary>
/// <param name="Version">The plugin's version.</param>
/// <param name="Features">What it offers: <c>TrailerStreams</c> while the admin has it on, and <c>Seerr</c> and
/// <c>TitleChecks</c> while the admin has set up a Seerr, which the apps reach through the server, and which the
/// server asks whether titles are adult content and movies out at home (<see cref="SeerrController"/>), and
/// <c>HomeRows</c> while the server makes everyone's Home rows (<see cref="HomeRowsService"/>).</param>
public sealed record PortfolioInfo(string Version, IReadOnlyList<string> Features);

/// <summary>Where showing Portfolio's rows on the web's Home has got to (<see cref="WebHomeStatus"/>).</summary>
/// <param name="Status">Its name.</param>
public sealed record WebHomeStatusAnswer(string Status);

/// <summary>
/// The plugin's API, for Portfolio's app, under <c>/Portfolio</c>, for anyone signed in to the server as the
/// server's own API is (its default policy).
/// </summary>
[ApiController]
[Authorize]
[Route("Portfolio")]
public class PortfolioController : ControllerBase
{
    /// <summary>How long the playlist waits for a trailer to be ready to play, mine.</summary>
    internal static readonly TimeSpan PlaylistWait = TimeSpan.FromSeconds(30);

    private readonly TrailerStreams _trailers;
    private readonly SeerrConnection _seerr;
    private readonly HomeRowsService _homeRows;
    private readonly IAuthorizationContext _authorization;

    /// <summary>Initializes a new instance of the <see cref="PortfolioController"/> class.</summary>
    /// <param name="trailers">The trailers streamed on request.</param>
    /// <param name="seerr">The Seerr that goes with the server.</param>
    /// <param name="homeRows">Everyone's Home rows.</param>
    /// <param name="authorization">Says who is signed in.</param>
    public PortfolioController(TrailerStreams trailers, SeerrConnection seerr, HomeRowsService homeRows, IAuthorizationContext authorization)
    {
        _trailers = trailers;
        _seerr = seerr;
        _homeRows = homeRows;
        _authorization = authorization;
    }

    private static bool StreamsTrailers => Plugin.Instance?.Configuration.StreamsTrailers == true;

    private static bool MakesHomeRows => Plugin.Instance?.Configuration.MakesHomeRows == true;

    /// <summary>What the plugin offers.</summary>
    /// <response code="200">What it offers.</response>
    /// <returns>Its version and what it offers.</returns>
    [HttpGet("Info")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public ActionResult<PortfolioInfo> GetInfo() =>
        new PortfolioInfo(Plugin.Instance?.Version.ToString() ?? string.Empty, Features(StreamsTrailers, _seerr.IsConfigured, MakesHomeRows));

    /// <summary>What the plugin offers, by name.</summary>
    /// <param name="streamsTrailers">Whether the admin has trailer streams on.</param>
    /// <param name="hasSeerr">Whether the admin has set up a Seerr.</param>
    /// <param name="makesHomeRows">Whether the admin has the server make everyone's Home rows.</param>
    /// <returns>Their names.</returns>
    internal static IReadOnlyList<string> Features(bool streamsTrailers, bool hasSeerr, bool makesHomeRows = false) =>
    [
        .. streamsTrailers ? ["TrailerStreams"] : Array.Empty<string>(),
        .. hasSeerr ? ["Seerr", "TitleChecks"] : Array.Empty<string>(),
        .. makesHomeRows ? ["HomeRows"] : Array.Empty<string>(),
    ];

    /// <summary>
    /// The Home rows of whoever is signed in, after Continue Watching, which Portfolio's apps make themselves, ranked
    /// for them from what they watch, and kept by the server (<see cref="HomeRowsService"/>): <paramref name="limit"/>
    /// of them from <paramref name="startIndex"/>. The first page starts a Home, and the pages after it go on from it.
    /// </summary>
    /// <param name="startIndex">The first row's place, from 0.</param>
    /// <param name="limit">How many rows, at most 50.</param>
    /// <param name="seerr">Whether Seerr's titles and rows are in them, while the server has a Seerr and they have an
    /// account there.</param>
    /// <param name="hidesAdultContent">Whether adult content is left out of Seerr's titles.</param>
    /// <param name="cancellationToken">The app giving up.</param>
    /// <response code="200">The rows.</response>
    /// <response code="400">A start or limit below 0.</response>
    /// <response code="403">An API key, which is no one.</response>
    /// <response code="404">The server doesn't make Home's rows.</response>
    /// <returns>The rows, and whether there may be more.</returns>
    [HttpGet("Home/Rows")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<HomeRowsAnswer>> GetHomeRows(
        [FromQuery] int startIndex = 0,
        [FromQuery] int limit = HomeRowsService.FirstPageCount,
        [FromQuery] bool seerr = true,
        [FromQuery] bool hidesAdultContent = true,
        CancellationToken cancellationToken = default)
    {
        if (!MakesHomeRows)
        {
            return NotFound();
        }

        if (startIndex < 0 || limit < 0)
        {
            return BadRequest();
        }

        var signedIn = await _authorization.GetAuthorizationInfo(HttpContext).ConfigureAwait(false);
        if (signedIn.IsApiKey || signedIn.UserId == Guid.Empty)
        {
            return StatusCode(StatusCodes.Status403Forbidden);
        }

        var key = new HomeRowsKey(signedIn.UserId, seerr && _homeRows.HasSeerr, hidesAdultContent);
        return await _homeRows.AnswerAsync(key, startIndex, limit, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// The rows of the web's last visit of Home that have Seerr's titles in them, for Portfolio's script there, which
    /// lays those titles among the server's items Home Screen Sections draws in each (<see cref="WebHome"/>): each row's
    /// titles in order, the server's by their identifiers. None while the admin doesn't show Seerr's titles there.
    /// </summary>
    /// <param name="cancellationToken">The web giving up.</param>
    /// <response code="200">The rows.</response>
    /// <response code="403">An API key, which is no one.</response>
    /// <response code="404">The rows don't show on the web's Home.</response>
    /// <returns>The rows.</returns>
    [HttpGet("Home/WebRows")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<WebHomeAnswer>> GetWebHomeRows(CancellationToken cancellationToken = default)
    {
        var settings = WebHomeSettings.Current;
        if (!settings.IsOn)
        {
            return NotFound();
        }

        var signedIn = await _authorization.GetAuthorizationInfo(HttpContext).ConfigureAwait(false);
        if (signedIn.IsApiKey || signedIn.UserId == Guid.Empty)
        {
            return StatusCode(StatusCodes.Status403Forbidden);
        }

        if (!settings.ShowsSeerr || !_homeRows.HasSeerr)
        {
            return new WebHomeAnswer([]);
        }

        var page = await _homeRows.WebRowsAsync(WebHome.Key(signedIn.UserId, _homeRows.HasSeerr, settings.ShowsSeerr), 0, WebHome.SlotCount, cancellationToken).ConfigureAwait(false);
        return WebHome.Answer(page.Rows);
    }

    /// <summary>Where showing the rows on the web's Home has got to, for the plugin's page in the dashboard.</summary>
    /// <response code="200">Where it has got to.</response>
    /// <returns>Where it has got to.</returns>
    [HttpGet("Home/WebStatus")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public ActionResult<WebHomeStatusAnswer> GetWebHomeStatus() =>
        new WebHomeStatusAnswer((WebHomeStartup.Current?.Status() ?? WebHome.Status).ToString());

    /// <summary>
    /// Portfolio's script for the web's Home, which File Transformation puts in the web client's page: it lays Seerr's
    /// titles among the server's items in Portfolio's rows, and requests them. For anyone, as a page's scripts are
    /// fetched before anyone has signed in; it holds nothing of anyone's.
    /// </summary>
    /// <response code="200">The script.</response>
    /// <returns>The script.</returns>
    [HttpGet("Web/HomeRows.js")]
    [AllowAnonymous]
    [Produces("application/javascript")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public ActionResult GetWebHomeScript()
    {
        var script = typeof(WebHome).Assembly.GetManifestResourceStream($"{typeof(WebHome).Namespace}.homeRows.js");
        if (script is null)
        {
            return NotFound();
        }

        Response.Headers.CacheControl = "public, max-age=86400";
        return File(script, "application/javascript; charset=utf-8");
    }

    /// <summary>
    /// Starts streaming a trailer on YouTube, if it isn't kept or streaming already, so it's ready by the time
    /// it's played: as focus rests on a title, say.
    /// </summary>
    /// <param name="videoId">The trailer's YouTube video ID, as Seerr's details give it.</param>
    /// <param name="subtitleLanguage">The language to fetch its captions in too, as the server names it, such as
    /// <c>spa</c>, else none.</param>
    /// <response code="200">Where it has got to.</response>
    /// <response code="400">That isn't a YouTube video ID.</response>
    /// <response code="404">The admin has turned trailer streams off.</response>
    /// <returns>Where it has got to.</returns>
    [HttpPost("Trailers/{videoId}/Prepare")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public ActionResult<TrailerStreamStatus> PrepareTrailer([FromRoute] string videoId, [FromQuery] string? subtitleLanguage = null)
    {
        if (!StreamsTrailers)
        {
            return NotFound();
        }

        if (!TrailerStreams.IsVideoId(videoId))
        {
            return BadRequest();
        }

        var status = _trailers.Start(videoId);
        if (subtitleLanguage is not null && status.State is TrailerStreamState.Preparing or TrailerStreamState.Ready)
        {
            // Fetched once it's been looked up, so they're there by the time it plays.
            _ = _trailers.CaptionsAsync(videoId, subtitleLanguage, CancellationToken.None);
        }

        return status;
    }

    /// <summary>
    /// A trailer's captions in a language, as SRT, fetched from YouTube once it's been looked up as it's streamed:
    /// ones someone uploaded, else YouTube's own, made by speech recognition or translated by machine.
    /// </summary>
    /// <param name="videoId">The trailer's YouTube video ID.</param>
    /// <param name="language">The language, as the server names it, such as <c>spa</c>.</param>
    /// <param name="cancellationToken">The player giving up.</param>
    /// <response code="200">The captions.</response>
    /// <response code="404">YouTube has none in that language, they couldn't be fetched, the trailer isn't streaming or
    /// kept, or the admin has turned trailer streams off.</response>
    /// <returns>The captions.</returns>
    [HttpGet("Trailers/{videoId}/Subtitles/{language}.srt")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult> GetTrailerSubtitles([FromRoute] string videoId, [FromRoute] string language, CancellationToken cancellationToken)
    {
        if (!StreamsTrailers)
        {
            return NotFound();
        }

        string? path;
        try
        {
            path = await _trailers.CaptionsAsync(videoId, language, cancellationToken).WaitAsync(PlaylistWait, cancellationToken).ConfigureAwait(false);
        }
        catch (TimeoutException)
        {
            path = null;
        }

        return path is null ? NotFound() : PhysicalFile(path, "application/x-subrip; charset=utf-8");
    }

    /// <summary>
    /// A trailer on YouTube as an HLS playlist, starting it if it isn't kept or streaming already, once the player
    /// can start on it.
    /// </summary>
    /// <param name="videoId">The trailer's YouTube video ID.</param>
    /// <param name="cancellationToken">The player giving up.</param>
    /// <response code="200">The playlist.</response>
    /// <response code="400">That isn't a YouTube video ID.</response>
    /// <response code="404">YouTube won't give it, or the admin has turned trailer streams off.</response>
    /// <response code="502">It couldn't be streamed.</response>
    /// <response code="503">The server is busy streaming trailers, or YouTube turned it away lately.</response>
    /// <response code="504">It wasn't ready in time.</response>
    /// <returns>The playlist.</returns>
    [HttpGet("Trailers/{videoId}/stream.m3u8")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    [ProducesResponseType(StatusCodes.Status502BadGateway)]
    [ProducesResponseType(StatusCodes.Status503ServiceUnavailable)]
    [ProducesResponseType(StatusCodes.Status504GatewayTimeout)]
    public async Task<ActionResult> GetTrailerPlaylist([FromRoute] string videoId, CancellationToken cancellationToken)
    {
        if (!StreamsTrailers)
        {
            return NotFound();
        }

        if (!TrailerStreams.IsVideoId(videoId))
        {
            return BadRequest();
        }

        var status = await _trailers.WaitUntilPlayableAsync(videoId, PlaylistWait, cancellationToken).ConfigureAwait(false);
        if (status.State != TrailerStreamState.Ready || _trailers.Playlist(videoId, Request.QueryString.Value ?? string.Empty) is not { } playlist)
        {
            return StatusCode(StatusCodeFor(status.State));
        }

        // It grows until it's all there, so the player asks for it again.
        Response.Headers.CacheControl = "no-cache";
        return Content(playlist, "application/vnd.apple.mpegurl");
    }

    /// <summary>A file of a trailer's HLS stream: its init segment, or a segment.</summary>
    /// <param name="videoId">The trailer's YouTube video ID.</param>
    /// <param name="file">The file, as its playlist names it.</param>
    /// <response code="200">The file.</response>
    /// <response code="404">It isn't there.</response>
    /// <returns>The file.</returns>
    [HttpGet("Trailers/{videoId}/{file}")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public ActionResult GetTrailerFile([FromRoute] string videoId, [FromRoute] string file)
    {
        if (!StreamsTrailers || _trailers.StreamFile(videoId, file) is not { } path)
        {
            return NotFound();
        }

        return PhysicalFile(path, file.EndsWith(".mp4", StringComparison.Ordinal) ? "video/mp4" : "video/iso.segment");
    }

    /// <summary>The HTTP status for a trailer that isn't ready.</summary>
    /// <param name="state">Where it has got to.</param>
    /// <returns>The status.</returns>
    internal static int StatusCodeFor(TrailerStreamState state) => state switch
    {
        TrailerStreamState.Unavailable => StatusCodes.Status404NotFound,
        TrailerStreamState.Busy or TrailerStreamState.Blocked => StatusCodes.Status503ServiceUnavailable,
        TrailerStreamState.Preparing => StatusCodes.Status504GatewayTimeout,
        _ => StatusCodes.Status502BadGateway,
    };
}
