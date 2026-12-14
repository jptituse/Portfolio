using System.Net;
using System.Security.Cryptography;
using System.Text;

namespace Jellyfin.Plugin.Portfolio.Tests.Tools;

/// <summary>
/// GitHub's releases, as the tools' installer asks them: files by URL, 404 for the rest, or out of reach
/// altogether. Records what was asked.
/// </summary>
public sealed class FakeGitHub : HttpMessageHandler, IHttpClientFactory
{
    private readonly Dictionary<string, byte[]> _files = [];

    public List<string> Requests { get; } = [];

    public bool IsReachable { get; set; } = true;

    /// <summary>Whether it answers so slowly that HttpClient gives up, as it does with a TaskCanceledException.</summary>
    public bool TimesOut { get; set; }

    public static string Sha256(byte[] bytes) => Convert.ToHexStringLower(SHA256.HashData(bytes));

    public void Serve(string url, byte[] content) => _files[url] = content;

    public void Serve(string url, string content) => Serve(url, Encoding.UTF8.GetBytes(content));

    public HttpClient CreateClient(string name) => new(this, disposeHandler: false);

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var url = request.RequestUri!.ToString();
        Requests.Add(url);
        if (!IsReachable)
        {
            throw new HttpRequestException("No route to host");
        }

        if (TimesOut)
        {
            throw new TaskCanceledException("The request was canceled due to the configured HttpClient.Timeout of 100 seconds elapsing.");
        }

        return Task.FromResult(_files.TryGetValue(url, out var content)
            ? new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(content) }
            : new HttpResponseMessage(HttpStatusCode.NotFound));
    }
}
