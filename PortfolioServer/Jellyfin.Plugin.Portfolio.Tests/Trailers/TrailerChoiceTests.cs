using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class TrailerChoiceTests
{
    [Fact]
    public void PrefersAnOfficialTrailer()
    {
        var official = new RemoteTrailer("https://www.youtube.com/watch?v=official", "Official Trailer 2");
        RemoteTrailer[] trailers =
        [
            new("https://www.youtube.com/watch?v=teaser", "Teaser"),
            new("https://www.youtube.com/watch?v=trailer", "Trailer"),
            official,
        ];

        Assert.Equal(official, TrailerChoice.Best(trailers));
    }

    [Fact]
    public void PrefersAnyTrailerOverTeasersInTMDbsOrder()
    {
        RemoteTrailer[] trailers =
        [
            new("https://www.youtube.com/watch?v=teaser", "Teaser"),
            new("https://www.youtube.com/watch?v=first", "Final Trailer"),
            new("https://www.youtube.com/watch?v=second", "Trailer"),
        ];

        Assert.Equal("https://www.youtube.com/watch?v=first", TrailerChoice.Best(trailers)?.Url);
    }

    [Fact]
    public void TakesTheFirstWithoutATrailerAmongThem()
    {
        RemoteTrailer[] trailers =
        [
            new("https://www.youtube.com/watch?v=teaser", "Teaser"),
            new("https://www.youtube.com/watch?v=clip", null),
        ];

        Assert.Equal("https://www.youtube.com/watch?v=teaser", TrailerChoice.Best(trailers)?.Url);
    }

    [Fact]
    public void TakesOnlyYouTubes()
    {
        RemoteTrailer[] trailers =
        [
            new("https://vimeo.com/123", "Official Trailer"),
            new("https://youtu.be/short", "Teaser"),
        ];

        Assert.Equal("https://youtu.be/short", TrailerChoice.Best(trailers)?.Url);
        Assert.Null(TrailerChoice.Best([new RemoteTrailer("https://vimeo.com/123", "Official Trailer")]));
        Assert.Null(TrailerChoice.Best([]));
    }

    [Theory]
    [InlineData("https://www.youtube.com/watch?v=abc", true)]
    [InlineData("http://youtube.com/watch?v=abc", true)]
    [InlineData("https://m.youtube.com/watch?v=abc", true)]
    [InlineData("https://youtu.be/abc", true)]
    [InlineData("https://www.youtube.com.example.com/watch?v=abc", false)]
    [InlineData("file:///etc/passwd", false)]
    [InlineData("-o /tmp/x", false)]
    [InlineData("", false)]
    public void KnowsYouTubesLinks(string url, bool isOnYouTube)
    {
        Assert.Equal(isOnYouTube, TrailerChoice.IsOnYouTube(url));
    }
}
