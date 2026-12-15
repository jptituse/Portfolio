using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

/// <summary>
/// The server's library, as the trailers see it: its items, its folders, the files clips are cut from, and
/// what it was asked to refresh.
/// </summary>
public sealed class FakeLibrary : ITrailerLibrary
{
    public List<TrailerCandidate> Movies { get; } = [];

    public List<TrailerCandidate> Shows { get; } = [];

    public List<string> Folders { get; } = [];

    public Dictionary<Guid, ClipSource> ClipSources { get; } = [];

    public List<Guid> Refreshed { get; } = [];

    public IReadOnlyList<TrailerCandidate> ItemsWithoutTrailers(bool movies, bool shows) =>
        [.. movies ? Movies : [], .. shows ? Shows : []];

    public IReadOnlyCollection<string> LibraryFolders() => Folders;

    public ClipSource? ClipSourceOf(Guid itemId) => ClipSources.GetValueOrDefault(itemId);

    public void Refresh(Guid itemId) => Refreshed.Add(itemId);

    /// <summary>Gets the folders of items the server knows, which it may no longer list without trailers.</summary>
    public Dictionary<Guid, string> ItemFolders { get; } = [];

    public string? FolderOf(Guid itemId) =>
        ItemFolders.GetValueOrDefault(itemId) ?? Movies.Concat(Shows).FirstOrDefault(item => item.Id == itemId)?.Folder;
}

/// <summary>
/// yt-dlp, ffprobe and ffmpeg, as the downloader runs them. yt-dlp writes a trailer where it was told and
/// prints its path, or fails as YouTube would; ffprobe says a trailer's codecs, VP9 and AAC unless a test
/// says, and H.264 once it's been converted; ffmpeg writes the clip or the H.264 trailer it was asked for,
/// or fails.
/// </summary>
public sealed class FakeTools : IProcessRunner
{
    public const string YtDlpPath = "/tools/yt-dlp";
    public const string FfmpegPath = "/usr/lib/jellyfin-ffmpeg/ffmpeg";
    public const string FfprobePath = "/usr/lib/jellyfin-ffmpeg/ffprobe";

    /// <summary>Gets or sets what ffprobe says of each trailer it hasn't converted, as JSON.</summary>
    public string ProbedStreams { get; set; } = Probe("vp9", "aac");

    /// <summary>Gets each run of ffmpeg's arguments that converted a trailer.</summary>
    public List<IReadOnlyList<string>> Conversions { get; } = [];

    /// <summary>Gets the trailers ffprobe read.</summary>
    public List<string> Probes { get; } = [];

    /// <summary>ffprobe's answer for a trailer of these codecs, 1920 by 1080 and 150.5 s long unless said.</summary>
    public static string Probe(string video, string? audio, string transfer = "bt709", int width = 1920, int height = 1080, string? duration = "150.500000")
    {
        List<object> streams = [new { codec_name = video, codec_type = "video", color_transfer = transfer, width, height }];
        if (audio is not null)
        {
            streams.Add(new { codec_name = audio, codec_type = "audio" });
        }

        return duration is null
            ? JsonSerializer.Serialize(new { streams })
            : JsonSerializer.Serialize(new { streams, format = new { duration } });
    }

    /// <summary>What cropdetect logs for <paramref name="frames"/> frames of a picture with bars this deep.</summary>
    public static string CropLog(int width, int height, int top, int left = 0, int frames = 27)
    {
        var line = $"[Parsed_cropdetect_0 @ 0x600] x1:{left} x2:{width - 1 - left} y1:{top} y2:{height - 1 - top} "
            + $"w:{width - (2 * left)} h:{height - (2 * top)} x:{left} y:{top} pts:0 t:0.000000 limit:0.094000 crop={width - (2 * left)}:{height - (2 * top)}:{left}:{top}\n";
        return string.Concat(Enumerable.Repeat(line, frames));
    }

    /// <summary>Gets each run of ffmpeg's arguments that looked for black bars.</summary>
    public List<IReadOnlyList<string>> Detections { get; } = [];

    /// <summary>Gives the file black bars this deep in a picture of this size, which cropdetect finds.</summary>
    public void HasBars(string path, int width, int height, int top, int left = 0) => _bars[path] = CropLog(width, height, top, left);

    private readonly Dictionary<string, string> _errors = [];
    private readonly HashSet<string> _unreadable = [];
    private readonly HashSet<string> _unconvertible = [];
    private readonly Dictionary<string, string> _bars = [];

    /// <summary>Gets the links yt-dlp was asked for.</summary>
    public List<string> Downloads { get; } = [];

    /// <summary>Gets each run of yt-dlp's arguments.</summary>
    public List<IReadOnlyList<string>> Runs { get; } = [];

    /// <summary>Gets each run of ffmpeg's arguments.</summary>
    public List<IReadOnlyList<string>> Clips { get; } = [];

    /// <summary>Makes the link fail with what yt-dlp would say.</summary>
    public void Fail(string url, string error) => _errors[url] = error;

    /// <summary>Makes ffmpeg fail to read the file.</summary>
    public void CantRead(string path) => _unreadable.Add(path);

    /// <summary>Gets or sets a value indicating whether ffmpeg fails to make any clip, though it reads the file.</summary>
    public bool CantConvertClips { get; set; }

    /// <summary>Makes ffmpeg fail to convert the trailer, which ffprobe still reads.</summary>
    public void CantConvert(string path) => _unconvertible.Add(path);

    public Task<ProcessResult> RunAsync(string fileName, IReadOnlyList<string> arguments, TimeSpan timeout, CancellationToken cancellationToken) =>
        Task.FromResult(fileName switch
        {
            FfmpegPath => Ffmpeg(arguments),
            FfprobePath => Ffprobe(arguments),
            _ => YtDlp(arguments),
        });

    private ProcessResult Ffprobe(IReadOnlyList<string> arguments)
    {
        var input = arguments[arguments.ToList().IndexOf("-i") + 1];
        Probes.Add(input);
        if (_unreadable.Contains(input))
        {
            return new ProcessResult(1, string.Empty, $"{input}: Invalid data found when processing input");
        }

        var converted = File.ReadAllText(input).StartsWith("H.264 of ", StringComparison.Ordinal);
        return new ProcessResult(0, converted ? Probe("h264", "aac") : ProbedStreams, string.Empty);
    }

    private ProcessResult Ffmpeg(IReadOnlyList<string> arguments)
    {
        var input = arguments[arguments.ToList().IndexOf("-i") + 1];
        if (BlackBars.IsDetection(arguments))
        {
            Detections.Add(arguments);
            return _unreadable.Contains(input)
                ? new ProcessResult(1, string.Empty, $"{input}: Invalid data found when processing input")
                : new ProcessResult(0, string.Empty, _bars.GetValueOrDefault(input, string.Empty));
        }

        var isClip = arguments.Contains("-ss");
        (isClip ? Clips : Conversions).Add(arguments);
        if (_unreadable.Contains(input) || (!isClip && _unconvertible.Contains(input)) || (isClip && CantConvertClips))
        {
            return new ProcessResult(1, string.Empty, $"{input}: Invalid data found when processing input");
        }

        File.WriteAllText(arguments[^1], isClip ? $"a clip of {input}" : $"H.264 of {File.ReadAllText(input)}");
        return new ProcessResult(0, string.Empty, string.Empty);
    }

    /// <summary>Gets or sets what yt-dlp finds of every video, as JSON: its captions.</summary>
    public string VideoInfo { get; set; } = FakeCaptions.Info(automatic: ["es", "en-orig", "en"]);

    /// <summary>Gets yt-dlp's names of the captions it fetched, each run's.</summary>
    public List<IReadOnlyList<string>> CaptionFetches { get; } = [];

    /// <summary>Gets the links it looked up for their captions.</summary>
    public List<string> CaptionLookups { get; } = [];

    /// <summary>Gets or sets what yt-dlp says fetching captions, which then fetches none, else null, when it fetches them.</summary>
    public string? CaptionError { get; set; }

    private ProcessResult YtDlp(IReadOnlyList<string> arguments)
    {
        Runs.Add(arguments);
        if (arguments.Contains("--load-info-json"))
        {
            return FakeCaptions.Fetch(arguments, CaptionFetches, CaptionError);
        }

        var url = arguments[^1];
        if (arguments.Contains("--dump-json"))
        {
            CaptionLookups.Add(url);
            return _errors.TryGetValue(url, out var lookupError) ? new ProcessResult(1, string.Empty, lookupError) : new ProcessResult(0, VideoInfo, string.Empty);
        }

        Downloads.Add(url);
        var temporary = Value(arguments, "temp:");
        Directory.CreateDirectory(temporary);
        File.WriteAllText(Path.Combine(temporary, "Trailer.f137.mp4.part"), "half done");
        if (_errors.TryGetValue(url, out var error))
        {
            return new ProcessResult(1, string.Empty, error);
        }

        var folder = Value(arguments, "home:");
        Directory.CreateDirectory(folder);
        var file = Path.Combine(folder, "Trailer.mp4");
        File.WriteAllText(file, url);
        if (arguments.Contains("--write-info-json"))
        {
            var infoFolder = Value(arguments, "infojson:");
            Directory.CreateDirectory(infoFolder);
            var name = arguments.Last(argument => argument.StartsWith("infojson:", StringComparison.Ordinal))["infojson:".Length..];
            File.WriteAllText(Path.Combine(infoFolder, name + ".info.json"), VideoInfo);
        }

        return new ProcessResult(0, file + "\n", string.Empty);
    }

    private static string Value(IReadOnlyList<string> arguments, string prefix) =>
        arguments.First(argument => argument.StartsWith(prefix, StringComparison.Ordinal))[prefix.Length..];
}

/// <summary>A clock that moves only when a test moves it.</summary>
public sealed class ManualTime : TimeProvider
{
    public DateTimeOffset Now { get; set; } = new(2026, 12, 13, 4, 0, 0, TimeSpan.Zero);

    public override DateTimeOffset GetUtcNow() => Now;

    public void Advance(TimeSpan time) => Now += time;
}

/// <summary>Collects progress as it's reported, without a synchronization context's delay.</summary>
public sealed class RecordedProgress : IProgress<double>
{
    public List<double> Values { get; } = [];

    public void Report(double value) => Values.Add(value);
}

/// <summary>YouTube's captions as yt-dlp lists and fetches them, for the fake tools.</summary>
public static class FakeCaptions
{
    /// <summary>What yt-dlp finds of a video, as JSON, with these captions.</summary>
    public static string Info(string[]? uploaded = null, string[]? automatic = null, long expire = 1_900_000_000) =>
        JsonSerializer.Serialize(new Dictionary<string, object>
        {
            ["id"] = "abcdefghijk",
            ["subtitles"] = Tracks(uploaded ?? [], expire),
            ["automatic_captions"] = Tracks(automatic ?? [], expire),
        });

    /// <summary>YouTube's captions, as <c>json3</c>, of one line saying where they came from.</summary>
    public static string Json3(string text) =>
        JsonSerializer.Serialize(new { events = new object[] { new { tStartMs = 1000, dDurationMs = 2000, segs = new[] { new { utf8 = text } } } } });

    /// <summary>What yt-dlp does fetching captions from what it found (<c>--load-info-json</c>).</summary>
    public static ProcessResult Fetch(IReadOnlyList<string> arguments, List<IReadOnlyList<string>> fetches, string? error)
    {
        var list = arguments.ToList();
        var names = list[list.IndexOf("--sub-langs") + 1].Split(',');
        fetches.Add(names);
        if (error is not null)
        {
            return new ProcessResult(1, string.Empty, error);
        }

        var folder = arguments.First(argument => argument.StartsWith("home:", StringComparison.Ordinal))["home:".Length..];
        Directory.CreateDirectory(folder);
        foreach (var name in names)
        {
            File.WriteAllText(Path.Combine(folder, $"Captions.{name}.json3"), Json3(name));
        }

        return new ProcessResult(0, string.Empty, string.Empty);
    }

    private static Dictionary<string, object> Tracks(string[] names, long expire) =>
        names.ToDictionary(
            name => name,
            object (name) => new[]
            {
                new { ext = "json3", url = $"https://www.youtube.com/api/timedtext?v=abcdefghijk&lang={name}&fmt=json3&expire={expire}" },
                new { ext = "vtt", url = $"https://www.youtube.com/api/timedtext?v=abcdefghijk&lang={name}&fmt=vtt&expire={expire}" },
            });
}

/// <summary>The server's users' subtitle languages, as a test sets them.</summary>
public sealed class FakeCaptionLanguages : ICaptionLanguages
{
    private static readonly Dictionary<string, string> _twoLetter = new(StringComparer.Ordinal)
    {
        ["eng"] = "en",
        ["spa"] = "es",
        ["fre"] = "fr",
        ["fra"] = "fr",
        ["heb"] = "he",
        ["ger"] = "de",
        ["jpn"] = "ja",
    };

    public List<string?> Users { get; } = [];

    public IReadOnlyList<string?> UserPreferences() => Users;

    public string? TwoLetterCode(string language) => _twoLetter.GetValueOrDefault(language);
}
