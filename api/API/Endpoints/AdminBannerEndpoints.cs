namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin management of app/website banners: create, schedule, pause, upload
/// media, and read per-day view/click stats. Customers only ever see banners
/// through the public GET /api/banners, which applies the same date rules.
/// </summary>
public static class AdminBannerEndpoints
{
    private const string Folder = "banners/";

    public static RouteGroupBuilder MapAdminBannerEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/banners")
            .WithTags("Admin Banners")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce);

        // Static options the admin form needs (approved routes, slots, limits).
        group.MapGet("/options", () => Results.Ok(ApiResponse<BannerOptionsDto>.Ok(new BannerOptionsDto(
            BannerPolicy.AppRoutes.Select(kv => new BannerRouteOption(kv.Key, kv.Value)).ToList(),
            BannerPolicy.Slots,
            BannerPolicy.MaxImageBytes,
            BannerPolicy.MaxVideoBytes))));

        group.MapGet("", async (AppDbContext db, IAzureBlobService blob) =>
        {
            var banners = await db.Banners
                .OrderBy(b => b.DisplayOrder).ThenByDescending(b => b.CreatedAt)
                .ToListAsync();
            var totals = await db.BannerDailyStats
                .GroupBy(s => s.BannerId)
                .Select(g => new { BannerId = g.Key, Views = g.Sum(x => x.Views), Clicks = g.Sum(x => x.Clicks) })
                .ToDictionaryAsync(x => x.BannerId, x => (x.Views, x.Clicks));
            var now = DateTime.UtcNow;
            var dtos = banners.Select(b =>
            {
                totals.TryGetValue(b.Id, out var t);
                return ToDto(b, now, t.Views, t.Clicks, blob);
            }).ToList();
            return Results.Ok(ApiResponse<List<BannerAdminDto>>.Ok(dtos));
        });

        group.MapGet("/{id:guid}", async (Guid id, AppDbContext db, IAzureBlobService blob) =>
        {
            var b = await db.Banners.FindAsync(id);
            if (b == null) return Results.NotFound(ApiResponse.Fail("Banner not found"));
            var views = await db.BannerDailyStats.Where(s => s.BannerId == id).SumAsync(s => s.Views);
            var clicks = await db.BannerDailyStats.Where(s => s.BannerId == id).SumAsync(s => s.Clicks);
            return Results.Ok(ApiResponse<BannerAdminDto>.Ok(ToDto(b, DateTime.UtcNow, views, clicks, blob)));
        });

        group.MapGet("/{id:guid}/stats", async (Guid id, int? days, AppDbContext db) =>
        {
            var from = BannerPolicy.IstDay(DateTime.UtcNow).AddDays(-Math.Clamp(days ?? 30, 1, 180));
            var rows = await db.BannerDailyStats
                .Where(s => s.BannerId == id && s.Date >= from)
                .OrderBy(s => s.Date)
                .Select(s => new BannerDailyStatDto(s.Date, s.Surface, s.Views, s.Clicks))
                .ToListAsync();
            return Results.Ok(ApiResponse<List<BannerDailyStatDto>>.Ok(rows));
        });

        group.MapPost("", async (SaveBannerRequest req, ClaimsPrincipal admin, AppDbContext db, IAzureBlobService blob, ILogger<Program> log) =>
        {
            var error = Validate(req);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));

            var b = new Banner { Id = Guid.NewGuid(), CreatedAt = DateTime.UtcNow, CreatedByAdminId = admin.GetUserId() };
            Apply(b, req);
            Audit(b, admin, "created");
            db.Banners.Add(b);
            await db.SaveChangesAsync();
            log.LogInformation("Banner {BannerId} created by {AdminId}", b.Id, b.CreatedByAdminId);
            return Results.Ok(ApiResponse<BannerAdminDto>.Ok(ToDto(b, DateTime.UtcNow, 0, 0, blob)));
        });

        group.MapPut("/{id:guid}", async (Guid id, SaveBannerRequest req, ClaimsPrincipal admin, AppDbContext db, IAzureBlobService blob) =>
        {
            var b = await db.Banners.FindAsync(id);
            if (b == null) return Results.NotFound(ApiResponse.Fail("Banner not found"));
            var error = Validate(req);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));

            var oldUrls = new[] { b.ImageUrl, b.WideImageUrl, b.VideoUrl };
            Apply(b, req);
            b.UpdatedAt = DateTime.UtcNow;
            b.UpdatedByAdminId = admin.GetUserId();
            Audit(b, admin, "updated");
            await db.SaveChangesAsync();

            // Remove media that is no longer referenced by this banner.
            var newUrls = new[] { b.ImageUrl, b.WideImageUrl, b.VideoUrl };
            foreach (var old in oldUrls.Where(u => u != null && !newUrls.Contains(u) && blob.IsOwnBlobUrl(u)))
                await blob.DeletePhotoAsync(old!);

            return Results.Ok(ApiResponse<BannerAdminDto>.Ok(ToDto(b, DateTime.UtcNow, 0, 0, blob)));
        });

        group.MapPatch("/{id:guid}/pause", async (Guid id, ClaimsPrincipal admin, AppDbContext db) =>
            await SetActive(id, false, admin, db));

        group.MapPatch("/{id:guid}/resume", async (Guid id, ClaimsPrincipal admin, AppDbContext db) =>
            await SetActive(id, true, admin, db));

        group.MapDelete("/{id:guid}", async (Guid id, ClaimsPrincipal admin, AppDbContext db, IAzureBlobService blob, ILogger<Program> log) =>
        {
            var b = await db.Banners.FindAsync(id);
            if (b == null) return Results.NotFound(ApiResponse.Fail("Banner not found"));
            db.Banners.Remove(b);
            await db.SaveChangesAsync();
            foreach (var u in new[] { b.ImageUrl, b.WideImageUrl, b.VideoUrl }.Where(blob.IsOwnBlobUrl))
                await blob.DeletePhotoAsync(u!);
            log.LogInformation("Banner {BannerId} deleted by {AdminId}", id, admin.GetUserId());
            return Results.Ok(ApiResponse.Ok("Banner deleted"));
        });

        // Upload one media file. Form fields: file, kind = image | wide | video.
        group.MapPost("/upload", (HttpRequest request, IAzureBlobService blob, ILogger<Program> log) =>
            MediaUpload.HandleAsync(request, blob, log, Folder, MediaUpload.BannerKinds))
            .DisableAntiforgery();

        return group;
    }

    private static async Task<IResult> SetActive(Guid id, bool active, ClaimsPrincipal admin, AppDbContext db)
    {
        var b = await db.Banners.FindAsync(id);
        if (b == null) return Results.NotFound(ApiResponse.Fail("Banner not found"));
        b.IsActive = active;
        b.UpdatedAt = DateTime.UtcNow;
        b.UpdatedByAdminId = admin.GetUserId();
        Audit(b, admin, active ? "resumed" : "paused");
        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse.Ok(active ? "Banner resumed" : "Banner paused"));
    }

    private static string? Validate(SaveBannerRequest r)
    {
        if (string.IsNullOrWhiteSpace(r.Title) || r.Title.Trim().Length > 200)
            return "Title is required (max 200 characters)";
        var mediaType = (r.MediaType ?? BannerPolicy.MediaImage).Trim().ToLowerInvariant();
        return BannerPolicy.ValidateMedia(mediaType, r.ImageUrl, r.VideoUrl)
            ?? BannerPolicy.ValidateAction(r.ActionType, r.ActionValue)
            ?? BannerPolicy.ValidateSlot(r.AppSlot ?? BannerPolicy.SlotTop)
            ?? BannerPolicy.ValidateDates(r.StartDate, r.EndDate)
            ?? (!r.ShowOnApp && !r.ShowOnWebsite ? "Choose at least one place to show the banner" : null);
    }

    private static void Apply(Banner b, SaveBannerRequest r)
    {
        b.Title = r.Title.Trim();
        b.Subtitle = (r.Subtitle ?? string.Empty).Trim();
        b.ImageUrl = Clean(r.ImageUrl);
        b.WideImageUrl = Clean(r.WideImageUrl);
        b.MediaType = (r.MediaType ?? BannerPolicy.MediaImage).Trim().ToLowerInvariant();
        b.VideoUrl = b.MediaType == BannerPolicy.MediaVideo ? Clean(r.VideoUrl) : null;
        b.Emoji = Clean(r.Emoji);
        b.GradientStart = Clean(r.GradientStart) ?? "#1B4D3E";
        b.GradientEnd = Clean(r.GradientEnd) ?? "#2D7A5F";
        b.ActionType = (r.ActionType ?? "none").Trim().ToLowerInvariant();
        b.ActionValue = b.ActionType == "none" ? null : Clean(r.ActionValue);
        b.DisplayOrder = r.DisplayOrder;
        b.IsActive = r.IsActive;
        b.StartDate = ToUtc(r.StartDate);
        b.EndDate = ToUtc(r.EndDate);
        b.ShowOnApp = r.ShowOnApp;
        b.ShowOnWebsite = r.ShowOnWebsite;
        b.AppSlot = (r.AppSlot ?? BannerPolicy.SlotTop).Trim().ToLowerInvariant();
        b.PromoCodeId = r.PromoCodeId;
    }

    private static string? Clean(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();

    private static DateTime? ToUtc(DateTime? d) => d.HasValue
        ? (d.Value.Kind == DateTimeKind.Utc ? d.Value : d.Value.ToUniversalTime())
        : null;

    private static void Audit(Banner b, ClaimsPrincipal admin, string action)
    {
        var who = admin.FindFirst(ClaimTypes.Email)?.Value ?? admin.GetUserId().ToString();
        var line = $"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ssZ} {who} {action}";
        b.AuditLog = string.IsNullOrEmpty(b.AuditLog) ? line : b.AuditLog + "\n" + line;
        if (b.AuditLog.Length > 8000) b.AuditLog = b.AuditLog[^8000..];
    }

    internal static string? Sign(string? url, IAzureBlobService blob) =>
        url != null && blob.IsOwnBlobUrl(url) ? blob.GenerateSasUrl(url, 24 * 60) : url;

    private static BannerAdminDto ToDto(Banner b, DateTime now, int views, int clicks, IAzureBlobService blob) => new(
        b.Id, b.Title, b.Subtitle, Sign(b.ImageUrl, blob), Sign(b.WideImageUrl, blob), b.MediaType, Sign(b.VideoUrl, blob),
        b.Emoji, b.GradientStart, b.GradientEnd, b.ActionType, b.ActionValue, b.DisplayOrder, b.IsActive,
        b.StartDate, b.EndDate, b.ShowOnApp, b.ShowOnWebsite, b.AppSlot, b.PromoCodeId,
        BannerPolicy.StatusOf(b, now), views, clicks, b.CreatedAt, b.UpdatedAt, b.AuditLog);
}
