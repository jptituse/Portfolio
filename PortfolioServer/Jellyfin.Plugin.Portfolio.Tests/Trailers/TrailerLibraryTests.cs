using Jellyfin.Data.Enums;
using Jellyfin.Plugin.Portfolio.Trailers;
using MediaBrowser.Model.Entities;
using MediaBrowser.Model.Globalization;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

/// <summary>What the library adapter works out itself, apart from the server.</summary>
public class TrailerLibraryTests
{
    [Fact]
    public void NumbersAFilesOwnStreamsAsFfmpegDoes()
    {
        // Jellyfin lists a subtitle file beside the movie with the movie's own streams.
        var external = new MediaStream { Index = 0, Type = MediaStreamType.Subtitle, IsExternal = true, Path = "/media/Dune/Dune.en.srt" };
        var picture = new MediaStream { Index = 1, Type = MediaStreamType.Video };
        var sound = new MediaStream { Index = 2, Type = MediaStreamType.Audio };
        var commentary = new MediaStream { Index = 3, Type = MediaStreamType.Audio };
        MediaStream[] streams = [external, picture, sound, commentary];

        Assert.Equal(0, TrailerLibrary.FfmpegIndex(streams, picture));
        Assert.Equal(1, TrailerLibrary.FfmpegIndex(streams, sound));
        Assert.Equal(2, TrailerLibrary.FfmpegIndex(streams, commentary));
        Assert.Equal(-1, TrailerLibrary.FfmpegIndex(streams, new MediaStream { Index = 4 }));
    }

    private static readonly CultureDto Japanese = new("ja", "Japanese", "ja", ["jpn"]);

    private static CultureDto? FindLanguage(string language) =>
        language is "ja" or "jpn" or "Japanese" ? Japanese : null;

    /// <summary>A Japanese film's file, dubbed into English, which the file plays by default.</summary>
    private static MediaStream[] DubbedSounds(bool marksOriginal = false) =>
    [
        new MediaStream { Index = 1, Type = MediaStreamType.Audio, Language = "eng", IsDefault = true },
        new MediaStream { Index = 2, Type = MediaStreamType.Audio, Language = "jpn", IsOriginal = marksOriginal },
        new MediaStream { Index = 3, Type = MediaStreamType.Audio, Language = "jpn", Title = "Commentary" },
    ];

    [Theory]
    [InlineData("ja")]
    [InlineData("Japanese")]
    public void TakesTheSoundInTheTitlesOriginalLanguageOverTheFilesDefault(string originalLanguage)
    {
        var sounds = DubbedSounds();

        Assert.Same(sounds[1], TrailerLibrary.OriginalSound(sounds, originalLanguage, FindLanguage));
    }

    [Fact]
    public void TakesTheTrackTheFileMarksOriginalFirst()
    {
        var sounds = DubbedSounds(marksOriginal: true);
        // Marked, it's taken whatever the title's metadata says.
        Assert.Same(sounds[1], TrailerLibrary.OriginalSound(sounds, "en", FindLanguage));
    }

    [Fact]
    public void TakesTheDefaultSoundWithoutATrackInTheOriginalLanguage()
    {
        var sounds = DubbedSounds();

        Assert.Same(sounds[0], TrailerLibrary.OriginalSound(sounds, "ko", FindLanguage));
        Assert.Same(sounds[0], TrailerLibrary.OriginalSound(sounds, null, FindLanguage));
        Assert.Null(TrailerLibrary.OriginalSound([], "ja", FindLanguage));
    }

    [Theory]
    [InlineData(VideoRange.SDR, 8, null, null, ClipDynamicRange.Sdr)]
    [InlineData(VideoRange.HDR, 10, null, "smpte2084", ClipDynamicRange.Pq)]
    [InlineData(VideoRange.HDR, 10, null, "arib-std-b67", ClipDynamicRange.Hlg)]
    [InlineData(VideoRange.HDR, null, "yuv420p10le", "smpte2084", ClipDynamicRange.Pq)]
    [InlineData(VideoRange.HDR, 8, null, "smpte2084", ClipDynamicRange.Sdr)]
    [InlineData(VideoRange.HDR, null, null, "smpte2084", ClipDynamicRange.Sdr)]
    [InlineData(VideoRange.Unknown, 10, null, null, ClipDynamicRange.Sdr)]
    public void ToneMapsWhatJellyfinWould(VideoRange range, int? bitDepth, string? pixelFormat, string? transfer, ClipDynamicRange expected)
    {
        Assert.Equal(expected, TrailerLibrary.DynamicRange(range, bitDepth, pixelFormat, transfer));
    }
}
