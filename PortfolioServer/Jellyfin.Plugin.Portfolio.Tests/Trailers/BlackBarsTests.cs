using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

/// <summary>Black bars burned into a picture, found from what ffmpeg's cropdetect logs.</summary>
public sealed class BlackBarsTests
{
    [Fact]
    public void FindsAWidescreenPictureLetterboxedIn16By9()
    {
        // As ffmpeg 6 logged it for a 2.39:1 picture in 1920 by 1080, after two seconds of black.
        var log = """
            [Parsed_cropdetect_0 @ 0x6000] x1:1919 x2:0 y1:1079 y2:0 w:-1918 h:-1078 x:1920 y:1080 pts:0 t:0.000000 limit:0.094000 crop=-1918:-1078:1920:1080
            [Parsed_cropdetect_0 @ 0x6000] x1:0 x2:1919 y1:138 y2:941 w:1920 h:804 x:0 y:138 pts:25600 t:2.083333 limit:0.094000 crop=1920:804:0:138
            [Parsed_cropdetect_0 @ 0x6000] x1:0 x2:1919 y1:138 y2:941 w:1920 h:804 x:0 y:138 pts:37888 t:3.083333 limit:0.094000 crop=1920:804:0:138
            [Parsed_cropdetect_0 @ 0x6000] x1:0 x2:1919 y1:138 y2:941 w:1920 h:804 x:0 y:138 pts:50176 t:4.083333 limit:0.094000 crop=1920:804:0:138
            [Parsed_cropdetect_0 @ 0x6000] x1:0 x2:1919 y1:138 y2:941 w:1920 h:804 x:0 y:138 pts:62464 t:5.083333 limit:0.094000 crop=1920:804:0:138
            [Parsed_cropdetect_0 @ 0x6000] x1:798 x2:1123 y1:496 y2:582 w:326 h:86 x:798 y:496 pts:99328 t:8.083333 limit:0.094000 crop=326:86:798:496
            """;

        Assert.Equal(new PictureCrop(1920, 804, 0, 138), BlackBars.Crop(log, 1920, 1080));
        Assert.Equal("crop=1920:804:0:138", BlackBars.Crop(log, 1920, 1080)!.Filter);
    }

    [Fact]
    public void FindsAPillarboxedPicture()
    {
        Assert.Equal(new PictureCrop(1440, 1080, 240, 0), BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 0, left: 240), 1920, 1080));
    }

    [Fact]
    public void LetsAFewFramesReachIntoTheBars()
    {
        // A full-frame title card among twenty frames of the film.
        var log = FakeTools.CropLog(3840, 2160, top: 276, frames: 20) + FakeTools.CropLog(3840, 2160, top: 0, frames: 2);

        Assert.Equal(new PictureCrop(3840, 1608, 0, 276), BlackBars.Crop(log, 3840, 2160));
    }

    [Fact]
    public void LeavesPictureThatReachesIntoTheBarsOften()
    {
        // Half the frames are full height, as a film that changes its shape is.
        var log = FakeTools.CropLog(1920, 1080, top: 138, frames: 10) + FakeTools.CropLog(1920, 1080, top: 0, frames: 10);

        Assert.Null(BlackBars.Crop(log, 1920, 1080));
    }

    [Fact]
    public void KeepsSubtitlesInTheBottomBar()
    {
        var film = FakeTools.CropLog(1920, 1080, top: 138, frames: 14);
        var subtitled = string.Concat(Enumerable.Repeat(
            "x1:0 x2:1919 y1:138 y2:1039 w:1920 h:902 x:0 y:138 pts:0 t:0.000000 crop=1920:902:0:138\n",
            6));

        // Cropped as little at the top as at the bottom, where the subtitles are.
        Assert.Equal(new PictureCrop(1920, 1000, 0, 40), BlackBars.Crop(film + subtitled, 1920, 1080));
    }

    [Fact]
    public void LeavesAPictureWithoutBarsAsItIs()
    {
        Assert.Null(BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 0), 1920, 1080));
        // A line or two of dark edge isn't a bar.
        Assert.Null(BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 4), 1920, 1080));
    }

    [Fact]
    public void TellsNothingFromTooFewFrames()
    {
        Assert.Null(BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 138, frames: 3), 1920, 1080));
        Assert.Null(BlackBars.Crop(string.Empty, 1920, 1080));
        Assert.Null(BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 138), 0, 0));
    }

    [Fact]
    public void TakesACropOfLessThanHalfThePictureForAMisreading()
    {
        Assert.Null(BlackBars.Crop(FakeTools.CropLog(1920, 1080, top: 300), 1920, 1080));
    }

    [Fact]
    public void ReadsPointsSpreadThroughThePart()
    {
        Assert.Equal(
            [TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(30), TimeSpan.FromSeconds(50), TimeSpan.FromSeconds(70), TimeSpan.FromSeconds(90)],
            BlackBars.Points(TimeSpan.Zero, TimeSpan.FromSeconds(100), 5));
        Assert.Equal(
            [TimeSpan.FromMinutes(31), TimeSpan.FromMinutes(33)],
            BlackBars.Points(TimeSpan.FromMinutes(30), TimeSpan.FromMinutes(4), 2));
        Assert.Empty(BlackBars.Points(TimeSpan.Zero, TimeSpan.Zero, 5));
    }

    [Fact]
    public void ReadsAFewFramesFromTheKeyframeBeforeEachPointInOneRun()
    {
        var arguments = BlackBars.Arguments(
            "https://rr1.googlevideo.com/videoplayback",
            [TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(30.5)],
            inputOptions: ["-user_agent", "Mozilla/5.0 (test)"]).ToList();

        Assert.Equal(
            [
                "-hide_banner", "-nostdin", "-loglevel", "info",
                "-user_agent", "Mozilla/5.0 (test)", "-ss", "10", "-noaccurate_seek", "-i", "https://rr1.googlevideo.com/videoplayback",
                "-user_agent", "Mozilla/5.0 (test)", "-ss", "30.5", "-noaccurate_seek", "-i", "https://rr1.googlevideo.com/videoplayback",
                "-map", "0:v:0", "-frames:v", "3", "-vf", "cropdetect=limit=0.094:round=2:reset=1:skip=0", "-an", "-sn", "-dn", "-f", "null", "-",
                "-map", "1:v:0", "-frames:v", "3", "-vf", "cropdetect=limit=0.094:round=2:reset=1:skip=0", "-an", "-sn", "-dn", "-f", "null", "-",
            ],
            arguments);
        Assert.True(BlackBars.IsDetection(arguments));
        Assert.Contains("2:3", BlackBars.Arguments("/media/Dune.mkv", [TimeSpan.Zero, TimeSpan.Zero, TimeSpan.Zero], stream: "3"));
    }
}
