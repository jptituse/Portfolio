using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>Where ffmpeg reads one of a video's streams on YouTube, as yt-dlp found it.</summary>
/// <param name="Url">The stream, on YouTube's video servers, made for the server's address only and for some hours.</param>
/// <param name="Headers">The HTTP headers yt-dlp would send with it.</param>
/// <param name="VideoCodec">Its picture's codec, as yt-dlp names it ("avc1.640028"), "none" for none, else null where yt-dlp doesn't know.</param>
/// <param name="AudioCodec">Its sound's codec, as yt-dlp names it ("mp4a.40.2"), "none" for none, else null where yt-dlp doesn't know.</param>
/// <param name="Width">Its picture's width, else 0 where yt-dlp doesn't say.</param>
/// <param name="Height">Its picture's height, else 0 where yt-dlp doesn't say.</param>
internal sealed record TrailerStreamInput(string Url, IReadOnlyDictionary<string, string> Headers, string? VideoCodec, string? AudioCodec, int Width = 0, int Height = 0)
{
    /// <summary>Gets a value indicating whether it may have a picture.</summary>
    public bool HasVideo => VideoCodec != "none";

    /// <summary>Gets a value indicating whether it may have sound.</summary>
    public bool HasAudio => AudioCodec != "none";
}

/// <summary>
/// How the server streams a trailer on YouTube to the app: from where yt-dlp found its picture and sound, ffmpeg
/// reads them as they come and writes them in HLS, which the player opens before it's all there. H.264 and AAC,
/// which YouTube has up to 1080p for most videos, are kept as they are, so it costs the server next to nothing;
/// anything else is encoded into them, as is a picture with black bars burned in, cropped to what's between
/// them (<see cref="BlackBars"/>).
/// </summary>
/// <param name="Inputs">The picture's stream, then the sound's, else one with both.</param>
/// <param name="Duration">How long the video is, else null where yt-dlp doesn't say.</param>
internal sealed partial record TrailerStreamPlan(IReadOnlyList<TrailerStreamInput> Inputs, TimeSpan? Duration)
{
    /// <summary>The playlist ffmpeg writes, which the server hands the player.</summary>
    public const string PlaylistName = "stream.m3u8";

    /// <summary>What each HLS segment lasts at least, mine: two of them make the player's start.</summary>
    internal const int SegmentSeconds = 4;

    private const string InitName = "init.mp4";

    // Only what ffmpeg reads from the web, and a playlist's segments too: never a file of the server's.
    private const string Protocols = "https,http,tls,tcp,crypto";

    private static readonly HashSet<string> _protocols = new(StringComparer.Ordinal) { "https", "http", "m3u8", "m3u8_native" };

    /// <summary>Gets the stream with the picture.</summary>
    public TrailerStreamInput Video => Inputs.First(input => input.HasVideo);

    /// <summary>Gets the stream with the sound, else null for a video without.</summary>
    public TrailerStreamInput? Audio => Inputs.LastOrDefault(input => input.HasAudio);

    /// <summary>Gets a value indicating whether the picture is H.264, which is kept as it is.</summary>
    public bool CopiesVideo => IsCodec(Video.VideoCodec, "avc1", "h264");

    /// <summary>Gets a value indicating whether the sound is AAC, which is kept as it is.</summary>
    public bool CopiesAudio => IsCodec(Audio?.AudioCodec, "mp4a", "aac");

    /// <summary>Whether <paramref name="name"/> is a file ffmpeg writes for the stream: its init segment, or a segment.</summary>
    /// <param name="name">What the player asked for.</param>
    /// <returns>Whether it is.</returns>
    public static bool IsStreamFile(string name) => name == InitName || SegmentName().IsMatch(name);

    /// <summary>The plan from what yt-dlp's <c>--dump-json</c> printed (<see cref="YtDlp.LookupArguments"/>).</summary>
    /// <param name="json">What it printed.</param>
    /// <returns>The plan, else null where yt-dlp chose nothing ffmpeg can read: a stream in pieces of its own, say.</returns>
    public static TrailerStreamPlan? Parse(string json)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            var video = document.RootElement;
            var formats = video.TryGetProperty("requested_formats", out var requested) && requested.ValueKind == JsonValueKind.Array
                ? requested.EnumerateArray().ToList()
                : [video];
            var inputs = formats.Select(Input).ToList();
            if (inputs.Count == 0 || inputs.Any(input => input is null) || !inputs.Any(input => input!.HasVideo))
            {
                return null;
            }

            TimeSpan? duration = video.TryGetProperty("duration", out var seconds) && seconds.ValueKind == JsonValueKind.Number
                ? TimeSpan.FromSeconds(seconds.GetDouble())
                : null;
            return new TrailerStreamPlan(inputs!, duration);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// ffmpeg's options to read <paramref name="input"/> as yt-dlp found it: only from the web, with the
    /// headers yt-dlp gave, picking up where it left off if the connection drops.
    /// </summary>
    /// <param name="input">The stream.</param>
    /// <returns>The options, which go before its <c>-i</c>.</returns>
    public static IReadOnlyList<string> InputOptions(TrailerStreamInput input)
    {
        List<string> options = ["-protocol_whitelist", Protocols];
        if (input.Headers.TryGetValue("User-Agent", out var userAgent))
        {
            options.AddRange(["-user_agent", userAgent]);
        }

        var headers = input.Headers.Where(header => header.Key != "User-Agent").ToList();
        if (headers.Count > 0)
        {
            options.AddRange(["-headers", string.Concat(headers.Select(header => $"{header.Key}: {header.Value}\r\n"))]);
        }

        options.AddRange(["-reconnect", "1", "-reconnect_on_network_error", "1", "-reconnect_delay_max", "5"]);
        return options;
    }

    /// <summary>
    /// ffmpeg's arguments to write the stream in HLS into <paramref name="folder"/>, as it comes:
    /// <list type="bullet">
    /// <item>Each input read as <see cref="InputOptions"/> has it.</item>
    /// <item>H.264 and AAC kept as they are, else encoded into them as the clips are, the picture within 1080p
    /// with a keyframe at each segment's start; a picture with black bars is encoded too, cropped.</item>
    /// <item>Segments of fragmented MP4 a little over <see cref="SegmentSeconds"/> each, each written whole
    /// before the playlist lists it, the playlist growing until it's all there (an event playlist).</item>
    /// </list>
    /// </summary>
    /// <param name="folder">The trailer's folder in the cache, which is there and empty.</param>
    /// <param name="crop">The picture between its black bars, else null with none.</param>
    /// <returns>The arguments.</returns>
    public IReadOnlyList<string> FfmpegArguments(string folder, PictureCrop? crop = null)
    {
        List<string> arguments = ["-hide_banner", "-nostdin", "-loglevel", "error"];
        foreach (var input in Inputs)
        {
            arguments.AddRange(InputOptions(input));
            arguments.AddRange(["-i", input.Url]);
        }

        var video = Inputs.ToList().IndexOf(Video);
        arguments.AddRange(["-map", $"{video}:v:0"]);
        if (Audio is { } audio)
        {
            // Optional: a video yt-dlp couldn't tell has sound may have none.
            arguments.AddRange(["-map", $"{Inputs.ToList().IndexOf(audio)}:a:0?"]);
        }

        arguments.AddRange(["-map_metadata", "-1", "-map_chapters", "-1"]);
        arguments.AddRange(CopiesVideo && crop is null
            ? ["-c:v", "copy"]
            :
            [
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-profile:v", "high",
                "-vf", crop is null ? $"{Clips.Scale},format=yuv420p" : $"{crop.Filter},{Clips.Scale},format=yuv420p",
                "-force_key_frames", $"expr:gte(t,n_forced*{SegmentSeconds})",
            ]);
        arguments.AddRange(Audio is null ? ["-an"] : CopiesAudio ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "160k", "-ac", "2"]);
        arguments.AddRange(
        [
            "-f", "hls",
            "-hls_time", SegmentSeconds.ToString(CultureInfo.InvariantCulture),
            "-hls_list_size", "0",
            "-hls_playlist_type", "event",
            "-hls_segment_type", "fmp4",
            "-hls_fmp4_init_filename", InitName,
            "-hls_segment_filename", Path.Combine(folder, "segment%05d.m4s"),
            "-hls_flags", "temp_file+independent_segments",
            "-y", Path.Combine(folder, PlaylistName),
        ]);
        return arguments;
    }

    /// <summary>
    /// ffmpeg's playlist as the player gets it: told to start at the beginning, as a player starts a playlist
    /// that's still growing near its end otherwise, and with the query the player asked for it with on each of
    /// its files, so they're asked for signed in as it was, as Jellyfin's own HLS playlists do.
    /// </summary>
    /// <param name="playlist">ffmpeg's playlist.</param>
    /// <param name="query">The query the playlist was asked for with, from its "?", else empty.</param>
    /// <returns>The playlist for the player.</returns>
    public static string ForPlayer(string playlist, string query)
    {
        var lines = new StringBuilder();
        foreach (var line in playlist.Split('\n').Select(line => line.TrimEnd('\r')))
        {
            if (line.Length == 0)
            {
                continue;
            }

            if (line.StartsWith("#EXT-X-MAP:URI=\"", StringComparison.Ordinal))
            {
                lines.Append(CultureInfo.InvariantCulture, $"#EXT-X-MAP:URI=\"{InitName}{query}\"\n");
            }
            else if (!line.StartsWith('#') && IsStreamFile(line))
            {
                lines.Append(CultureInfo.InvariantCulture, $"{line}{query}\n");
            }
            else if (!line.StartsWith('#') || line.StartsWith("#EXT-X-START", StringComparison.Ordinal))
            {
                // Nothing ffmpeg would write, so nothing to hand on.
            }
            else
            {
                lines.Append(line).Append('\n');
                if (line == "#EXTM3U")
                {
                    lines.Append("#EXT-X-START:TIME-OFFSET=0\n");
                }
            }
        }

        return lines.ToString();
    }

    /// <summary>Whether the player can start on <paramref name="playlist"/>: two segments in it, or all of it.</summary>
    /// <param name="playlist">ffmpeg's playlist so far.</param>
    /// <returns>Whether it can.</returns>
    public static bool IsPlayable(string playlist) =>
        IsComplete(playlist)
        || playlist.Split('\n').Count(line => SegmentName().IsMatch(line.Trim())) >= 2;

    /// <summary>Whether <paramref name="playlist"/> lists all of the video.</summary>
    /// <param name="playlist">ffmpeg's playlist.</param>
    /// <returns>Whether it does.</returns>
    public static bool IsComplete(string playlist) => playlist.Contains("#EXT-X-ENDLIST", StringComparison.Ordinal);

    private static TrailerStreamInput? Input(JsonElement format)
    {
        var url = String(format, "url");
        var protocol = String(format, "protocol") ?? "https";
        if (url is null
            || !_protocols.Contains(protocol)
            || !Uri.TryCreate(url, UriKind.Absolute, out var uri)
            || (uri.Scheme != Uri.UriSchemeHttps && uri.Scheme != Uri.UriSchemeHttp))
        {
            return null;
        }

        Dictionary<string, string> headers = [];
        if (format.TryGetProperty("http_headers", out var given) && given.ValueKind == JsonValueKind.Object)
        {
            foreach (var header in given.EnumerateObject())
            {
                // Nothing that would end a header early in what ffmpeg sends.
                if (header.Value.ValueKind == JsonValueKind.String
                    && header.Value.GetString() is { } value
                    && !value.Contains('\r', StringComparison.Ordinal)
                    && !value.Contains('\n', StringComparison.Ordinal)
                    && HeaderName().IsMatch(header.Name))
                {
                    headers[header.Name] = value;
                }
            }
        }

        return new TrailerStreamInput(url, headers, String(format, "vcodec"), String(format, "acodec"), Number(format, "width"), Number(format, "height"));
    }

    private static int Number(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number) ? number : 0;

    private static string? String(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    private static bool IsCodec(string? codec, params string[] names) =>
        codec is not null && names.Any(name => codec.StartsWith(name, StringComparison.OrdinalIgnoreCase));

    [GeneratedRegex("^segment[0-9]{5}\\.m4s$")]
    private static partial Regex SegmentName();

    [GeneratedRegex("^[A-Za-z0-9-]+$")]
    private static partial Regex HeaderName();
}
