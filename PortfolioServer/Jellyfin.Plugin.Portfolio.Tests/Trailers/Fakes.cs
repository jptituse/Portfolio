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
}

/// <summary>
/// yt-dlp and ffmpeg, as the downloader runs them. yt-dlp writes a trailer where it was told and prints its
/// path, or fails as YouTube would; ffmpeg writes the clip it was asked for, or fails.
/// </summary>
public sealed class FakeTools : IProcessRunner
{
    public const string YtDlpPath = "/tools/yt-dlp";
    public const string FfmpegPath = "/usr/lib/jellyfin-ffmpeg/ffmpeg";

    private readonly Dictionary<string, string> _errors = [];
    private readonly HashSet<string> _unreadable = [];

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

    public Task<ProcessResult> RunAsync(string fileName, IReadOnlyList<string> arguments, TimeSpan timeout, CancellationToken cancellationToken) =>
        Task.FromResult(fileName == FfmpegPath ? Ffmpeg(arguments) : YtDlp(arguments));

    private ProcessResult Ffmpeg(IReadOnlyList<string> arguments)
    {
        Clips.Add(arguments);
        var input = arguments[arguments.ToList().IndexOf("-i") + 1];
        if (_unreadable.Contains(input))
        {
            return new ProcessResult(1, string.Empty, $"{input}: Invalid data found when processing input");
        }

        File.WriteAllText(arguments[^1], $"a clip of {input}");
        return new ProcessResult(0, string.Empty, string.Empty);
    }

    private ProcessResult YtDlp(IReadOnlyList<string> arguments)
    {
        Runs.Add(arguments);
        var url = arguments[^1];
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
