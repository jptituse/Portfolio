using System.Text.Json;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>What became of a downloaded trailer's picture.</summary>
public enum TrailerConversionOutcome
{
    /// <summary>It's left as it came: H.264 already with no black bars, or HDR, which the conversion would wash out.</summary>
    Kept,

    /// <summary>The server made it H.264 without its black bars.</summary>
    Converted,

    /// <summary>ffprobe or ffmpeg couldn't, so it's left as it came.</summary>
    Failed,
}

/// <summary>
/// A downloaded trailer made H.264 at the size it came, with the server's own ffmpeg, so an Apple TV decodes
/// it in hardware (the owner's call). YouTube offers H.264 up to 1080p, and its 4K as VP9 or AV1, which
/// Portfolio's Apple TV app decodes in software on every core, and Home's motion suffered while one played.
/// An Apple TV 4K decodes H.264 up to 2160p at 60 fps in hardware. Black bars burned into its picture are
/// cropped away as it's encoded (<see cref="BlackBars"/>), so an H.264 trailer with bars is encoded too.
/// </summary>
internal static class TrailerConversion
{
    /// <summary>The codec a trailer must be to be left as it is.</summary>
    public const string PlayableCodec = "h264";

    /// <summary>
    /// How long ffmpeg may take before it's stopped: encoding 4K in software can take several times a
    /// trailer's length on a small server. Mine.
    /// </summary>
    public static readonly TimeSpan Timeout = TimeSpan.FromMinutes(60);

    /// <summary>How long ffprobe may take to read a trailer's streams.</summary>
    public static readonly TimeSpan ProbeTimeout = TimeSpan.FromMinutes(1);

    private static readonly HashSet<string> _hdrTransfers = new(StringComparer.Ordinal) { "smpte2084", "arib-std-b67" };

    /// <summary>ffprobe's arguments to say <paramref name="file"/>'s length and each of its streams' codec, as JSON.</summary>
    /// <param name="file">The trailer.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> ProbeArguments(string file) =>
    [
        "-v", "error",
        "-show_entries", "stream=codec_type,codec_name,color_transfer,width,height:format=duration",
        "-of", "json",
        "-i", file,
    ];

    /// <summary>A trailer's first picture and sound, from what ffprobe said, else null where it can't be read.</summary>
    /// <param name="json">ffprobe's answer to <see cref="ProbeArguments"/>.</param>
    /// <returns>Its streams.</returns>
    public static TrailerProbe? Probe(string json)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            if (!document.RootElement.TryGetProperty("streams", out var streams) || streams.ValueKind != JsonValueKind.Array)
            {
                return null;
            }

            string? video = null, audio = null, transfer = null;
            int width = 0, height = 0;
            foreach (var stream in streams.EnumerateArray())
            {
                var type = Text(stream, "codec_type");
                if (type == "video" && video is null)
                {
                    video = Text(stream, "codec_name");
                    transfer = Text(stream, "color_transfer");
                    width = Number(stream, "width");
                    height = Number(stream, "height");
                }
                else if (type == "audio" && audio is null)
                {
                    audio = Text(stream, "codec_name");
                }
            }

            // ffprobe gives the length as text: "150.500000".
            TimeSpan? duration = document.RootElement.TryGetProperty("format", out var format)
                && Text(format, "duration") is { } seconds
                && double.TryParse(seconds, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var value)
                && value > 0
                    ? TimeSpan.FromSeconds(value)
                    : null;
            return video is null ? null : new TrailerProbe(video, audio, transfer is not null && _hdrTransfers.Contains(transfer), width, height, duration);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// ffmpeg's arguments to make <paramref name="input"/> H.264 into <paramref name="output"/>, at the size it
    /// came less any black bars: High profile in 8 bits, about as good to look at as the clips (CRF 20, at most
    /// 25 Mbps), quickly (<c>veryfast</c>, as 4K is four times a clip's pixels), its sound kept where it's AAC
    /// and made AAC otherwise, in MP4 that starts to play at once. The numbers are mine.
    /// </summary>
    /// <param name="input">The trailer as it came.</param>
    /// <param name="output">The MP4 to make.</param>
    /// <param name="streams">The trailer's streams.</param>
    /// <param name="crop">The picture between its black bars, else null with none.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> Arguments(string input, string output, TrailerProbe streams, PictureCrop? crop = null)
    {
        List<string> arguments =
        [
            "-hide_banner",
            "-nostdin",
            "-loglevel", "error",
            "-i", input,
            "-map", "0:v:0",
            "-map", "0:a:0?",
            "-vf", crop is null ? "format=yuv420p" : $"{crop.Filter},format=yuv420p",
            "-c:v", "libx264",
            "-preset", "veryfast",
            "-crf", "20",
            "-maxrate", "25M",
            "-bufsize", "50M",
            "-profile:v", "high",
        ];
        arguments.AddRange(streams.Audio is "aac" or null ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"]);
        arguments.AddRange(["-movflags", "+faststart", "-f", "mp4", "-y", output]);
        return arguments;
    }

    private static int Number(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number) ? number : 0;

    private static string? Text(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;
}

/// <summary>A trailer's first picture and sound, as ffprobe reads them.</summary>
/// <param name="Video">Its picture's codec.</param>
/// <param name="Audio">Its sound's codec, else null for one without.</param>
/// <param name="IsHdr">Whether its picture is HDR, by its transfer.</param>
/// <param name="Width">Its picture's width, else 0 where ffprobe doesn't say.</param>
/// <param name="Height">Its picture's height, else 0 where ffprobe doesn't say.</param>
/// <param name="Duration">How long it is, else null where ffprobe doesn't say.</param>
internal sealed record TrailerProbe(string Video, string? Audio, bool IsHdr, int Width = 0, int Height = 0, TimeSpan? Duration = null)
{
    /// <summary>Gets a value indicating whether it's left as it came whatever its bars: HDR.</summary>
    public bool IsKeptAnyway => IsHdr;

    /// <summary>Whether it's left as it came: H.264 with no black bars, or HDR.</summary>
    /// <param name="crop">The picture between its bars, else null with none.</param>
    /// <returns>Whether it is.</returns>
    public bool IsKept(PictureCrop? crop) => IsKeptAnyway || (Video == TrailerConversion.PlayableCodec && crop is null);
}
