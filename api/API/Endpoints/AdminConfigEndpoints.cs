namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin-only read/write of AppConfig key-values. This is the source of truth
/// for pricing/rewards rates (student %, coin earn %, redemption cap, coins per
/// rupee, express %, referral bonus). OrderService and the customer app both
/// read these, so editing here changes the live numbers without a redeploy.
/// </summary>
public static class AdminConfigEndpoints
{
    public static RouteGroupBuilder MapAdminConfigEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/config")
            .WithTags("Admin Config")
            .RequireAuthorization("AdminOnly");

        // All config key/values (so the Settings page can show current values).
        // `secret_*` values are masked (never sent to the browser in full) so an
        // admin can see whether a key is set without the raw secret leaving the DB.
        group.MapGet("", async (AppDbContext db) =>
        {
            var rows = await db.AppConfigs.OrderBy(c => c.Key).ToListAsync();
            var configs = rows.ToDictionary(c => c.Key, c => MaskSecret(c.Key, c.Value));
            return Results.Ok(ApiResponse<Dictionary<string, string>>.Ok(configs));
        });

        // Upsert one or more config values.
        group.MapPatch("", async (
            Dictionary<string, string> updates,
            AppDbContext db,
            ClaimsPrincipal user,
            IPermissionResolver permissions,
            ILogger<Program> logger) =>
        {
            if (updates == null || updates.Count == 0)
                return Results.BadRequest(ApiResponse.Fail("No values provided"));

            // Shop alarm settings (quiet hours, test orders) need alarms.settings
            // or settings.manage; every other key needs settings.manage.
            var perms = await permissions.ForAsync(user);
            bool Has(string k) => perms.Contains(Permissions.Wildcard) || perms.Contains(k);
            var keys = updates.Keys.Select(k => k.Trim()).Where(k => k.Length > 0).ToList();
            var onlyAlarmKeys = keys.Count > 0 && keys.All(k => OrderAlarmPolicy.AlarmSettingKeys.Contains(k));
            var allowed = Has("settings.manage") || (onlyAlarmKeys && Has(Permissions.AlarmsSettings));
            if (!allowed)
            {
                logger.LogWarning("Config change refused for {User}: missing permission ({Keys})",
                    user.FindFirstValue(ClaimTypes.NameIdentifier), string.Join(",", keys));
                return Results.Json(
                    new { success = false, message = "You don't have permission to change these settings.", data = (object?)null },
                    statusCode: StatusCodes.Status403Forbidden);
            }

            foreach (var kv in updates)
            {
                var key = kv.Key.Trim();
                if (string.IsNullOrEmpty(key)) continue;

                var incoming = kv.Value ?? string.Empty;
                if (string.Equals(key, OrderAlarmPolicy.TestPhonesKey, StringComparison.OrdinalIgnoreCase))
                    incoming = OrderAlarmPolicy.NormalizePhonesSetting(incoming);
                else if (string.Equals(key, OrderAlarmPolicy.TestModeKey, StringComparison.OrdinalIgnoreCase))
                    incoming = OrderAlarmPolicy.NormalizeTestMode(incoming);

                // Never overwrite a stored secret with an empty box or the masked
                // placeholder the GET returned — the admin only sends a `secret_*`
                // value when they've deliberately typed a new key.
                if (key.StartsWith("secret_")
                    && (string.IsNullOrWhiteSpace(incoming) || incoming.StartsWith("••••")))
                {
                    continue;
                }

                var existing = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == key);
                if (existing == null)
                {
                    db.AppConfigs.Add(new AppConfig
                    {
                        Id = Guid.NewGuid(),
                        Key = key,
                        Value = incoming,
                        IsActive = true,
                        UpdatedAt = DateTime.UtcNow,
                    });
                }
                else
                {
                    existing.Value = incoming;
                    existing.IsActive = true;
                    existing.UpdatedAt = DateTime.UtcNow;
                }
            }

            await db.SaveChangesAsync();
            logger.LogInformation("Admin {User} updated {Count} config key(s): {Keys}",
                user.FindFirstValue(ClaimTypes.NameIdentifier), updates.Count, string.Join(",", keys));

            var rows = await db.AppConfigs.OrderBy(c => c.Key).ToListAsync();
            var configs = rows.ToDictionary(c => c.Key, c => MaskSecret(c.Key, c.Value));
            return Results.Ok(ApiResponse<Dictionary<string, string>>.Ok(configs));
        });

        return group;
    }

    /// <summary>
    /// Masks `secret_*` values so the raw key never reaches the browser: an
    /// admin sees "••••" + the last 4 chars (or empty when unset) — enough to
    /// confirm a key is set, not enough to recover it. Non-secret keys pass
    /// through unchanged.
    /// </summary>
    private static string MaskSecret(string key, string value)
    {
        if (!key.StartsWith("secret_")) return value;
        if (string.IsNullOrEmpty(value)) return string.Empty;
        return "••••" + (value.Length <= 4 ? value : value[^4..]);
    }
}
