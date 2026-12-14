using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class TrailerStreamPlanTests
{
    [Fact]
    public void ReadsThePictureAndSoundYtDlpChose()
    {
        var plan = TrailerStreamPlan.Parse(YtDlpJson.Separate())!;

        Assert.Equal("https://rr1.googlevideo.com/videoplayback?itag=137", plan.Video.Url);
        Assert.Equal("https://rr1.googlevideo.com/videoplayback?itag=140", plan.Audio!.Url);
        Assert.Equal(TimeSpan.FromSeconds(150.5), plan.Duration);
        Assert.True(plan.CopiesVideo);
        Assert.True(plan.CopiesAudio);
        Assert.Equal("Mozilla/5.0 (test)", plan.Video.Headers["User-Agent"]);
    }

    [Fact]
    public void ReadsAStreamWithBoth()
    {
        var plan = TrailerStreamPlan.Parse(YtDlpJson.Combined())!;

        Assert.Single(plan.Inputs);
        Assert.Same(plan.Video, plan.Audio);
    }

    [Fact]
    public void ReadsNothingFfmpegCantRead()
    {
        Assert.Null(TrailerStreamPlan.Parse("not json"));
        Assert.Null(TrailerStreamPlan.Parse("""{"id":"abc"}"""));
        Assert.Null(TrailerStreamPlan.Parse(YtDlpJson.Combined(protocol: "http_dash_segments")));
        Assert.Null(TrailerStreamPlan.Parse(YtDlpJson.Combined(url: "file:///etc/passwd")));
        Assert.Null(TrailerStreamPlan.Parse(YtDlpJson.Combined(vcodec: "none")));
    }

    [Fact]
    public void LeavesOutHeadersThatWouldEndEarly()
    {
        var plan = TrailerStreamPlan.Parse(YtDlpJson.Combined(headers: """{"User-Agent":"test","X-Bad":"a\r\nHost: elsewhere","Bad Name":"x"}"""))!;

        Assert.Equal(["User-Agent"], plan.Video.Headers.Keys);
    }

    [Fact]
    public void KeepsH264AndAacAsTheyAre()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate())!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Equal("copy", After(arguments, "-c:v"));
        Assert.Equal("copy", After(arguments, "-c:a"));
        Assert.Equal(["0:v:0", "1:a:0?"], Values(arguments, "-map").Take(2));
    }

    [Fact]
    public void ReadsThePicturesSize()
    {
        var plan = TrailerStreamPlan.Parse(YtDlpJson.Separate(width: 1920, height: 1080))!;

        Assert.Equal((1920, 1080), (plan.Video.Width, plan.Video.Height));
        Assert.Equal((0, 0), (plan.Audio!.Width, plan.Audio.Height));
    }

    [Fact]
    public void EncodesH264WithBlackBarsCroppedToWhatsBetweenThem()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate())!.FfmpegArguments("/cache/abcdefghijk", new PictureCrop(1920, 804, 0, 138));

        Assert.Equal("libx264", After(arguments, "-c:v"));
        Assert.Equal($"crop=1920:804:0:138,{Clips.Scale},format=yuv420p", After(arguments, "-vf"));
        Assert.Equal("copy", After(arguments, "-c:a"));
    }

    [Fact]
    public void EncodesAnythingElse()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate(vcodec: "vp09.00.40.08", acodec: "opus"))!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Equal("libx264", After(arguments, "-c:v"));
        Assert.Equal("expr:gte(t,n_forced*4)", After(arguments, "-force_key_frames"));
        Assert.Equal("aac", After(arguments, "-c:a"));
    }

    [Fact]
    public void LeavesOutSoundThereIsNone()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Combined(acodec: "none"))!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Contains("-an", arguments);
        Assert.Single(Values(arguments, "-map"), map => map.Contains(':', StringComparison.Ordinal));
    }

    [Fact]
    public void ReadsOnlyFromTheWeb()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate())!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Equal(["https,http,tls,tcp,crypto", "https,http,tls,tcp,crypto"], Values(arguments, "-protocol_whitelist"));
        Assert.Equal(2, Values(arguments, "-i").Count());
    }

    [Fact]
    public void SendsTheHeadersYtDlpGave()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate())!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Equal("Mozilla/5.0 (test)", After(arguments, "-user_agent"));
        Assert.Equal("Accept-Language: en-us,en;q=0.5\r\n", After(arguments, "-headers"));
    }

    [Fact]
    public void WritesAGrowingHlsPlaylist()
    {
        var arguments = TrailerStreamPlan.Parse(YtDlpJson.Separate())!.FfmpegArguments("/cache/abcdefghijk");

        Assert.Equal("hls", After(arguments, "-f"));
        Assert.Equal("event", After(arguments, "-hls_playlist_type"));
        Assert.Equal("fmp4", After(arguments, "-hls_segment_type"));
        Assert.Equal("temp_file+independent_segments", After(arguments, "-hls_flags"));
        Assert.Equal(Path.Combine("/cache/abcdefghijk", "segment%05d.m4s"), After(arguments, "-hls_segment_filename"));
        Assert.Equal(Path.Combine("/cache/abcdefghijk", "stream.m3u8"), arguments[^1]);
    }

    [Fact]
    public void HandsThePlayerThePlaylistFromItsStart()
    {
        var playlist = TrailerStreamPlan.ForPlayer(FfmpegPlaylist(complete: false), "?ApiKey=abc");

        Assert.Equal(
            """
            #EXTM3U
            #EXT-X-START:TIME-OFFSET=0
            #EXT-X-VERSION:7
            #EXT-X-TARGETDURATION:5
            #EXT-X-MEDIA-SEQUENCE:0
            #EXT-X-PLAYLIST-TYPE:EVENT
            #EXT-X-INDEPENDENT-SEGMENTS
            #EXT-X-MAP:URI="init.mp4?ApiKey=abc"
            #EXTINF:5.000000,
            segment00000.m4s?ApiKey=abc
            #EXTINF:5.000000,
            segment00001.m4s?ApiKey=abc

            """.ReplaceLineEndings("\n"),
            playlist);
    }

    [Fact]
    public void HandsOnNothingButItsOwnFiles()
    {
        var playlist = TrailerStreamPlan.ForPlayer("#EXTM3U\n#EXTINF:5,\nhttps://elsewhere/x.m4s\n#EXTINF:5,\n../secret.m4s\n", string.Empty);

        Assert.Equal("#EXTM3U\n#EXT-X-START:TIME-OFFSET=0\n#EXTINF:5,\n#EXTINF:5,\n", playlist);
    }

    [Fact]
    public void StartsOnceTwoSegmentsAreThere()
    {
        Assert.False(TrailerStreamPlan.IsPlayable("#EXTM3U\n#EXTINF:5.000000,\nsegment00000.m4s\n"));
        Assert.True(TrailerStreamPlan.IsPlayable(FfmpegPlaylist(complete: false)));
        Assert.True(TrailerStreamPlan.IsPlayable("#EXTM3U\n#EXTINF:3.000000,\nsegment00000.m4s\n#EXT-X-ENDLIST\n"));
        Assert.False(TrailerStreamPlan.IsComplete(FfmpegPlaylist(complete: false)));
        Assert.True(TrailerStreamPlan.IsComplete(FfmpegPlaylist(complete: true)));
    }

    [Theory]
    [InlineData("init.mp4", true)]
    [InlineData("segment00000.m4s", true)]
    [InlineData("segment12345.m4s", true)]
    [InlineData("segment0.m4s", false)]
    [InlineData("stream.m3u8", false)]
    [InlineData("complete", false)]
    [InlineData("../init.mp4", false)]
    [InlineData("segment00000.m4s.tmp", false)]
    public void ServesOnlyTheStreamsFiles(string name, bool isStreamFile)
    {
        Assert.Equal(isStreamFile, TrailerStreamPlan.IsStreamFile(name));
    }

    /// <summary>What ffmpeg 6 writes, as it wrote it for a test video.</summary>
    internal static string FfmpegPlaylist(bool complete) =>
        "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:5\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-PLAYLIST-TYPE:EVENT\n"
        + "#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:5.000000,\nsegment00000.m4s\n#EXTINF:5.000000,\nsegment00001.m4s\n"
        + (complete ? "#EXT-X-ENDLIST\n" : string.Empty);

    private static string After(IReadOnlyList<string> arguments, string option)
    {
        var index = arguments.ToList().IndexOf(option);
        Assert.True(index >= 0, $"{option} is missing");
        return arguments[index + 1];
    }

    private static IEnumerable<string> Values(IReadOnlyList<string> arguments, string option) =>
        arguments.Select((argument, index) => (argument, index)).Where(pair => pair.argument == option).Select(pair => arguments[pair.index + 1]);
}

/// <summary>What yt-dlp's <c>--dump-json</c> prints, cut down to what the plugin reads.</summary>
internal static class YtDlpJson
{
    public static string Separate(string vcodec = "avc1.640028", string acodec = "mp4a.40.2", double duration = 150.5, int width = 0, int height = 0) =>
        $$$"""
        {"id":"abcdefghijk","duration":{{{duration.ToString(System.Globalization.CultureInfo.InvariantCulture)}}},"requested_formats":[
          {"format_id":"137","url":"https://rr1.googlevideo.com/videoplayback?itag=137","protocol":"https","vcodec":"{{{vcodec}}}","acodec":"none",{{{(width > 0 ? $"\"width\":{width},\"height\":{height}," : string.Empty)}}}
           "http_headers":{"User-Agent":"Mozilla/5.0 (test)","Accept-Language":"en-us,en;q=0.5"}},
          {"format_id":"140","url":"https://rr1.googlevideo.com/videoplayback?itag=140","protocol":"https","vcodec":"none","acodec":"{{{acodec}}}",
           "http_headers":{"User-Agent":"Mozilla/5.0 (test)","Accept-Language":"en-us,en;q=0.5"}
          }
        ]}
        """;

    public static string Combined(
        string url = "https://manifest.googlevideo.com/api/manifest/hls_playlist/index.m3u8",
        string protocol = "m3u8_native",
        string vcodec = "avc1.640028",
        string acodec = "mp4a.40.2",
        string headers = """{"User-Agent":"Mozilla/5.0 (test)"}""") =>
        $$$"""{"id":"abcdefghijk","duration":120,"url":"{{{url}}}","protocol":"{{{protocol}}}","vcodec":"{{{vcodec}}}","acodec":"{{{acodec}}}","http_headers":{{{headers}}} }""";
}
