using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using Jellyfin.Plugin.Portfolio.Configuration;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Seerr;

/// <summary>Where the plugin reaches Seerr, and with what, from its settings.</summary>
/// <param name="Url">Seerr's address, without a trailing slash.</param>
/// <param name="ApiKey">Seerr's API key.</param>
/// <param name="ImportsUsers">Whether someone with no Seerr account is given one.</param>
internal sealed record SeerrSettings(Uri Url, string ApiKey, bool ImportsUsers)
{
    /// <summary>The settings, if the admin has set an address over HTTP or HTTPS and an API key.</summary>
    /// <param name="configuration">The plugin's settings.</param>
    /// <returns>The settings, else null.</returns>
    public static SeerrSettings? From(PluginConfiguration? configuration)
    {
        var address = configuration?.SeerrUrl.Trim().TrimEnd('/');
        var key = configuration?.SeerrApiKey.Trim();
        if (string.IsNullOrEmpty(address) || string.IsNullOrEmpty(key)
            || !Uri.TryCreate(address, UriKind.Absolute, out var url)
            || (url.Scheme != Uri.UriSchemeHttp && url.Scheme != Uri.UriSchemeHttps))
        {
            return null;
        }

        return new SeerrSettings(url, key, configuration!.ImportsSeerrUsers);
    }
}

/// <summary>Seerr couldn't be reached, or didn't answer as Seerr does.</summary>
internal sealed class SeerrUnavailableException : Exception
{
    /// <summary>Initializes a new instance of the <see cref="SeerrUnavailableException"/> class.</summary>
    /// <param name="message">What went wrong, without the API key.</param>
    /// <param name="innerException">What failed, if anything.</param>
    public SeerrUnavailableException(string message, Exception? innerException = null)
        : base(message, innerException)
    {
    }
}

/// <summary>
/// The Seerr that goes with the server, as the admin set it in the plugin's settings, which Portfolio's apps
/// reach through the server (<c>SeerrController</c>), so nobody signs in to Seerr in the app.
/// <para>
/// The plugin holds Seerr's API key, and acts with it as each person's own Seerr account, never as Seerr's
/// admin: Seerr 3.5.2 takes an API key with <c>X-API-User</c> as that user (its <c>checkUser</c>), so their
/// permissions and request limits apply. Their account is the one Seerr has for their Jellyfin account
/// (<c>GET /user/jellyfin/{id}</c>). Someone with none is imported, as Seerr's own Import Jellyfin Users does
/// (<c>POST /user/import-from-jellyfin</c>, with Seerr's default permissions), while the admin has that on:
/// only once Seerr's own Jellyfin lists them (<c>GET /settings/jellyfin/users</c>), since Seerr's import
/// doesn't check, so a Seerr that goes with another Jellyfin server gains nobody.
/// </para>
/// </summary>
public class SeerrConnection
{
    /// <summary>The name of the HTTP client the plugin reaches Seerr with, which keeps no cookies.</summary>
    internal const string HttpClientName = "Portfolio.Seerr";

    /// <summary>How long someone's Seerr account is taken as known, mine: one deleted in Seerr meanwhile
    /// turns their requests away until then.</summary>
    internal static readonly TimeSpan AccountLifetime = TimeSpan.FromMinutes(10);

    /// <summary>How long someone with no Seerr account, who couldn't be given one, is taken as having none,
    /// mine: the admin may add them meanwhile.</summary>
    internal static readonly TimeSpan NoAccountLifetime = TimeSpan.FromMinutes(5);

    /// <summary>How long an answer from Seerr is waited for, mine.</summary>
    internal static readonly TimeSpan Timeout = TimeSpan.FromSeconds(30);

    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    private readonly IHttpClientFactory _httpClientFactory;
    private readonly TimeProvider _time;
    private readonly ILogger<SeerrConnection> _logger;
    private readonly Func<SeerrSettings?> _settings;
    private readonly ConcurrentDictionary<string, (int? Account, DateTimeOffset Until)> _accounts = new();
    private readonly SemaphoreSlim _importing = new(1, 1);

    /// <summary>Initializes a new instance of the <see cref="SeerrConnection"/> class.</summary>
    /// <param name="httpClientFactory">Makes the HTTP client Seerr is reached with.</param>
    /// <param name="time">The time.</param>
    /// <param name="logger">The logger.</param>
    public SeerrConnection(IHttpClientFactory httpClientFactory, TimeProvider time, ILogger<SeerrConnection> logger)
        : this(httpClientFactory, time, logger, () => SeerrSettings.From(Plugin.Instance?.Configuration))
    {
    }

    /// <summary>Initializes a new instance of the <see cref="SeerrConnection"/> class, with its settings.</summary>
    /// <param name="httpClientFactory">Makes the HTTP client Seerr is reached with.</param>
    /// <param name="time">The time.</param>
    /// <param name="logger">The logger.</param>
    /// <param name="settings">The settings as they are now, read each time.</param>
    internal SeerrConnection(IHttpClientFactory httpClientFactory, TimeProvider time, ILogger<SeerrConnection> logger, Func<SeerrSettings?> settings)
    {
        _httpClientFactory = httpClientFactory;
        _time = time;
        _logger = logger;
        _settings = settings;
        if (Plugin.Instance is { } plugin)
        {
            // Another Seerr, or importing turned on, changes who has an account.
            plugin.ConfigurationChanged += (_, _) => ForgetAccounts();
        }
    }

    /// <summary>Gets a value indicating whether the admin has set Seerr up for the server.</summary>
    public bool IsConfigured => _settings() is not null;

    /// <summary>
    /// The Seerr account of someone on the server, by their Jellyfin user's identifier: the one Seerr has for
    /// them, else one given them now, if the admin has importing on and Seerr's Jellyfin lists them.
    /// </summary>
    /// <param name="jellyfinUserId">Their identifier on the server.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>Their Seerr account's identifier, or null if they have none, or Seerr isn't set up.</returns>
    /// <exception cref="SeerrUnavailableException">Seerr couldn't be reached, or didn't answer as Seerr does.</exception>
    public async Task<int?> AccountOfAsync(Guid jellyfinUserId, CancellationToken cancellationToken)
    {
        if (_settings() is not { } settings)
        {
            return null;
        }

        var key = JellyfinId(jellyfinUserId);
        if (_accounts.TryGetValue(key, out var known) && known.Until > _time.GetUtcNow())
        {
            return known.Account;
        }

        var account = await LookUpAsync(settings, key, cancellationToken).ConfigureAwait(false);
        if (account is null && settings.ImportsUsers)
        {
            account = await ImportAsync(settings, key, cancellationToken).ConfigureAwait(false);
        }

        _accounts[key] = (account, _time.GetUtcNow() + (account is null ? NoAccountLifetime : AccountLifetime));
        return account;
    }

    /// <summary>
    /// Sends a request to Seerr's API, as <paramref name="account"/>, or as Seerr's admin for none: with Seerr's
    /// CSRF token for one that changes something, which Seerr needs while its CSRF protection is on (Settings ›
    /// Network), API key or not.
    /// </summary>
    /// <param name="method">The HTTP method.</param>
    /// <param name="pathAndQuery">The path under <c>/api/v1</c>, without a leading slash, with its query.</param>
    /// <param name="body">The body, if any.</param>
    /// <param name="contentType">The body's type.</param>
    /// <param name="account">The Seerr account it acts as.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>Seerr's answer.</returns>
    /// <exception cref="SeerrUnavailableException">Seerr isn't set up, or couldn't be reached.</exception>
    public async Task<HttpResponseMessage> SendAsync(HttpMethod method, string pathAndQuery, byte[]? body, string? contentType, int? account, CancellationToken cancellationToken)
    {
        if (_settings() is not { } settings)
        {
            throw new SeerrUnavailableException("Seerr isn't set up.");
        }

        return await SendAsync(settings, method, pathAndQuery, body, contentType, account, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>Forgets every Seerr account found, as after the settings change.</summary>
    public void ForgetAccounts() => _accounts.Clear();

    /// <summary>Jellyfin's identifier as Seerr keeps it: 32 hexadecimal digits in lowercase.</summary>
    /// <param name="id">The identifier.</param>
    /// <returns>It, as Seerr keeps it.</returns>
    internal static string JellyfinId(Guid id) => id.ToString("N");

    /// <summary>The cookies an answer sets, by name, as they came.</summary>
    /// <param name="response">The answer.</param>
    /// <returns>Its cookies.</returns>
    internal static Dictionary<string, string> Cookies(HttpResponseMessage response)
    {
        var cookies = new Dictionary<string, string>(StringComparer.Ordinal);
        if (!response.Headers.TryGetValues("Set-Cookie", out var headers))
        {
            return cookies;
        }

        foreach (var header in headers)
        {
            var pair = header.Split(';', 2)[0];
            var equals = pair.IndexOf('=', StringComparison.Ordinal);
            if (equals > 0)
            {
                cookies[pair[..equals].Trim()] = pair[(equals + 1)..].Trim();
            }
        }

        return cookies;
    }

    private async Task<int?> LookUpAsync(SeerrSettings settings, string jellyfinId, CancellationToken cancellationToken)
    {
        using var response = await SendAsync(settings, HttpMethod.Get, $"user/jellyfin/{jellyfinId}", null, null, null, cancellationToken).ConfigureAwait(false);
        if (response.StatusCode == HttpStatusCode.NotFound)
        {
            return null;
        }

        var user = await Read<SeerrUser>(response, cancellationToken).ConfigureAwait(false);
        return user.Id > 0 ? user.Id : null;
    }

    private async Task<int?> ImportAsync(SeerrSettings settings, string jellyfinId, CancellationToken cancellationToken)
    {
        // One at a time, so two asks at once don't both make them an account.
        await _importing.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            if (await LookUpAsync(settings, jellyfinId, cancellationToken).ConfigureAwait(false) is { } account)
            {
                return account;
            }

            using (var listed = await SendAsync(settings, HttpMethod.Get, "settings/jellyfin/users", null, null, null, cancellationToken).ConfigureAwait(false))
            {
                // A Seerr set up with Plex has no Jellyfin to list, and gains nobody either.
                if (!listed.IsSuccessStatusCode)
                {
                    _logger.LogWarning("Seerr didn't list its Jellyfin's users: HTTP {Status}", (int)listed.StatusCode);
                    return null;
                }

                var users = await Read<List<SeerrJellyfinUser>>(listed, cancellationToken).ConfigureAwait(false);
                if (!users.Any(user => Normalized(user.Id) == jellyfinId))
                {
                    _logger.LogInformation("Seerr's Jellyfin doesn't list the user {JellyfinUserId}, so they aren't given a Seerr account", jellyfinId);
                    return null;
                }
            }

            var body = JsonSerializer.SerializeToUtf8Bytes(new { jellyfinUserIds = new[] { jellyfinId } }, JsonOptions);
            using (var imported = await SendAsync(settings, HttpMethod.Post, "user/import-from-jellyfin", body, "application/json", null, cancellationToken).ConfigureAwait(false))
            {
                if (!imported.IsSuccessStatusCode)
                {
                    _logger.LogWarning("Seerr didn't give the user {JellyfinUserId} an account: HTTP {Status}", jellyfinId, (int)imported.StatusCode);
                    return null;
                }
            }

            _logger.LogInformation("Gave the user {JellyfinUserId} a Seerr account", jellyfinId);
            return await LookUpAsync(settings, jellyfinId, cancellationToken).ConfigureAwait(false);
        }
        finally
        {
            _importing.Release();
        }
    }

    private async Task<HttpResponseMessage> SendAsync(SeerrSettings settings, HttpMethod method, string pathAndQuery, byte[]? body, string? contentType, int? account, CancellationToken cancellationToken)
    {
        var client = _httpClientFactory.CreateClient(HttpClientName);
        client.Timeout = Timeout;
        using var request = Request(settings, method, pathAndQuery, account);
        if (body is not null)
        {
            request.Content = new ByteArrayContent(body);
            request.Content.Headers.ContentType = MediaTypeHeaderValue.Parse(contentType ?? "application/json");
        }

        try
        {
            if (method != HttpMethod.Get && method != HttpMethod.Head)
            {
                // Seerr's CSRF protection takes a change only with the secret it set in one cookie and the
                // token it set in another, sent back in a header. Off, as it is unless turned on, it sets none.
                using var status = Request(settings, HttpMethod.Get, "status", null);
                using var answer = await client.SendAsync(status, cancellationToken).ConfigureAwait(false);
                var cookies = Cookies(answer);
                if (cookies.TryGetValue("_csrf", out var secret) && cookies.TryGetValue("XSRF-TOKEN", out var token))
                {
                    request.Headers.Add("Cookie", $"_csrf={secret}");
                    request.Headers.Add("X-XSRF-TOKEN", Uri.UnescapeDataString(token));
                }
            }

            return await client.SendAsync(request, cancellationToken).ConfigureAwait(false);
        }
        catch (HttpRequestException exception)
        {
            throw new SeerrUnavailableException("Seerr couldn't be reached.", exception);
        }
        catch (TaskCanceledException exception) when (!cancellationToken.IsCancellationRequested)
        {
            throw new SeerrUnavailableException("Seerr didn't answer in time.", exception);
        }
    }

    private static HttpRequestMessage Request(SeerrSettings settings, HttpMethod method, string pathAndQuery, int? account)
    {
        var request = new HttpRequestMessage(method, new Uri($"{settings.Url.AbsoluteUri.TrimEnd('/')}/api/v1/{pathAndQuery}"));
        request.Headers.Add("X-Api-Key", settings.ApiKey);
        if (account is { } id)
        {
            request.Headers.Add("X-API-User", id.ToString(System.Globalization.CultureInfo.InvariantCulture));
        }

        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        return request;
    }

    private static async Task<T> Read<T>(HttpResponseMessage response, CancellationToken cancellationToken)
    {
        if (!response.IsSuccessStatusCode)
        {
            throw new SeerrUnavailableException($"Seerr answered HTTP {(int)response.StatusCode}.");
        }

        try
        {
            return await response.Content.ReadFromJsonAsync<T>(JsonOptions, cancellationToken).ConfigureAwait(false)
                ?? throw new SeerrUnavailableException("Seerr answered with nothing.");
        }
        catch (JsonException exception)
        {
            throw new SeerrUnavailableException("Seerr didn't answer as Seerr does.", exception);
        }
    }

    /// <summary>A Jellyfin identifier as Seerr keeps it, however it's written.</summary>
    private static string Normalized(string? id) => (id ?? string.Empty).Replace("-", string.Empty, StringComparison.Ordinal).ToLowerInvariant();

    /// <summary>One of Seerr's users, as far as the plugin reads it.</summary>
    private sealed record SeerrUser([property: JsonPropertyName("id")] int Id);

    /// <summary>Someone on Seerr's Jellyfin, as Seerr lists them.</summary>
    private sealed record SeerrJellyfinUser([property: JsonPropertyName("id")] string? Id);
}
