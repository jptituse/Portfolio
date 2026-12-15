using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class YtDlpTests
{
    [Fact]
    public void DownloadsIntoTheTrailersFolderAsTrailer()
    {
        var arguments = YtDlp.Arguments("https://youtu.be/abc", "/media/Dune (2021)/trailers", "/work", "/tools/deno", "/usr/lib/jellyfin-ffmpeg");

        Assert.Equal("home:/media/Dune (2021)/trailers", After(arguments, "--paths"));
        Assert.Equal("Trailer.%(ext)s", After(arguments, "--output"));
        Assert.Equal("after_move:filepath", After(arguments, "--print"));
        Assert.Contains($"temp:{Path.Combine("/work", "partial")}", arguments);
    }

    [Fact]
    public void AsksForTheLargestPictureUpTo4kThenH264InMp4()
    {
        var arguments = YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", null);

        Assert.Equal(
            "bv*[height<=2160][format_id!$=-sr][filesize<?480M][filesize_approx<?480M]+ba/b[height<=2160]/bv*+ba/b",
            After(arguments, "--format"));
        Assert.Equal("lang,res:2160,vcodec:h264,acodec:aac", After(arguments, "--format-sort"));
        Assert.Equal("500M", After(arguments, "--max-filesize"));
        Assert.Equal("mp4", After(arguments, "--merge-output-format"));
        Assert.Equal("mp4", After(arguments, "--remux-video"));
    }

    [Fact]
    public void WritesWhatItFoundWithEveryCaptionListedAndNoneFetched()
    {
        var arguments = YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", null, "item");

        Assert.Contains("--write-info-json", arguments);
        Assert.Contains($"infojson:{Path.Combine("/work", "info")}", arguments);
        Assert.Contains("infojson:item", arguments);
        // Translations of captions someone uploaded are listed only while automatic captions are asked for.
        Assert.Contains("--write-auto-subs", arguments);
        Assert.Contains("--sub-langs=-all", arguments);
        Assert.Equal(Path.Combine("/work", "info", "item.info.json"), YtDlp.InfoFile("/work", "item"));
        Assert.DoesNotContain("--write-info-json", YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", null));
    }

    [Fact]
    public void FetchesCaptionsFromWhatItFoundInYouTubesOwnFormat()
    {
        var arguments = YtDlp.CaptionArguments("/work/video.info.json", ["es", "en-orig", "-all", "x/y"], "/work/captions", "/work", "/tools/deno", 2);

        Assert.Equal("/work/video.info.json", After(arguments, "--load-info-json"));
        Assert.Contains("--skip-download", arguments);
        Assert.Contains("--write-subs", arguments);
        Assert.Contains("--write-auto-subs", arguments);
        // Only names, never patterns that leave some out or reach elsewhere.
        Assert.Equal("es,en-orig", After(arguments, "--sub-langs"));
        Assert.Equal("json3", After(arguments, "--sub-format"));
        Assert.Equal("2", After(arguments, "--sleep-subtitles"));
        Assert.Contains("--ignore-errors", arguments);
        Assert.Equal("home:/work/captions", After(arguments, "--paths"));
        Assert.Equal(Path.Combine("/work/captions", "Captions.es.json3"), YtDlp.CaptionFile("/work/captions", "es"));
    }

    [Fact]
    public void LooksUpCaptionsWithoutDownloading()
    {
        var arguments = YtDlp.CaptionLookupArguments("https://youtu.be/abc", "/work", "/tools/deno");

        Assert.Contains("--dump-json", arguments);
        Assert.Contains("--sub-langs=-all", arguments);
        Assert.Equal("0.75", After(arguments, "--sleep-requests"));
        Assert.Equal(["--", "https://youtu.be/abc"], arguments.TakeLast(2));
    }

    [Fact]
    public void RunsUnattendedWithItsOwnTools()
    {
        var arguments = YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", "/usr/lib/jellyfin-ffmpeg");

        Assert.Contains("--ignore-config", arguments);
        Assert.Contains("--no-playlist", arguments);
        Assert.Contains("--no-overwrites", arguments);
        Assert.Equal("deno:/tools/deno", After(arguments, "--js-runtimes"));
        Assert.Equal("/usr/lib/jellyfin-ffmpeg", After(arguments, "--ffmpeg-location"));
        Assert.Equal(Path.Combine("/work", "cache"), After(arguments, "--cache-dir"));
    }

    [Fact]
    public void LeavesFindingFfmpegToYtDlpWithoutTheServers()
    {
        Assert.DoesNotContain("--ffmpeg-location", YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", null));
    }

    [Fact]
    public void PassesTheLinkLastAfterTheEndOfOptions()
    {
        var arguments = YtDlp.Arguments("https://youtu.be/abc", "/trailers", "/work", "/tools/deno", "/ffmpeg");

        Assert.Equal(["--", "https://youtu.be/abc"], arguments.TakeLast(2));
    }

    [Theory]
    [InlineData("ERROR: [youtube] abc: Sign in to confirm you're not a bot. Use --cookies-from-browser")]
    [InlineData("ERROR: [youtube] abc: This content isn't available, try again later.")]
    [InlineData("ERROR: unable to download video data: HTTP Error 429: Too Many Requests")]
    [InlineData("ERROR: [youtube] abc: Your IP is likely being blocked by YouTube")]
    public void TellsWhenYouTubeTurnsTheServerAway(string error)
    {
        Assert.Equal(DownloadFailure.Blocked, YtDlp.Classify(error));
    }

    [Theory]
    [InlineData("ERROR: [youtube] abc: Video unavailable")]
    [InlineData("ERROR: [youtube] abc: Video unavailable. This video has been removed by the uploader")]
    [InlineData("ERROR: [youtube] abc: Private video. Sign in if you've been granted access to this video")]
    [InlineData("ERROR: [youtube] abc: Sign in to confirm your age. This video may be inappropriate for some users.")]
    [InlineData("ERROR: [youtube] abc: The uploader has not made this video available in your country")]
    [InlineData("ERROR: [youtube] abc: This video is no longer available because the YouTube account associated with this video has been terminated.")]
    [InlineData("ERROR: [youtube] abc: Join this channel to get access to members-only content like this video")]
    public void TellsWhenTheVideoWontDownload(string error)
    {
        Assert.Equal(DownloadFailure.Unavailable, YtDlp.Classify(error));
    }

    [Theory]
    [InlineData("ERROR: [youtube] abc: Requested format is not available. Use --list-formats for a list of available formats")]
    [InlineData("ERROR: unable to download video data: <urlopen error [Errno -3] Temporary failure in name resolution>")]
    [InlineData("")]
    public void TriesAgainNextTimeAfterAnythingElse(string error)
    {
        Assert.Equal(DownloadFailure.Failed, YtDlp.Classify(error));
    }

    [Fact]
    public void ReadsTheFileItMadeFromItsLastLine()
    {
        Assert.Equal("/media/Dune/trailers/Trailer.mp4", YtDlp.DownloadedFile("[info] something\n/media/Dune/trailers/Trailer.mp4\n"));
        Assert.Null(YtDlp.DownloadedFile("\n"));
    }

    [Fact]
    public void LogsItsErrorLines()
    {
        Assert.Equal(
            "ERROR: [youtube] abc: Video unavailable",
            YtDlp.Errors("WARNING: [youtube] something\nERROR: [youtube] abc: Video unavailable\n"));
        Assert.Equal("Traceback", YtDlp.Errors(" Traceback \n"));
    }

    private static string After(IReadOnlyList<string> arguments, string option)
    {
        var index = arguments.ToList().IndexOf(option);
        Assert.True(index >= 0, $"{option} is missing");
        return arguments[index + 1];
    }
}
