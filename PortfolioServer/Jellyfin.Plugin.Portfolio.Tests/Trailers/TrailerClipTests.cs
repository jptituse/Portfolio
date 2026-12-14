using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

/// <summary>A clip of a movie or show with no trailer to download.</summary>
public sealed class TrailerClipTests : IDisposable
{
    private static readonly TimeSpan Runtime = TimeSpan.FromMinutes(120);

    private readonly TemporaryFolder _folder = new();
    private readonly FakeLibrary _library = new();
    private readonly FakeTools _tools = new();
    private readonly TrailerDownloader _downloader;

    public TrailerClipTests()
    {
        _downloader = new TrailerDownloader(_library, _tools, new YouTubeGate(TimeProvider.System), TimeProvider.System, NullLogger<TrailerDownloader>.Instance);
        _library.Folders.Add(_folder.Folder("media", "Movies"));
    }

    public void Dispose() => _folder.Dispose();

    [Fact]
    public async Task MakesAClipOfAMovieWithNoTrailerOnYouTube()
    {
        var dune = Movie("Dune (2021)");

        var summary = await RunAsync();

        Assert.Equal($"a clip of {Source(dune)}", File.ReadAllText(ClipPath(dune)));
        Assert.Equal(new TrailerRunSummary(0, 1, 0, 0, false), summary);
        Assert.Equal([dune.Id], _library.Refreshed);
    }

    [Fact]
    public async Task MakesAClipWhenYouTubeWontGiveTheTrailer()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Video unavailable");

        await RunAsync();

        Assert.True(File.Exists(ClipPath(dune)));
        Assert.False(Directory.Exists(Path.Combine(dune.Folder, "trailers")));
    }

    [Fact]
    public async Task MakesAClipOfAShowWithNoTrailer()
    {
        var severance = new TrailerCandidate(Guid.NewGuid(), "Severance", _folder.Folder("media", "Shows", "Severance"), []);
        _library.Shows.Add(severance);
        _library.ClipSources[severance.Id] = new ClipSource("/media/Shows/Severance/Season 1/S01E01.mkv", TimeSpan.FromMinutes(57), 0, ClipDynamicRange.Sdr, 1);

        await RunAsync();

        Assert.Equal("a clip of /media/Shows/Severance/Season 1/S01E01.mkv", File.ReadAllText(ClipPath(severance)));
    }

    [Fact]
    public async Task WaitsForATrailerThatOnlyFailedToDownload()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.Fail("https://youtu.be/dune", "ERROR: unable to download video data: <urlopen error timed out>");

        await RunAsync();

        Assert.Empty(_tools.Clips);
        Assert.False(Directory.Exists(Path.Combine(dune.Folder, Clips.FolderName)));
    }

    [Fact]
    public async Task WaitsForATrailerWhileYouTubeTurnsTheServerAway()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Sign in to confirm you're not a bot");

        await RunAsync();

        Assert.Empty(_tools.Clips);
    }

    [Fact]
    public async Task MakesNoClipOfAMovieWithATrailer()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        Assert.Empty(_tools.Clips);
    }

    [Fact]
    public async Task DoesntMakeAClipAgain()
    {
        var dune = Movie("Dune (2021)");
        await RunAsync();
        // Deleted since, as someone may not want it.
        File.Delete(ClipPath(dune));

        await RunAsync();

        Assert.Single(_tools.Clips);
    }

    [Fact]
    public async Task GivesItsClipUpForATrailerOnceOneComes()
    {
        var dune = Movie("Dune (2021)");
        await RunAsync();
        _library.Movies[0] = dune with { RemoteTrailers = [new RemoteTrailer("https://youtu.be/dune", "Trailer")] };

        var summary = await RunAsync();

        Assert.True(File.Exists(Path.Combine(dune.Folder, "trailers", "Trailer.mp4")));
        Assert.False(Directory.Exists(Path.Combine(dune.Folder, Clips.FolderName)));
        Assert.Equal(1, summary.Downloaded);
    }

    [Fact]
    public async Task LeavesSomeoneElsesClipsAlone()
    {
        var dune = Movie("Dune (2021)");
        var clips = Directory.CreateDirectory(Path.Combine(dune.Folder, Clips.FolderName)).FullName;
        File.WriteAllText(Path.Combine(clips, Clips.FileName), "someone's own");
        File.WriteAllText(Path.Combine(clips, "Arrakis.mkv"), "someone's own");

        await RunAsync();

        Assert.Empty(_tools.Clips);
        Assert.Equal("someone's own", File.ReadAllText(Path.Combine(clips, Clips.FileName)));
    }

    [Fact]
    public async Task KeepsSomeoneElsesClipsWhenATrailerTakesItsPlace()
    {
        var dune = Movie("Dune (2021)");
        await RunAsync();
        File.WriteAllText(Path.Combine(dune.Folder, Clips.FolderName, "Arrakis.mkv"), "someone's own");
        _library.Movies[0] = dune with { RemoteTrailers = [new RemoteTrailer("https://youtu.be/dune", "Trailer")] };

        await RunAsync();

        Assert.Equal(["Arrakis.mkv"], Directory.EnumerateFiles(Path.Combine(dune.Folder, Clips.FolderName)).Select(Path.GetFileName));
    }

    [Fact]
    public async Task TriesAClipThatFailedOnlyOnceItsFileChanges()
    {
        var dune = Movie("Dune (2021)");
        _tools.CantRead(Source(dune));
        var summary = await RunAsync();
        await RunAsync();
        _library.ClipSources[dune.Id] = _library.ClipSources[dune.Id] with { Path = "/media/Movies/Dune (2021)/Dune (2021) - 2160p.mkv" };

        await RunAsync();

        Assert.Equal(2, _tools.Clips.Count);
        Assert.Equal(1, summary.Failed);
        Assert.True(File.Exists(ClipPath(dune)));
    }

    [Fact]
    public async Task MakesNoClipsWhenTurnedOff()
    {
        Movie("Dune (2021)");

        await RunAsync(clips: false);

        Assert.Empty(_tools.Clips);
    }

    [Fact]
    public async Task MakesNoClipOfHdrWithoutTonemapx()
    {
        var dune = Movie("Dune (2021)", dynamicRange: ClipDynamicRange.Pq);

        await RunAsync(toneMapping: null);
        await RunAsync(toneMapping: ToneMapping.Default);

        // Tried again once the server's ffmpeg can tone-map.
        Assert.Single(_tools.Clips);
        Assert.True(File.Exists(ClipPath(dune)));
    }

    [Fact]
    public async Task MakesNoClipWithoutAFileToCutItFrom()
    {
        var dune = Movie("Dune (2021)");
        _library.ClipSources.Remove(dune.Id);

        await RunAsync();

        Assert.Empty(_tools.Clips);
    }

    [Fact]
    public async Task MakesNoClipBesideATrailerPutThereSince()
    {
        var dune = Movie("Dune (2021)");
        File.WriteAllText(Path.Combine(Directory.CreateDirectory(Path.Combine(dune.Folder, "trailers")).FullName, "Dune.mkv"), "someone's own");

        await RunAsync();

        Assert.Empty(_tools.Clips);
    }

    [Fact]
    public async Task LeavesNothingHalfMadeBehind()
    {
        var dune = Movie("Dune (2021)");
        _tools.CantRead(Source(dune));

        await RunAsync();

        Assert.Empty(Directory.EnumerateFiles(Path.Combine(_folder.Path, "work")));
        Assert.False(Directory.Exists(Path.Combine(dune.Folder, Clips.FolderName)));
    }

    private TrailerCandidate Movie(string name, string? trailer = null, ClipDynamicRange dynamicRange = ClipDynamicRange.Sdr)
    {
        var movie = new TrailerCandidate(
            Guid.NewGuid(),
            name,
            _folder.Folder("media", "Movies", name),
            trailer is null ? [] : [new RemoteTrailer(trailer, "Trailer")]);
        _library.Movies.Add(movie);
        _library.ClipSources[movie.Id] = new ClipSource($"/media/Movies/{name}/{name}.mkv", Runtime, 0, dynamicRange, 1);
        return movie;
    }

    private string Source(TrailerCandidate item) => _library.ClipSources[item.Id].Path;

    private static string ClipPath(TrailerCandidate item) => Path.Combine(item.Folder, Clips.FolderName, Clips.FileName);

    private Task<TrailerRunSummary> RunAsync(bool clips = true, ToneMapping? toneMapping = null) =>
        _downloader.RunAsync(
            new TrailerRun(true, true, clips, FakeTools.YtDlpPath, "/tools/deno", FakeTools.FfmpegPath, toneMapping, Path.Combine(_folder.Path, "work"), Path.Combine(_folder.Path, "data", "trailers.json")),
            new RecordedProgress(),
            CancellationToken.None);
}
