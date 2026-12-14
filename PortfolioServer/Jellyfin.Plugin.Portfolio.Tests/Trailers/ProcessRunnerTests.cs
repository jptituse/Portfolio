using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public class ProcessRunnerTests
{
    private readonly ProcessRunner _runner = new();

    [Fact]
    public async Task GivesWhatTheProgramSaidAndHowItEnded()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var result = await _runner.RunAsync("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"], TimeSpan.FromSeconds(30), CancellationToken.None);

        Assert.Equal(new ProcessResult(3, "out\n", "err\n"), result);
    }

    [Fact]
    public async Task PassesEachArgumentAsItIs()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var result = await _runner.RunAsync("/bin/sh", ["-c", "printf '%s|' \"$@\"", "sh", "Dune (2021)", "$HOME; rm -rf /", "-o x"], TimeSpan.FromSeconds(30), CancellationToken.None);

        Assert.Equal("Dune (2021)|$HOME; rm -rf /|-o x|", result.Output);
    }

    [Fact]
    public async Task StopsAProgramThatRunsOutOfTime()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        var result = await _runner.RunAsync("/bin/sh", ["-c", "sleep 30"], TimeSpan.FromMilliseconds(200), CancellationToken.None);

        Assert.Equal(-1, result.ExitCode);
    }

    [Fact]
    public async Task StopsAProgramWhenCancelled()
    {
        if (OperatingSystem.IsWindows())
        {
            return;
        }

        using var cancellation = new CancellationTokenSource(TimeSpan.FromMilliseconds(200));

        await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => _runner.RunAsync("/bin/sh", ["-c", "sleep 30"], TimeSpan.FromSeconds(30), cancellation.Token));
    }
}
