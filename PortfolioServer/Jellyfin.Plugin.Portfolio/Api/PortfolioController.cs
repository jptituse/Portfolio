using System.Net.Mime;
using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.Portfolio.Api;

/// <summary>What the plugin offers, for the app to tell whether the server has it.</summary>
/// <param name="Version">The plugin's version.</param>
/// <param name="Features">What it offers: <c>TrailerStreams</c> while the admin has it on.</param>
public sealed record PortfolioInfo(string Version, IReadOnlyList<string> Features);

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

    /// <summary>Initializes a new instance of the <see cref="PortfolioController"/> class.</summary>
    /// <param name="trailers">The trailers streamed on request.</param>
    public PortfolioController(TrailerStreams trailers) => _trailers = trailers;

    private static bool StreamsTrailers => Plugin.Instance?.Configuration.StreamsTrailers == true;

    /// <summary>What the plugin offers.</summary>
    /// <response code="200">What it offers.</response>
    /// <returns>Its version and what it offers.</returns>
    [HttpGet("Info")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public ActionResult<PortfolioInfo> GetInfo() =>
        new PortfolioInfo(
            Plugin.Instance?.Version.ToString() ?? string.Empty,
            StreamsTrailers ? ["TrailerStreams"] : []);

    /// <summary>
    /// Starts streaming a trailer on YouTube, if it isn't kept or streaming already, so it's ready by the time
    /// it's played: as focus rests on a title, say.
    /// </summary>
    /// <param name="videoId">The trailer's YouTube video ID, as Seerr's details give it.</param>
    /// <response code="200">Where it has got to.</response>
    /// <response code="400">That isn't a YouTube video ID.</response>
    /// <response code="404">The admin has turned trailer streams off.</response>
    /// <returns>Where it has got to.</returns>
    [HttpPost("Trailers/{videoId}/Prepare")]
    [Produces(MediaTypeNames.Application.Json)]
    [ProducesResponseType(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public ActionResult<TrailerStreamStatus> PrepareTrailer([FromRoute] string videoId)
    {
        if (!StreamsTrailers)
        {
            return NotFound();
        }

        return TrailerStreams.IsVideoId(videoId) ? _trailers.Start(videoId) : BadRequest();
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
