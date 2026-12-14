using Jellyfin.Plugin.Portfolio.Tools;

namespace Jellyfin.Plugin.Portfolio.Tests.Tools;

public class ChecksumsTests
{
    private const string LinuxSum = "57fb976d662123be366065e364f0f4a8924007c2988c7b1ca3b309201333cc7a";
    private const string MacSum = "1f5896e8d8f6a29c97ce1b9831923284cbe852d086a52b9d7286065e5bbed619";

    [Fact]
    public void FindsAFilesChecksumAmongOthers()
    {
        var sums = $"4ecf269cf8d492df9a1e5c8b52658a2b531bb18cb7739045229707fa3d8c76b6  yt-dlp.exe\n{LinuxSum}  yt-dlp_linux\n{MacSum}  yt-dlp_macos\n";

        Assert.Equal(LinuxSum, Checksums.Find(sums, "yt-dlp_linux"));
        Assert.Equal(MacSum, Checksums.Find(sums, "yt-dlp_macos"));
    }

    [Fact]
    public void ReadsAFileMarkedAsReadInBinary()
    {
        Assert.Equal(LinuxSum, Checksums.Find($"{LinuxSum} *yt-dlp_linux\r\n", "yt-dlp_linux"));
    }

    [Fact]
    public void GivesChecksumsInLowercase()
    {
        Assert.Equal(LinuxSum, Checksums.Find($"{LinuxSum.ToUpperInvariant()}  yt-dlp_linux", "yt-dlp_linux"));
    }

    [Fact]
    public void FindsNothingForAFileItDoesntList()
    {
        Assert.Null(Checksums.Find($"{LinuxSum}  yt-dlp_linux_aarch64", "yt-dlp_linux"));
        Assert.Null(Checksums.Find("not a checksum  yt-dlp_linux", "yt-dlp_linux"));
        Assert.Null(Checksums.Find(string.Empty, "yt-dlp_linux"));
    }

    [Fact]
    public async Task ChecksumsAFile()
    {
        using var folder = new TemporaryFolder();
        var file = Path.Combine(folder.Path, "file");
        await File.WriteAllTextAsync(file, "abc", CancellationToken.None);

        Assert.Equal(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            await Checksums.OfFileAsync(file, CancellationToken.None));
    }
}
