using System.Globalization;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>
/// A clip of a movie or show with no trailer to download, as long as a trailer, cut from a fixed share of
/// the way in with the server's own ffmpeg, and encoded as the downloaded trailers are, so apps play either
/// alike. It goes in the item's <c>clips</c> folder, where Jellyfin finds it as a clip of the item, not as
/// its trailer.
/// </summary>
internal static class Clips
{
    /// <summary>The item's folder a clip goes in.</summary>
    public const string FolderName = "clips";

    /// <summary>The clip's name in its folder.</summary>
    public const string FileName = "Clip.mp4";

    /// <summary>How far into the movie, or the show's first episode, the clip starts.</summary>
    public const double StartShare = 0.25;

    /// <summary>How long a clip is: about a trailer's length.</summary>
    public static readonly TimeSpan Length = TimeSpan.FromMinutes(2);

    /// <summary>The shortest a video can be to have a clip made of it.</summary>
    public static readonly TimeSpan ShortestRuntime = TimeSpan.FromMinutes(1);

    /// <summary>
    /// How long ffmpeg may take before it's stopped: decoding 4K HEVC in software, and tone-mapping it, can
    /// take several times the clip's length on a small server.
    /// </summary>
    public static readonly TimeSpan Timeout = TimeSpan.FromMinutes(30);

    /// <summary>
    /// Within 1920 by 1080, keeping the picture's shape and never enlarging it, as a streamed trailer that's
    /// encoded is too.
    /// </summary>
    public const string Scale = @"scale=w=min(1920\,iw):h=min(1080\,ih):force_original_aspect_ratio=decrease:force_divisible_by=2";

    /// <summary>Where the clip starts in a video, and how long it is, else null for a video too short.</summary>
    /// <param name="runtime">How long the video plays.</param>
    /// <returns>Its start and length.</returns>
    public static (TimeSpan Start, TimeSpan Length)? Span(TimeSpan runtime)
    {
        if (runtime < ShortestRuntime)
        {
            return null;
        }

        var start = runtime * StartShare;
        var rest = runtime - start;
        return (start, rest < Length ? rest : Length);
    }

    /// <summary>Why no clip can be made of a source, else null.</summary>
    /// <param name="source">What it'd be cut from.</param>
    /// <param name="toneMapping">How the server tone-maps HDR, else null where its ffmpeg can't.</param>
    /// <returns>Why not, for the log.</returns>
    public static string? Obstacle(ClipSource source, ToneMapping? toneMapping)
    {
        if (Span(source.Runtime) is null)
        {
            return "it's shorter than a minute";
        }

        if (source.DynamicRange != ClipDynamicRange.Sdr && toneMapping is null)
        {
            return "it's HDR, and the server's ffmpeg has no tonemapx to make SDR of it with, as jellyfin-ffmpeg has";
        }

        return null;
    }

    /// <summary>
    /// ffmpeg's arguments to cut the clip from <paramref name="source"/> into <paramref name="output"/>:
    /// cropped to the picture between any black bars, H.264 within 1080p and stereo AAC in MP4, starting to
    /// play at once, HDR tone-mapped into SDR as the server's own transcodes are (Jellyfin's software chain:
    /// the source's colors set, scaled, then tonemapx).
    /// </summary>
    /// <param name="source">What it's cut from, with no <see cref="Obstacle"/>.</param>
    /// <param name="output">The MP4 to make.</param>
    /// <param name="toneMapping">How the server tone-maps HDR.</param>
    /// <param name="crop">The picture between its black bars, else null with none.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> Arguments(ClipSource source, string output, ToneMapping? toneMapping, PictureCrop? crop = null)
    {
        var (start, length) = Span(source.Runtime) ?? throw new ArgumentException("The source is too short for a clip", nameof(source));
        var picture = source.DynamicRange switch
        {
            ClipDynamicRange.Sdr => $"{Scale},format=yuv420p",
            _ => $"{SourceColors(source.DynamicRange)},{Scale},{ToneMap(toneMapping ?? throw new ArgumentException("HDR needs tone mapping", nameof(toneMapping)))}",
        };
        if (crop is not null)
        {
            picture = $"{crop.Filter},{picture}";
        }

        List<string> arguments =
        [
            "-hide_banner",
            "-nostdin",
            "-loglevel", "error",
            "-ss", Seconds(start),
            "-t", Seconds(length),
            "-i", source.Path,
            "-map", $"0:{source.VideoStream}",
        ];
        if (source.AudioStream is { } audio)
        {
            arguments.AddRange(["-map", $"0:{audio}"]);
        }

        arguments.AddRange(
        [
            "-map_metadata", "-1",
            "-map_chapters", "-1",
            "-vf", picture,
            "-c:v", "libx264",
            "-preset", "fast",
            "-crf", "20",
            "-profile:v", "high",
        ]);
        arguments.AddRange(source.AudioStream is null ? ["-an"] : ["-c:a", "aac", "-b:a", "160k", "-ac", "2"]);
        arguments.AddRange(["-movflags", "+faststart", "-f", "mp4", "-y", output]);
        return arguments;
    }

    // As Jellyfin's GetInputHdrParam: HLG where the stream says so, else PQ.
    private static string SourceColors(ClipDynamicRange range) => range == ClipDynamicRange.Hlg
        ? "setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc"
        : "setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc";

    // As Jellyfin's software tone mapping, from the server's settings.
    private static string ToneMap(ToneMapping toneMapping)
    {
        var filter = string.Create(
            CultureInfo.InvariantCulture,
            $"tonemapx=tonemap={toneMapping.Algorithm}:desat={toneMapping.Desat}:peak={toneMapping.Peak}:t=bt709:m=bt709:p=bt709:format=yuv420p");
        if (toneMapping.Param != 0)
        {
            filter += string.Create(CultureInfo.InvariantCulture, $":param={toneMapping.Param}");
        }

        if (toneMapping.Range is "tv" or "pc")
        {
            filter += $":range={toneMapping.Range}";
        }

        return filter;
    }

    private static string Seconds(TimeSpan time) => time.TotalSeconds.ToString("0.###", CultureInfo.InvariantCulture);
}
