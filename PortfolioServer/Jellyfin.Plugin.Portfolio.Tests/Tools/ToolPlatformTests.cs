using System.Runtime.InteropServices;
using Jellyfin.Plugin.Portfolio.Tools;

namespace Jellyfin.Plugin.Portfolio.Tests.Tools;

public class ToolPlatformTests
{
    [Theory]
    [InlineData(ServerOS.Linux, Architecture.X64, "yt-dlp_linux", "x86_64-unknown-linux-gnu")]
    [InlineData(ServerOS.Linux, Architecture.Arm64, "yt-dlp_linux_aarch64", "aarch64-unknown-linux-gnu")]
    [InlineData(ServerOS.MacOS, Architecture.X64, "yt-dlp_macos", "x86_64-apple-darwin")]
    [InlineData(ServerOS.MacOS, Architecture.Arm64, "yt-dlp_macos", "aarch64-apple-darwin")]
    [InlineData(ServerOS.Windows, Architecture.X64, "yt-dlp.exe", "x86_64-pc-windows-msvc")]
    public void PicksTheToolsBuildsForTheServer(ServerOS os, Architecture architecture, string ytDlpAsset, string denoTarget)
    {
        var platform = ToolPlatform.For(os, architecture);

        Assert.NotNull(platform);
        Assert.Equal(ytDlpAsset, platform.YtDlpAsset);
        Assert.Equal(denoTarget, platform.DenoTarget);
    }

    [Fact]
    public void NamesTheToolsAsWindowsNamesPrograms()
    {
        var windows = ToolPlatform.For(ServerOS.Windows, Architecture.X64)!;
        var linux = ToolPlatform.For(ServerOS.Linux, Architecture.X64)!;

        Assert.Equal(("yt-dlp.exe", "deno.exe"), (windows.YtDlpFileName, windows.DenoFileName));
        Assert.Equal(("yt-dlp", "deno"), (linux.YtDlpFileName, linux.DenoFileName));
    }

    [Theory]
    [InlineData(ServerOS.Windows, Architecture.Arm64)]
    [InlineData(ServerOS.Linux, Architecture.Arm)]
    [InlineData(ServerOS.Linux, Architecture.X86)]
    public void HasNoBuildsWhereTheToolsHaveNone(ServerOS os, Architecture architecture)
    {
        Assert.Null(ToolPlatform.For(os, architecture));
    }
}
