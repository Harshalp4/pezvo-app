namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Configurable post-login welcome / celebration popup. All content and rules
/// live in the AppConfig table (admin-editable, no redeploy). The server decides
/// whether THIS user should see it now (audience + frequency), substitutes the
/// name, and returns the content. The app calls /ack when it's shown so the
/// once-ever / once-a-day frequency is respected.
/// </summary>
public static class WelcomePopupEndpoints
{
    public static RouteGroupBuilder MapWelcomePopupEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/welcome-popup")
            .WithTags("Welcome Popup")
            .RequireAuthorization();

        // Should this user see the popup now? Returns { show, ...content }.
        group.MapGet("", async (System.Security.Claims.ClaimsPrincipal principal, AppDbContext db) =>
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
            var title = Str(cfg, "welcome_popup_title", "Welcome to Pezvo, {name}!")
                .Replace("{name}", name);
            var message = Str(cfg, "welcome_popup_message",
                "Your laundry, handled. Here's a little something to get you started.")
                .Replace("{name}", name);

            return Results.Ok(ApiResponse<object>.Ok(new
            {
                show = true,
                title,
                message,
                emoji = Str(cfg, "welcome_popup_emoji", "🎉"),
                imageUrl = Str(cfg, "welcome_popup_image_url", ""),
                celebration = Str(cfg, "welcome_popup_celebration", "confetti"),
                rewardText = Str(cfg, "welcome_popup_reward_text", ""),
                couponCode = Str(cfg, "welcome_popup_coupon_code", ""),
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
