using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using Jellyfin.Plugin.Portfolio.Tools;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Tools;

public sealed class ToolInstallerTests : IDisposable
{
    private static readonly ToolPlatform Linux = ToolPlatform.For(ServerOS.Linux, Architecture.X64)!;
    private static readonly byte[] YtDlp = Encoding.UTF8.GetBytes("yt-dlp, the latest");
    private static readonly byte[] Deno = Encoding.UTF8.GetBytes("deno, the latest");

    private readonly TemporaryFolder _folder = new();
    private readonly FakeGitHub _gitHub = new();
    private readonly ToolInstaller _installer;

    public ToolInstallerTests()
    {
        _installer = new ToolInstaller(_gitHub, NullLogger<ToolInstaller>.Instance);
    }

    private string YtDlpPath => Path.Combine(_folder.Path, "yt-dlp");

    private string DenoPath => Path.Combine(_folder.Path, "deno");

    public void Dispose()
    {
        _folder.Dispose();
        _gitHub.Dispose();
    }

    [Fact]
    public async Task InstallsYtDlpsLatestRelease()
    {
        ServeYtDlp(YtDlp);

        var path = await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal(YtDlpPath, path);
        Assert.Equal(YtDlp, await File.ReadAllBytesAsync(path));
        if (!OperatingSystem.IsWindows())
        {
            Assert.True(File.GetUnixFileMode(path).HasFlag(UnixFileMode.UserExecute));
        }
    }

    [Fact]
    public async Task KeepsAYtDlpThatsCurrentWithoutDownloadingIt()
    {
        ServeYtDlp(YtDlp);
        await File.WriteAllBytesAsync(YtDlpPath, YtDlp);

        await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.DoesNotContain(ToolInstaller.YtDlpReleases + "yt-dlp_linux", _gitHub.Requests);
    }

    [Fact]
    public async Task ReplacesAnOutdatedYtDlp()
    {
        ServeYtDlp(YtDlp);
        await File.WriteAllTextAsync(YtDlpPath, "yt-dlp, from last month");

        await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal(YtDlp, await File.ReadAllBytesAsync(YtDlpPath));
    }

    [Fact]
    public async Task TurnsDownADownloadThatDoesntMatchItsChecksum()
    {
        _gitHub.Serve(ToolInstaller.YtDlpReleases + "SHA2-256SUMS", $"{FakeGitHub.Sha256(YtDlp)}  yt-dlp_linux\n");
        _gitHub.Serve(ToolInstaller.YtDlpReleases + "yt-dlp_linux", Encoding.UTF8.GetBytes("tampered with"));

        await Assert.ThrowsAsync<InvalidDataException>(() => _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None));

        Assert.Empty(Directory.EnumerateFileSystemEntries(_folder.Path));
    }

    [Fact]
    public async Task KeepsTheYtDlpItHasWhileGitHubIsOutOfReach()
    {
        await File.WriteAllTextAsync(YtDlpPath, "yt-dlp, from last month");
        _gitHub.IsReachable = false;

        var path = await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal("yt-dlp, from last month", await File.ReadAllTextAsync(path));
    }

    [Fact]
    public async Task KeepsTheYtDlpItHasWhileGitHubIsTooSlow()
    {
        await File.WriteAllTextAsync(YtDlpPath, "yt-dlp, from last month");
        _gitHub.TimesOut = true;

        var path = await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal("yt-dlp, from last month", await File.ReadAllTextAsync(path));
    }

    [Fact]
    public async Task StopsWhenCancelledEvenWithAYtDlpToFallBackOn()
    {
        await File.WriteAllTextAsync(YtDlpPath, "yt-dlp, from last month");
        ServeYtDlp(YtDlp);
        using var cancellation = new CancellationTokenSource();
        await cancellation.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => _installer.EnsureYtDlpAsync(_folder.Path, Linux, cancellation.Token));
    }

    [Fact]
    public async Task KeepsTheYtDlpItHasWhenAnUpdateDoesntCheckOut()
    {
        await File.WriteAllTextAsync(YtDlpPath, "yt-dlp, from last month");
        _gitHub.Serve(ToolInstaller.YtDlpReleases + "SHA2-256SUMS", $"{FakeGitHub.Sha256(YtDlp)}  yt-dlp_linux\n");
        _gitHub.Serve(ToolInstaller.YtDlpReleases + "yt-dlp_linux", Encoding.UTF8.GetBytes("tampered with"));

        var path = await _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal("yt-dlp, from last month", await File.ReadAllTextAsync(path));
    }

    [Fact]
    public async Task FailsWithNoYtDlpWhileGitHubIsOutOfReach()
    {
        _gitHub.IsReachable = false;

        await Assert.ThrowsAsync<HttpRequestException>(() => _installer.EnsureYtDlpAsync(_folder.Path, Linux, CancellationToken.None));
    }

    [Fact]
    public async Task InstallsDenoFromItsZip()
    {
        ServeDeno(Deno, Zip(("deno", Deno)));

        var path = await _installer.EnsureDenoAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.Equal(DenoPath, path);
        Assert.Equal(Deno, await File.ReadAllBytesAsync(path));
        Assert.Equal(["deno"], Directory.EnumerateFileSystemEntries(_folder.Path).Select(Path.GetFileName));
    }

    [Fact]
    public async Task KeepsADenoThatsCurrentWithoutDownloadingItsZip()
    {
        ServeDeno(Deno, Zip(("deno", Deno)));
        await File.WriteAllBytesAsync(DenoPath, Deno);

        await _installer.EnsureDenoAsync(_folder.Path, Linux, CancellationToken.None);

        Assert.DoesNotContain(ToolInstaller.DenoReleases + "deno-x86_64-unknown-linux-gnu.zip", _gitHub.Requests);
    }

    [Fact]
    public async Task TurnsDownADenoWhoseProgramDoesntMatchItsChecksum()
    {
        ServeDeno(Deno, Zip(("deno", Encoding.UTF8.GetBytes("tampered with"))));

        await Assert.ThrowsAsync<InvalidDataException>(() => _installer.EnsureDenoAsync(_folder.Path, Linux, CancellationToken.None));

        Assert.Empty(Directory.EnumerateFileSystemEntries(_folder.Path));
    }

    private static byte[] Zip(params (string Name, byte[] Content)[] entries)
    {
        using var stream = new MemoryStream();
        using (var archive = new ZipArchive(stream, ZipArchiveMode.Create, leaveOpen: true))
        {
            foreach (var (name, content) in entries)
            {
                using var entry = archive.CreateEntry(name).Open();
                entry.Write(content);
            }
        }

        return stream.ToArray();
    }

    private void ServeYtDlp(byte[] content)
    {
        _gitHub.Serve(
            ToolInstaller.YtDlpReleases + "SHA2-256SUMS",
            $"{FakeGitHub.Sha256(Encoding.UTF8.GetBytes("windows"))}  yt-dlp.exe\n{FakeGitHub.Sha256(content)}  yt-dlp_linux\n");
        _gitHub.Serve(ToolInstaller.YtDlpReleases + "yt-dlp_linux", content);
    }

    private void ServeDeno(byte[] program, byte[] zip)
    {
        const string Release = "deno-x86_64-unknown-linux-gnu";
        _gitHub.Serve($"{ToolInstaller.DenoReleases}{Release}.sha256sum", $"{FakeGitHub.Sha256(program)}  deno\n");
        _gitHub.Serve($"{ToolInstaller.DenoReleases}{Release}.zip.sha256sum", $"{FakeGitHub.Sha256(zip)}  {Release}.zip\n");
        _gitHub.Serve($"{ToolInstaller.DenoReleases}{Release}.zip", zip);
    }
}
