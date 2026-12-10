namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Configurable post-login welcome / celebration popup. All content and rules
/// live in the AppConfig table (admin-editable, no redeploy). The server decides
/// whether THIS user should see it now (audience + frequency), fills the
/// placeholders, and builds the reward line from real data (Coupons table or
/// welcome wallet — see WelcomePopupContent), never from admin free text.
/// The app calls /ack when it's shown so the once-ever / once-a-day
/// frequency is respected.
/// </summary>
public static class WelcomePopupEndpoints
{
    public static RouteGroupBuilder MapWelcomePopupEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/welcome-popup")
            .WithTags("Welcome Popup")
            .RequireAuthorization();

        // Should this user see the popup now? Returns { show, ...content }.
        group.MapGet("", async (System.Security.Claims.ClaimsPrincipal principal, AppDbContext db, IWalletService wallet, IAzureBlobService blob) =>
        {
            var userId = principal.GetUserId();
            var cfg = await LoadConfigAsync(db);

            bool enabled = Bool(cfg, "welcome_popup_enabled", true);
            if (!enabled)
                return Results.Ok(ApiResponse<object>.Ok(new { show = false }));

            // Optional date window.
            var now = DateTime.UtcNow;
            if (DateTime.TryParse(Str(cfg, "welcome_popup_start_date", ""), out var start) && now < start)
                return Results.Ok(ApiResponse<object>.Ok(new { show = false }));
            if (DateTime.TryParse(Str(cfg, "welcome_popup_end_date", ""), out var end) && now > end)
                return Results.Ok(ApiResponse<object>.Ok(new { show = false }));

            var user = await db.Users
                .Where(u => u.Id == userId)
                .Select(u => new { u.Name, u.WelcomePopupSeenAt, u.CreatedAt })
                .FirstOrDefaultAsync();
            if (user == null)
                return Results.Ok(ApiResponse<object>.Ok(new { show = false }));

            // Audience: "new" = user hasn't placed any (non-cancelled) order yet.
            // Default is "all" for easy demo; switch to "new" in admin for launch.
            var audience = Str(cfg, "welcome_popup_audience", "all").ToLowerInvariant();
            if (audience == "new")
            {
                var hasOrder = await db.Orders.AnyAsync(o =>
                    o.UserId == userId && o.Status != Domain.Enums.OrderStatus.Cancelled);
                if (hasOrder)
                    return Results.Ok(ApiResponse<object>.Ok(new { show = false }));
            }

            // Frequency vs last-seen. Default "every" for easy demo; set to
            // "once"/"daily" in admin for launch.
            var frequency = Str(cfg, "welcome_popup_frequency", "every").ToLowerInvariant();
            var seen = user.WelcomePopupSeenAt;
            var eligible = frequency switch
            {
                "every" => true,
                "daily" => seen == null || seen.Value.Date < now.Date,
                _ => seen == null, // "once"
            };
            if (!eligible)
                return Results.Ok(ApiResponse<object>.Ok(new { show = false }));

            var name = string.IsNullOrWhiteSpace(user.Name) ? "there" : user.Name!.Split(' ')[0];

            // Reward line is built from real data (coupon / welcome money this
            // user actually received) — never from admin free text.
            var rules = await wallet.GetRulesAsync();
            var credited = await db.WalletTransactions
                .Where(w => w.UserId == userId && w.Type == Domain.Enums.WalletTxnType.WelcomeBonus)
                .SumAsync(w => (decimal?)w.Amount) ?? 0m;
            var content = await WelcomePopupContent.BuildAsync(db, rules, name,
                Str(cfg, "welcome_popup_title", ""), Str(cfg, "welcome_popup_message", ""),
                Str(cfg, "welcome_popup_coupon_code", ""), credited);

            var media = ResolveMedia(cfg);
            var link = WelcomePopupMedia.CleanLink(Str(cfg, "welcome_popup_media_link", ""));

            return Results.Ok(ApiResponse<object>.Ok(new
            {
                show = true,
                title = content.Title,
                message = content.Message,
                emoji = Str(cfg, "welcome_popup_emoji", "🎉"),
                // Older apps only read imageUrl: picture / YouTube thumbnail / "" (emoji).
                imageUrl = AdminBannerEndpoints.Sign(media.LegacyImageUrl, blob),
                // Newer apps: picture | video | youtube | none (+ media for that type).
                mediaType = media.MediaType,
                coverImageUrl = AdminBannerEndpoints.Sign(media.ImageUrl, blob),
                videoUrl = AdminBannerEndpoints.Sign(media.VideoUrl, blob),
                youtubeUrl = media.YoutubeUrl,
                youtubeId = media.YoutubeId,
                youtubeThumbnailUrl = media.YoutubeThumbnailUrl,
                // Optional separate link under the media (https or in-app path).
                mediaLink = link,
                mediaLinkLabel = WelcomePopupMedia.CleanLinkLabel(Str(cfg, "welcome_popup_media_link_label", ""), link),
                celebration = Str(cfg, "welcome_popup_celebration", "confetti"),
                rewardText = content.RewardText,
                couponCode = content.CouponCode,
                buttonLabel = Str(cfg, "welcome_popup_button_label", "Get started"),
                buttonAction = Str(cfg, "welcome_popup_button_action", "dismiss"),
            }));
        });

        // Mark the popup as shown (records the timestamp for frequency gating).
        group.MapPost("/ack", async (System.Security.Claims.ClaimsPrincipal principal, AppDbContext db) =>
        {
            var userId = principal.GetUserId();
            var user = await db.Users.FindAsync(userId);
            if (user == null) return Results.NotFound(ApiResponse.Fail("User not found"));
            user.WelcomePopupSeenAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
        });

        return group;
    }

    /// <summary>
    /// Admin live preview: runs the exact same builder the app endpoint uses,
    /// on the unsaved form values, so what the admin sees is what customers get
    /// (as a brand-new sign-up named "Riya").
    /// </summary>
    public static RouteGroupBuilder MapAdminWelcomePopupEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/welcome-popup")
            .WithTags("Admin Welcome Popup")
            .RequireAuthorization("AdminOnly");

        group.MapPost("/preview", async (WelcomePopupPreviewRequest req, AppDbContext db, IWalletService wallet, IAzureBlobService blob) =>
        {
            var media = WelcomePopupMedia.Resolve(req.MediaType, req.ImageUrl, req.VideoUrl, req.YoutubeUrl);
            var link = WelcomePopupMedia.CleanLink(req.MediaLink);
            var rules = await wallet.GetRulesAsync();
            var c = await WelcomePopupContent.BuildAsync(db, rules, "Riya",
                req.Title ?? "", req.Message ?? "", req.CouponCode ?? "", null);
            return Results.Ok(ApiResponse<object>.Ok(new
            {
                title = c.Title,
                message = c.Message,
                rewardText = c.RewardText,
                couponCode = c.CouponCode,
                couponProblem = c.CouponProblem,
                welcomeAmount = rules.WelcomeAmount,
                welcomeExpiryDays = rules.WelcomeExpiryDays,
                // Media as the app will get it; URLs signed so the admin browser can load them.
                mediaType = media.MediaType,
                imageUrl = AdminBannerEndpoints.Sign(media.ImageUrl, blob),
                videoUrl = AdminBannerEndpoints.Sign(media.VideoUrl, blob),
                youtubeId = media.YoutubeId,
                youtubeThumbnailUrl = media.YoutubeThumbnailUrl,
                youtubeUrlProblem = !string.IsNullOrWhiteSpace(req.YoutubeUrl)
                    && WelcomePopupMedia.ParseYouTubeId(req.YoutubeUrl) == null
                    ? "This doesn't look like a YouTube video link." : null,
                mediaLink = link,
                mediaLinkLabel = WelcomePopupMedia.CleanLinkLabel(req.MediaLinkLabel, link),
                mediaLinkProblem = WelcomePopupMedia.LinkProblem(req.MediaLink),
            }));
        });

        // Upload a picture (JPG/PNG/WebP) or video (MP4/WebM) for the popup.
        // Same storage and limits as banners. Form fields: file, kind = image | video.
        group.MapPost("/upload", (HttpRequest request, IAzureBlobService blob, ILogger<Program> log) =>
            MediaUpload.HandleAsync(request, blob, log, "welcome-popup/", MediaUpload.PictureOrVideoKinds))
            .DisableAntiforgery();

        return group;
    }

    public record WelcomePopupPreviewRequest(
        string? Title, string? Message, string? CouponCode,
        string? MediaType = null, string? ImageUrl = null, string? VideoUrl = null, string? YoutubeUrl = null,
        string? MediaLink = null, string? MediaLinkLabel = null);

    public static WelcomePopupMedia.Result ResolveMedia(IReadOnlyDictionary<string, string> cfg)
    {
        string Raw(string key) => cfg.TryGetValue(key, out var v) ? v : "";
        return WelcomePopupMedia.Resolve(
            Raw("welcome_popup_media_type"), Raw("welcome_popup_image_url"),
            Raw("welcome_popup_video_url"), Raw("welcome_popup_youtube_url"));
    }

    private static async Task<Dictionary<string, string>> LoadConfigAsync(AppDbContext db)
    {
        var rows = await db.AppConfigs
            .Where(c => c.IsActive && c.Key.StartsWith("welcome_popup_"))
            .Select(c => new { c.Key, c.Value })
            .ToListAsync();
        return rows.ToDictionary(r => r.Key, r => r.Value);
    }

    private static string Str(Dictionary<string, string> c, string key, string fallback)
        => c.TryGetValue(key, out var v) && !string.IsNullOrWhiteSpace(v) ? v : fallback;

    private static bool Bool(Dictionary<string, string> c, string key, bool fallback)
        => c.TryGetValue(key, out var v) ? v.Trim().ToLowerInvariant() is "true" or "1" or "yes" : fallback;
}
