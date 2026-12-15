using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class CaptionsTests
{
    private readonly FakeCaptionLanguages _languages = new();

    [Fact]
    public void WantsTheLanguagesTheMostUsersSeeSubtitlesInFirst()
    {
        _languages.Users.AddRange(["fre", "spa", "spa", null, "eng"]);

        Assert.Equal(["spa", "eng", "fre"], Captions.Wanted(_languages).Select(language => language.Code));
    }

    [Fact]
    public void WantsEnglishForSomeoneWithNoLanguage()
    {
        _languages.Users.AddRange([null, " "]);

        var wanted = Assert.Single(Captions.Wanted(_languages));
        Assert.Equal("eng", wanted.Code);
        Assert.Equal(["en"], wanted.YouTubeCodes);
    }

    [Fact]
    public void WantsAtMostFourLanguages()
    {
        _languages.Users.AddRange(["eng", "spa", "fre", "ger", "jpn", "heb"]);

        Assert.Equal(Captions.MostLanguages, Captions.Wanted(_languages).Count);
    }

    [Fact]
    public void NamesALanguageAsYouTubeDoes()
    {
        Assert.Equal(["es"], Captions.Language(_languages, "spa")!.YouTubeCodes);
        Assert.Equal(["he", "iw"], Captions.Language(_languages, "heb")!.YouTubeCodes);
        // One the server can't name in two letters is tried as it is.
        Assert.Equal(["fil"], Captions.Language(_languages, "fil")!.YouTubeCodes.Take(1));
        Assert.Null(Captions.Language(_languages, "../../etc"));
    }

    [Fact]
    public void ChoosesCaptionsSomeoneUploadedFirst()
    {
        var info = FakeCaptions.Info(uploaded: ["es-419"], automatic: ["es", "en-orig"]);

        Assert.Equal("es-419", Captions.Choose(info, [Spanish])["spa"]);
    }

    [Fact]
    public void ChoosesUploadedCaptionsNamedJustSoBeforeARegionsOwn()
    {
        var info = FakeCaptions.Info(uploaded: ["es-419", "es"]);

        Assert.Equal("es", Captions.Choose(info, [Spanish])["spa"]);
    }

    [Fact]
    public void ChoosesYouTubesOwnWhereNobodyUploadedAny()
    {
        Assert.Equal("es", Captions.Choose(FakeCaptions.Info(uploaded: ["en"], automatic: ["es-en", "es"]), [Spanish])["spa"]);
        Assert.Equal("es-orig", Captions.Choose(FakeCaptions.Info(automatic: ["es-orig"]), [Spanish])["spa"]);
        // Translated from what someone uploaded in English.
        Assert.Equal("es-en", Captions.Choose(FakeCaptions.Info(uploaded: ["en"], automatic: ["es-en"]), [Spanish])["spa"]);
    }

    [Fact]
    public void ChoosesNoneInALanguageYouTubeHasNoneIn()
    {
        Assert.Empty(Captions.Choose(FakeCaptions.Info(automatic: ["fr"]), [Spanish]));
        Assert.Empty(Captions.Choose("not json", [Spanish]));
    }

    [Fact]
    public void ChoosesByTheCodesYouTubeHasForALanguage()
    {
        var hebrew = Captions.Language(_languages, "heb")!;

        Assert.Equal("iw", Captions.Choose(FakeCaptions.Info(automatic: ["iw"]), [hebrew])["heb"]);
    }

    [Fact]
    public void SaysWhenTheLinksToCaptionsStopWorking()
    {
        var info = FakeCaptions.Info(automatic: ["es"], expire: 1_797_000_000);

        Assert.Equal(DateTimeOffset.FromUnixTimeSeconds(1_797_000_000), Captions.Expiry(info, ["es"]));
        Assert.Null(Captions.Expiry(info, ["fr"]));
    }

    [Fact]
    public void ConvertsYouTubesCaptionsToSrt()
    {
        const string Json3 = """
            {"events":[
              {"tStartMs":0,"dDurationMs":1500,"segs":[{"utf8":"Fear is"},{"utf8":" the mind-killer."}]},
              {"tStartMs":2000,"dDurationMs":1000,"segs":[{"utf8":"I will\nface my fear."}]}
            ]}
            """;

        Assert.Equal(
            "1\n00:00:00,000 --> 00:00:01,500\nFear is the mind-killer.\n\n2\n00:00:02,000 --> 00:00:03,000\nI will\nface my fear.\n\n",
            Captions.ToSrt(Json3));
    }

    [Fact]
    public void ShowsOneLineOfSpeechRecognitionAtATime()
    {
        // YouTube rolls its recognized lines up, each showing on until the one after next starts, and appends
        // a line break to a window as its own event.
        const string Json3 = """
            {"events":[
              {"tStartMs":0,"dDurationMs":10000,"wWinId":1},
              {"tStartMs":100,"dDurationMs":4000,"wWinId":1,"segs":[{"utf8":"one"},{"utf8":" two","tOffsetMs":400}]},
              {"tStartMs":2000,"dDurationMs":2100,"wWinId":1,"aAppend":1,"segs":[{"utf8":"\n"}]},
              {"tStartMs":2000,"dDurationMs":4000,"wWinId":1,"segs":[{"utf8":"three"}]}
            ]}
            """;

        Assert.Equal(
            "1\n00:00:00,100 --> 00:00:02,000\none two\n\n2\n00:00:02,000 --> 00:00:06,000\nthree\n\n",
            Captions.ToSrt(Json3));
    }

    [Fact]
    public void HasNoSrtOfCaptionsWithNothingInThem()
    {
        Assert.Null(Captions.ToSrt("""{"events":[{"tStartMs":0,"dDurationMs":1000,"segs":[{"utf8":"\n"}]}]}"""));
        Assert.Null(Captions.ToSrt("not json"));
    }

    private static CaptionLanguage Spanish => new("spa", ["es"]);
}
