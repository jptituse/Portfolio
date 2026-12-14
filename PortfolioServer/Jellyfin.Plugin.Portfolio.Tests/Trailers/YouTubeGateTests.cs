using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class YouTubeGateTests
{
    private readonly ManualTime _time = new();
    private readonly YouTubeGate _youTube;

    public YouTubeGateTests() => _youTube = new YouTubeGate(_time);

    [Fact]
    public void LooksUpAsManyAsMayBeInAnHour()
    {
        for (var lookup = 0; lookup < YouTubeGate.OnRequestHourlyLimit; lookup++)
        {
            Assert.Equal(YouTubeAnswer.Open, _youTube.LookUpOnRequest());
            _time.Advance(TimeSpan.FromSeconds(10));
        }

        Assert.Equal(YouTubeAnswer.Busy, _youTube.LookUpOnRequest());
    }

    [Fact]
    public void LooksUpMoreAsTheHourMovesOn()
    {
        for (var lookup = 0; lookup < YouTubeGate.OnRequestHourlyLimit; lookup++)
        {
            _youTube.LookUpOnRequest();
        }

        _time.Advance(TimeSpan.FromHours(1));

        Assert.Equal(YouTubeAnswer.Open, _youTube.LookUpOnRequest());
    }

    [Fact]
    public void DoesntCountWhatItTurnedDown()
    {
        for (var lookup = 0; lookup < YouTubeGate.OnRequestHourlyLimit; lookup++)
        {
            _youTube.LookUpOnRequest();
        }

        _time.Advance(TimeSpan.FromMinutes(59));
        _youTube.LookUpOnRequest();
        _time.Advance(TimeSpan.FromMinutes(1));

        Assert.Equal(YouTubeAnswer.Open, _youTube.LookUpOnRequest());
    }

    [Fact]
    public void AsksNothingForAnHourOnceTurnedAway()
    {
        _youTube.Blocked();
        _time.Advance(YouTubeGate.BlockedFor - TimeSpan.FromSeconds(1));
        Assert.True(_youTube.IsBlocked);
        Assert.Equal(YouTubeAnswer.Blocked, _youTube.LookUpOnRequest());

        _time.Advance(TimeSpan.FromSeconds(1));

        Assert.False(_youTube.IsBlocked);
        Assert.Equal(YouTubeAnswer.Open, _youTube.LookUpOnRequest());
    }
}
