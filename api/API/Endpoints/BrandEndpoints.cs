namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// The brand logo every Pezvo surface shows (customer app, ops app, website,
/// admin). It is changed only from the admin portal:
///   1. POST /api/admin/brand/logo/upload stores the picture (PNG or WebP with
///      a transparent background) and returns its stored URL.
///   2. The admin saves that URL as config `brand_logo_blob`, plus
///      `brand_logo_version` (any new value) so devices fetch the new file.
/// Public `/api/config` then carries `brand_logo_url`, a stable path on this
/// API (`/api/brand/logo?v=…`). Clearing `brand_logo_blob` brings back the
/// logo built into each app.
/// </summary>
public static class BrandEndpoints
{
    public const string BlobKey = "brand_logo_blob";
    public const string VersionKey = "brand_logo_version";

    /// <summary>Path clients add to their API address, or null when no logo is uploaded.</summary>
    public static string? PublicLogoPath(IReadOnlyDictionary<string, string> all)
    {
        if (!all.TryGetValue(BlobKey, out var blob) || string.IsNullOrWhiteSpace(blob)) return null;
        all.TryGetValue(VersionKey, out var version);
        var v = string.IsNullOrWhiteSpace(version)
            ? Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
                System.Text.Encoding.UTF8.GetBytes(blob.Trim())))[..12].ToLowerInvariant()
            : version.Trim();
        return $"/api/brand/logo?v={Uri.EscapeDataString(v)}";
    }

    public static IEndpointRouteBuilder MapBrandEndpoints(this IEndpointRouteBuilder routes)
    {
        // Public: sends the browser/app to a short-lived signed link for the
        // uploaded logo (storage is private). 404 when none is set, so clients
        // fall back to their built-in logo.
        routes.MapGet("/api/brand/logo", async (HttpContext http, AppDbContext db, IAzureBlobService blob) =>
        {
            var url = await db.AppConfigs.AsNoTracking()
                .Where(c => c.Key == BlobKey && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync();
            if (string.IsNullOrWhiteSpace(url)) return Results.NotFound();
            var target = AdminBannerEndpoints.Sign(url, blob) ?? url;
            // The ?v= in the request changes whenever the logo does, so clients
            // may keep the result for an hour.
            http.Response.Headers.CacheControl = "public, max-age=3600";
            return Results.Redirect(target);
        }).WithTags("Brand").AllowAnonymous();

        routes.MapPost("/api/admin/brand/logo/upload",
                (HttpRequest request, IAzureBlobService blob, ILogger<Program> log) =>
                    MediaUpload.HandleAsync(request, blob, log, "brand/", MediaUpload.LogoKinds))
            .WithTags("Admin Brand")
            .RequireAuthorization("AdminOnly")
            .DisableAntiforgery();

        return routes;
    }
}
