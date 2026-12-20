using MediaBrowser.Controller.Net;
using Microsoft.AspNetCore.Http;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

/// <summary>Says who is signed in, as a test has it.</summary>
public sealed class SignedIn : IAuthorizationContext
{
    public AuthorizationInfo Info { get; } = new() { IsAuthenticated = true };

    public Task<AuthorizationInfo> GetAuthorizationInfo(HttpContext requestContext) => Task.FromResult(Info);

    public Task<AuthorizationInfo> GetAuthorizationInfo(HttpRequest requestContext) => Task.FromResult(Info);
}
