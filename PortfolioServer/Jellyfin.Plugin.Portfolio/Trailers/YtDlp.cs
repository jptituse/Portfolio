namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>What became of a download yt-dlp couldn't make.</summary>
public enum DownloadFailure
{
    /// <summary>
    /// The video won't ever download from here: removed, private, age-restricted without signing in, or
    /// not offered in the server's country. Not tried again while the item's trailer stays the same.
    /// </summary>
    Unavailable,

    /// <summary>
    /// YouTube is turning the server away, for asking too often or as a bot. Nothing more is tried until
    /// the next run.
    /// </summary>
    Blocked,

    /// <summary>Anything else, such as the network: tried again on the next run.</summary>
    Failed,
}

/// <summary>How the plugin runs yt-dlp, and reads what it says.</summary>
internal static class YtDlp
{
    /// <summary>The name a downloaded trailer has in its item's <c>trailers</c> folder, before its extension.</summary>
    public const string TrailerName = "Trailer";

    /// <summary>The name yt-dlp gives the captions it fetches, before their language and format.</summary>
    public const string CaptionsName = "Captions";

    /// <summary>
    /// Has yt-dlp list every caption YouTube has for a video in what it finds of it, without fetching any: with
    /// <c>--write-auto-subs</c>, it lists YouTube's translations of captions someone uploaded too
    /// (<c>es-en</c>), which it otherwise leaves out, and <c>-all</c> asks for none of them (yt-dlp's
    /// <c>process_subtitles</c> and YouTube extractor at 2026.12.12).
    /// </summary>
    private static readonly string[] ListingEveryCaption = ["--write-auto-subs", "--sub-langs=-all"];

    /// <summary>
    /// The pictures a download may be, with the best sound: up to 4K, leaving out pictures YouTube made larger
    /// with AI (their format IDs end <c>-sr</c>, and yt-dlp ranks them no lower, so one would win) and any over
    /// 480 MB, by its size or yt-dlp's estimate from its bitrate, so a 4K too large gives way to a smaller one
    /// rather than leaving the item without a trailer (<c>--max-filesize</c> skips the download). Else one
    /// with its sound up to 4K, then the best there is.
    /// </summary>
    internal const string DownloadFormat =
        "bv*[height<=2160][format_id!$=-sr][filesize<?480M][filesize_approx<?480M]+ba/b[height<=2160]/bv*+ba/b";

    /// <summary>
    /// How yt-dlp ranks the pictures and sound a download may be: sound in the video's original language first
    /// (<see cref="OriginalLanguage"/>), then the most pixels up to 4K, then H.264, else the codec nearest it
    /// (VP9 before YouTube's HDR VP9 and AV1), then AAC.
    /// </summary>
    internal const string DownloadSort = OriginalLanguage + ",res:2160,vcodec:h264,acodec:aac";

    /// <summary>
    /// yt-dlp's field for the language of a video's sound, which ranks first, so a trailer or stream always has
    /// the sound it was made with (the owner's call). A video YouTube has dubbed has a track of sound per
    /// language, and yt-dlp ranks the one YouTube calls original first, then the one it plays by default,
    /// which follows the language of whoever asks, so a server elsewhere could be given a dub: yt-dlp's
    /// YouTube extractor at 2026.12.12 (<c>get_language_code_and_preference</c>). After the picture and AAC,
    /// as yt-dlp ranks it unless told, a dub in AAC came before the original where the original was offered
    /// only as Opus (yt-dlp's choice run offline on a made-up dubbed video).
    /// </summary>
    internal const string OriginalLanguage = "lang";

    /// <summary>
    /// The pictures a stream may be, with the best sound: up to 1080p, since the server streams H.264 as it is
    /// and encodes anything else as it plays (Apple's player takes no VP9 in HLS), leaving out pictures YouTube
    /// made larger with AI. Else one with its sound up to 1080p, then the best there is.
    /// </summary>
    internal const string StreamFormat = "bv*[height<=1080][format_id!$=-sr]+ba/b[height<=1080]/bv*+ba/b";

    /// <summary>
    /// How yt-dlp ranks the pictures and sound a stream may be: sound in the video's original language first
    /// (<see cref="OriginalLanguage"/>), then the most pixels up to 1080p, then H.264, which the server keeps
    /// as it is, else the codec nearest it, then AAC.
    /// </summary>
    internal const string StreamSort = OriginalLanguage + ",res:1080,vcodec:h264,acodec:aac";

    /// <summary>
    /// yt-dlp's arguments to download <paramref name="url"/> into <paramref name="trailersFolder"/>, printing
    /// where the file ended up:
    /// <list type="bullet">
    /// <item>An MP4 of the picture at the most pixels up to 4K (<see cref="DownloadFormat"/>), H.264 among
    /// those as large, else the codec nearest it in yt-dlp's order, and AAC sound (<see cref="DownloadSort"/>).
    /// YouTube offers H.264 up to 1080p, and past it VP9 and AV1, so 4K comes as VP9 in SDR, which an Apple TV
    /// decodes in software, like AV1, and some players can't play: the server then makes it H.264 (<see
    /// cref="TrailerConversion"/>).</item>
    /// <item>A pause between requests and before each download, as yt-dlp's own <c>-t sleep</c> does, so a
    /// library's worth of trailers doesn't look like a bot.</item>
    /// <item>Nothing from a configuration file of the server's, no playlists, and never over a file.</item>
    /// </list>
    /// </summary>
    /// <param name="url">The trailer.</param>
    /// <param name="trailersFolder">The item's <c>trailers</c> folder.</param>
    /// <param name="workFolder">Where it keeps what it's still working on, and its cache.</param>
    /// <param name="denoPath">The Deno it runs YouTube's scripts with.</param>
    /// <param name="ffmpegFolder">The folder of the ffmpeg and ffprobe it joins the picture and sound with: the
    /// server's own. Else yt-dlp looks for them itself.</param>
    /// <param name="infoName">Where in <paramref name="workFolder"/>'s <c>info</c> folder to write what it
    /// found of the video as JSON (<see cref="InfoFile"/>), with every caption YouTube has for it, for its
    /// captions to be fetched from, else null. A name of letters and digits.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> Arguments(string url, string trailersFolder, string workFolder, string denoPath, string? ffmpegFolder, string? infoName = null)
    {
        List<string> arguments =
        [
            .. Common(denoPath, CacheFolder(workFolder)),
            "--format", DownloadFormat,
            "--format-sort", DownloadSort,
            "--merge-output-format", "mp4",
            "--remux-video", "mp4",
            "--max-filesize", "500M",
            "--no-overwrites",
            "--sleep-requests", "0.75",
            "--sleep-interval", "10",
            "--max-sleep-interval", "20",
            "--paths", $"home:{trailersFolder}",
            "--paths", $"temp:{Path.Combine(workFolder, "partial")}",
            "--output", $"{TrailerName}.%(ext)s",
            "--print", "after_move:filepath",
        ];
        if (infoName is not null)
        {
            arguments.AddRange(
            [
                "--write-info-json",
                "--paths", $"infojson:{InfoFolder(workFolder)}",
                "--output", $"infojson:{infoName}",
                .. ListingEveryCaption,
            ]);
        }

        if (ffmpegFolder is not null)
        {
            arguments.AddRange(["--ffmpeg-location", ffmpegFolder]);
        }

        arguments.AddRange(["--", url]);
        return arguments;
    }

    /// <summary>
    /// yt-dlp's arguments to look up YouTube video <paramref name="videoId"/> without downloading it, printing
    /// as JSON the picture and sound it would download (<see cref="TrailerStreamPlan.Parse"/>), up to 1080p
    /// (<see cref="StreamFormat"/>, <see cref="StreamSort"/>), for the server to stream. No pause between its
    /// requests, unlike the downloads: someone is waiting, and the lookups on request are counted instead
    /// (<see cref="YouTubeGate"/>).
    /// </summary>
    /// <param name="videoId">The video, checked already (<see cref="TrailerStreams.IsVideoId"/>).</param>
    /// <param name="workFolder">Where the nightly downloads keep their cache, which this shares.</param>
    /// <param name="denoPath">The Deno it runs YouTube's scripts with.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> LookupArguments(string videoId, string workFolder, string denoPath) =>
    [
        .. Common(denoPath, CacheFolder(workFolder)),
        "--format", StreamFormat,
        "--format-sort", StreamSort,
        "--dump-json",
        .. ListingEveryCaption,
        "--",
        $"https://www.youtube.com/watch?v={videoId}",
    ];

    /// <summary>
    /// yt-dlp's arguments to look up a trailer downloaded before its captions were fetched, printing as JSON
    /// what it finds of it, with every caption YouTube has for it, without downloading it, and with the
    /// downloads' pause between requests.
    /// </summary>
    /// <param name="url">The trailer.</param>
    /// <param name="workFolder">Where it keeps its cache.</param>
    /// <param name="denoPath">The Deno it runs YouTube's scripts with.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> CaptionLookupArguments(string url, string workFolder, string denoPath) =>
    [
        .. Common(denoPath, CacheFolder(workFolder)),
        "--ignore-no-formats-error",
        "--sleep-requests", "0.75",
        "--dump-json",
        .. ListingEveryCaption,
        "--",
        url,
    ];

    /// <summary>
    /// yt-dlp's arguments to fetch a video's captions in YouTube's own format (<see cref="Captions.Format"/>)
    /// from what it found of it before (<c>--load-info-json</c>), which asks YouTube nothing but the captions,
    /// into <paramref name="folder"/> as <c>Captions.{name}.json3</c> (<see cref="CaptionFile"/>). Captions
    /// that fail are left out rather than failing the rest.
    /// </summary>
    /// <param name="infoFile">What yt-dlp found of the video, as JSON.</param>
    /// <param name="names">yt-dlp's names of the captions, each letters, digits and dashes (<see cref="Captions.Choose"/>).</param>
    /// <param name="folder">Where to write them.</param>
    /// <param name="workFolder">Where it keeps its cache.</param>
    /// <param name="denoPath">The Deno it runs YouTube's scripts with.</param>
    /// <param name="pause">How long it pauses before each, in seconds: the downloads pause, as they do between
    /// requests, and someone waiting for a stream's doesn't.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> CaptionArguments(string infoFile, IEnumerable<string> names, string folder, string workFolder, string denoPath, int pause) =>
    [
        .. Common(denoPath, CacheFolder(workFolder)),
        "--load-info-json", infoFile,
        "--skip-download",
        "--write-subs",
        "--write-auto-subs",
        "--sub-langs", string.Join(',', names.Where(Captions.IsCaptionKey)),
        "--sub-format", Captions.Format,
        "--sleep-subtitles", pause.ToString(System.Globalization.CultureInfo.InvariantCulture),
        "--ignore-errors",
        "--paths", $"home:{folder}",
        "--output", $"{CaptionsName}.%(ext)s",
    ];

    /// <summary>The file yt-dlp writes captions to (<see cref="CaptionArguments"/>).</summary>
    /// <param name="folder">Where it writes them.</param>
    /// <param name="name">yt-dlp's name of the captions.</param>
    /// <returns>The file.</returns>
    public static string CaptionFile(string folder, string name) => Path.Combine(folder, $"{CaptionsName}.{name}.{Captions.Format}");

    /// <summary>The file yt-dlp writes what it found of a video to as it downloads it (<see cref="Arguments"/>).</summary>
    /// <param name="workFolder">Its work folder.</param>
    /// <param name="infoName">The name it was given.</param>
    /// <returns>The file.</returns>
    public static string InfoFile(string workFolder, string infoName) => Path.Combine(InfoFolder(workFolder), $"{infoName}.info.json");

    /// <summary>Where yt-dlp writes what it found of a video as it downloads it.</summary>
    /// <param name="workFolder">Its work folder.</param>
    /// <returns>The folder.</returns>
    public static string InfoFolder(string workFolder) => Path.Combine(workFolder, "info");

    /// <summary>
    /// What became of a download yt-dlp couldn't make, from what it said: it exits with 1 for any error,
    /// so its message, which is YouTube's own words after <c>ERROR:</c>, tells them apart.
    /// </summary>
    /// <param name="error">What yt-dlp wrote to its standard error.</param>
    /// <returns>What became of it.</returns>
    public static DownloadFailure Classify(string error)
    {
        // Before the rest: "This content isn't available, try again later" is YouTube asking it to slow down.
        string[] blocked =
        [
            "try again later",
            "IP is likely being blocked",
            "not a bot",
            "HTTP Error 429",
            "rate-limited",
            "rate limited",
        ];
        if (blocked.Any(text => error.Contains(text, StringComparison.OrdinalIgnoreCase)))
        {
            return DownloadFailure.Blocked;
        }

        // Not "is not available" alone: "Requested format is not available" is usually yt-dlp without its
        // script runtime, and worth trying again.
        string[] unavailable =
        [
            "Video unavailable",
            "This video is not available",
            "Private video",
            "has been removed",
            "is no longer available",
            "available in your country",
            "confirm your age",
            "age-restricted",
            "has been terminated",
            "members-only",
            "Join this channel",
        ];
        return unavailable.Any(text => error.Contains(text, StringComparison.OrdinalIgnoreCase))
            ? DownloadFailure.Unavailable
            : DownloadFailure.Failed;
    }

    /// <summary>
    /// What every run of yt-dlp is given: nothing from a configuration file of the server's, no playlists,
    /// YouTube's scripts run with Deno, and a cache of what it learns of them (which saves solving them again).
    /// </summary>
    private static List<string> Common(string denoPath, string cacheFolder) =>
    [
        "--ignore-config",
        "--no-playlist",
        "--no-progress",
        "--color", "no_color",
        "--js-runtimes", $"deno:{denoPath}",
        "--cache-dir", cacheFolder,
    ];

    private static string CacheFolder(string workFolder) => Path.Combine(workFolder, "cache");

    /// <summary>The file yt-dlp says it made: the last line it printed.</summary>
    /// <param name="output">What yt-dlp wrote to its standard output.</param>
    /// <returns>The file, else null.</returns>
    public static string? DownloadedFile(string output) =>
        output
            .Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .LastOrDefault();

    /// <summary>yt-dlp's error lines, for the log.</summary>
    /// <param name="error">What yt-dlp wrote to its standard error.</param>
    /// <returns>Its lines starting <c>ERROR:</c>, else all of it.</returns>
    public static string Errors(string error)
    {
        var lines = error
            .Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(line => line.StartsWith("ERROR:", StringComparison.Ordinal))
            .ToList();
        return lines.Count > 0 ? string.Join(' ', lines) : error.Trim();
    }
}
