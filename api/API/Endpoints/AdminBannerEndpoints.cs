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
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.Processing;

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
        group.MapPost("/upload", async (HttpRequest request, IAzureBlobService blob, ILogger<Program> log) =>
        {
            if (!request.HasFormContentType)
                return Results.BadRequest(ApiResponse.Fail("Expected multipart form data"));
            var form = await request.ReadFormAsync();
            var file = form.Files.GetFile("file");
            var kind = (form["kind"].FirstOrDefault() ?? "image").Trim().ToLowerInvariant();
            if (file == null || file.Length == 0)
                return Results.BadRequest(ApiResponse.Fail("Choose a file to upload"));
            if (kind is not ("image" or "wide" or "video"))
                return Results.BadRequest(ApiResponse.Fail("kind must be image, wide or video"));

            var contentType = (file.ContentType ?? string.Empty).ToLowerInvariant();

            if (kind == "video")
            {
                if (!BannerPolicy.VideoContentTypes.Contains(contentType))
                    return Results.BadRequest(ApiResponse.Fail("Video must be MP4 or WebM"));
                if (file.Length > BannerPolicy.MaxVideoBytes)
                    return Results.BadRequest(ApiResponse.Fail($"Video must be under {BannerPolicy.MaxVideoBytes / 1024 / 1024} MB. Keep clips to about 6 seconds, silent."));
                using var stream = file.OpenReadStream();
                var url = await blob.UploadMediaAsync(stream, file.FileName, contentType, Folder, BannerPolicy.MaxVideoBytes, BannerPolicy.VideoContentTypes);
                return Results.Ok(ApiResponse<BannerUploadResponse>.Ok(new BannerUploadResponse(url, kind, contentType, file.Length, null, null)));
            }

            if (!BannerPolicy.ImageContentTypes.Contains(contentType))
                return Results.BadRequest(ApiResponse.Fail("Image must be JPG, PNG or WebP"));
            if (file.Length > BannerPolicy.MaxImageBytes)
                return Results.BadRequest(ApiResponse.Fail($"Image must be under {BannerPolicy.MaxImageBytes / 1024 / 1024} MB. Aim for 300 KB."));

            using var input = file.OpenReadStream();
            using var image = await Image.LoadAsync(input);
            if (image.Width > BannerPolicy.MaxImageWidth)
            {
                var ratio = (double)BannerPolicy.MaxImageWidth / image.Width;
                image.Mutate(x => x.Resize(BannerPolicy.MaxImageWidth, (int)Math.Round(image.Height * ratio)));
            }
            using var output = new MemoryStream();
            var format = image.Metadata.DecodedImageFormat ?? SixLabors.ImageSharp.Formats.Jpeg.JpegFormat.Instance;
            await image.SaveAsync(output, format);
            output.Position = 0;
            var outType = format.DefaultMimeType;
            var name = Path.ChangeExtension(file.FileName, format.FileExtensions.First());
            var imageUrl = await blob.UploadMediaAsync(output, name, outType, Folder, BannerPolicy.MaxImageBytes * 2, BannerPolicy.ImageContentTypes);
            log.LogInformation("Banner media uploaded ({Kind}, {Bytes} bytes)", kind, output.Length);
            return Results.Ok(ApiResponse<BannerUploadResponse>.Ok(new BannerUploadResponse(imageUrl, kind, outType, output.Length, image.Width, image.Height)));
        }).DisableAntiforgery();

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
