using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class ClipsTests
{
    private static readonly ClipSource Movie = new("/media/Dune (2021)/Dune (2021).mkv", TimeSpan.FromMinutes(155), 0, ClipDynamicRange.Sdr, 1);

    [Fact]
    public void StartsAQuarterOfTheWayInForTwoMinutes()
    {
        Assert.Equal((TimeSpan.FromMinutes(38.75), TimeSpan.FromMinutes(2)), Clips.Span(TimeSpan.FromMinutes(155)));
    }

    [Fact]
    public void RunsNoFurtherThanTheEndOfAShortFilm()
    {
        Assert.Equal((TimeSpan.FromSeconds(20), TimeSpan.FromSeconds(60)), Clips.Span(TimeSpan.FromSeconds(80)));
    }

    [Fact]
    public void MakesNoneOfAVideoUnderAMinute()
    {
        Assert.Null(Clips.Span(TimeSpan.FromSeconds(59)));
        Assert.NotNull(Clips.Obstacle(Movie with { Runtime = TimeSpan.FromSeconds(59) }, ToneMapping.Default));
    }

    [Fact]
    public void MakesNoneOfHdrWithoutTonemapx()
    {
        Assert.NotNull(Clips.Obstacle(Movie with { DynamicRange = ClipDynamicRange.Pq }, null));
        Assert.NotNull(Clips.Obstacle(Movie with { DynamicRange = ClipDynamicRange.Hlg }, null));
        Assert.Null(Clips.Obstacle(Movie with { DynamicRange = ClipDynamicRange.Pq }, ToneMapping.Default));
        Assert.Null(Clips.Obstacle(Movie, null));
    }

    [Fact]
    public void CutsTheClipFromTheFile()
    {
        var arguments = Clips.Arguments(Movie, "/work/clip.mp4", null);

        Assert.Equal("2325", After(arguments, "-ss"));
        Assert.Equal("120", After(arguments, "-t"));
        Assert.Equal(Movie.Path, After(arguments, "-i"));
        Assert.True(arguments.ToList().IndexOf("-ss") < arguments.ToList().IndexOf("-i"), "Seeks the input, which is quick");
        Assert.Equal(["-y", "/work/clip.mp4"], arguments.TakeLast(2));
    }

    [Fact]
    public void TakesThePictureAndSoundItWasGiven()
    {
        var arguments = Clips.Arguments(Movie with { VideoStream = 1, AudioStream = 3 }, "/work/clip.mp4", null).ToList();

        Assert.Equal(["0:1", "0:3"], arguments.Select((argument, index) => (argument, index)).Where(pair => pair.argument == "-map").Select(pair => arguments[pair.index + 1]));
        Assert.Equal("-1", After(arguments, "-map_metadata"));
        Assert.Equal("-1", After(arguments, "-map_chapters"));
    }

    [Fact]
    public void EncodesAsTheTrailersAre()
    {
        var arguments = Clips.Arguments(Movie, "/work/clip.mp4", null);

        Assert.Equal("libx264", After(arguments, "-c:v"));
        Assert.Equal("aac", After(arguments, "-c:a"));
        Assert.Equal("2", After(arguments, "-ac"));
        Assert.Equal("+faststart", After(arguments, "-movflags"));
        Assert.Equal(@"scale=w=min(1920\,iw):h=min(1080\,ih):force_original_aspect_ratio=decrease:force_divisible_by=2,format=yuv420p", After(arguments, "-vf"));
    }

    [Fact]
    public void LeavesOutSoundAFileHasNone()
    {
        var arguments = Clips.Arguments(Movie with { AudioStream = null }, "/work/clip.mp4", null);

        Assert.Contains("-an", arguments);
        Assert.DoesNotContain("-c:a", arguments);
        Assert.Single(arguments, argument => argument == "-map");
    }

    [Fact]
    public void ToneMapsHdrAsTheServerDoes()
    {
        var arguments = Clips.Arguments(Movie with { DynamicRange = ClipDynamicRange.Pq }, "/work/clip.mp4", ToneMapping.Default);

        Assert.Equal(
            @"setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc,scale=w=min(1920\,iw):h=min(1080\,ih):force_original_aspect_ratio=decrease:force_divisible_by=2,tonemapx=tonemap=bt2390:desat=0:peak=100:t=bt709:m=bt709:p=bt709:format=yuv420p",
            After(arguments, "-vf"));
    }

    [Fact]
    public void ReadsHlgAsHlg()
    {
        var arguments = Clips.Arguments(Movie with { DynamicRange = ClipDynamicRange.Hlg }, "/work/clip.mp4", ToneMapping.Default);

        Assert.StartsWith("setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc,", After(arguments, "-vf"));
    }

    [Fact]
    public void FollowsTheServersToneMappingSettings()
    {
        var arguments = Clips.Arguments(Movie with { DynamicRange = ClipDynamicRange.Pq }, "/work/clip.mp4", new ToneMapping("hable", 0.5, 400, 1.5, "tv"));

        Assert.EndsWith("tonemapx=tonemap=hable:desat=0.5:peak=400:t=bt709:m=bt709:p=bt709:format=yuv420p:param=1.5:range=tv", After(arguments, "-vf"));
    }

    private static string After(IReadOnlyList<string> arguments, string option)
    {
        var index = arguments.ToList().IndexOf(option);
        Assert.True(index >= 0, $"{option} is missing");
        return arguments[index + 1];
    }
}
