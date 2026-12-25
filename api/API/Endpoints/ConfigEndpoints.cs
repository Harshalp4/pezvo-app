namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;

public static class ConfigEndpoints
{
    public static RouteGroupBuilder MapConfigEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/config").WithTags("Config");

        group.MapGet("/", async (AppDbContext db) =>
        {
            var configs = await db.AppConfigs.AsNoTracking()
                .Where(c => c.IsActive && PublicConfigPolicy.Keys.Contains(c.Key))
                .ToDictionaryAsync(c => c.Key, c => c.Value);

            // The DB AppConfig (editable in the admin portal) is the single source
            // of truth — OrderService reads the same rows. We only derive
            // coin_value_rupees from coins_per_rupee here so the two can never
            // drift apart, whatever is stored.
            var coinsPerRupee =
                configs.TryGetValue("coins_per_rupee", out var cpr)
                && int.TryParse(cpr, out var n) && n > 0 ? n : 10;
            configs["coins_per_rupee"] = coinsPerRupee.ToString();
            configs["coin_value_rupees"] = (1.0 / coinsPerRupee)
                .ToString(System.Globalization.CultureInfo.InvariantCulture);

            // Every reward is Pezvo Cash now: coins are neither earned nor
            // spent, so older app versions see 0 here and hide coin offers.
            configs["coin_earn_percent"] = "0";
            configs["coins_earned_percent"] = "0";
            configs["max_coin_redemption_percent"] = "0";
            foreach (var (key, value) in PublicConfigPolicy.RewardDefaults)
                if (!configs.TryGetValue(key, out var v) || string.IsNullOrWhiteSpace(v)) configs[key] = value;

            // Admin-uploaded brand logo: a stable path on this API, never the
            // private storage link. Absent = use the logo built into the app.
            var brandRows = await db.AppConfigs.AsNoTracking()
                .Where(c => c.IsActive && (c.Key == BrandEndpoints.BlobKey || c.Key == BrandEndpoints.VersionKey))
                .ToDictionaryAsync(c => c.Key, c => c.Value);
            var logoPath = BrandEndpoints.PublicLogoPath(brandRows);
            if (logoPath != null) configs["brand_logo_url"] = logoPath;

            return Results.Ok(ApiResponse<Dictionary<string, string>>.Ok(configs));
        });

        return group;
    }

    public static RouteGroupBuilder MapBannerEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/banners").WithTags("Banners");

        // Public list of banners that are live right now.
        //   ?surface=app (default, keeps older app builds working) | web
        //   ?slot=top|mid|strip (optional, app only)
        // Older apps ignore the extra fields; they read title/subtitle/imageUrl/action as before.
        group.MapGet("/", async (string? surface, string? slot, AppDbContext db, IAzureBlobService blob) =>
        {
            var now = DateTime.UtcNow;
            var web = string.Equals(surface, "web", StringComparison.OrdinalIgnoreCase);
            var query = db.Banners
                .Where(b => b.IsActive
                    && (b.StartDate == null || b.StartDate <= now)
                    && (b.EndDate == null || b.EndDate >= now))
                .Where(b => web ? b.ShowOnWebsite : b.ShowOnApp);
            if (!web && !string.IsNullOrWhiteSpace(slot))
                query = query.Where(b => b.AppSlot == slot.ToLower());

            var banners = await query
                .OrderBy(b => b.DisplayOrder).ThenBy(b => b.CreatedAt)
                .ToListAsync();

            // Enforce per-slot caps so a stray schedule never floods the home screen.
            if (!web)
                banners = banners
                    .GroupBy(b => b.AppSlot)
                    .SelectMany(g => g.Take(BannerPolicy.MaxLivePerSlot(g.Key)))
                    .OrderBy(b => b.DisplayOrder)
                    .ToList();

            // Linked promo code, exposed only while it is live (active, started, not expired).
            var promoIds = banners.Where(b => b.PromoCodeId != null).Select(b => b.PromoCodeId!.Value).Distinct().ToList();
            var liveCodes = promoIds.Count == 0
                ? new Dictionary<Guid, string>()
                : await db.PromoCodes
                    .Where(p => promoIds.Contains(p.Id) && p.IsActive && p.ExpiresAt > now
                        && (p.StartsAt == null || p.StartsAt <= now))
                    .ToDictionaryAsync(p => p.Id, p => p.Code);

            var dtos = banners.Select(b => new
            {
                b.Id,
                b.Title,
                b.Subtitle,
                ImageUrl = AdminBannerEndpoints.Sign(b.ImageUrl, blob),
                b.Emoji,
                b.GradientStart,
                b.GradientEnd,
                b.ActionType,
                b.ActionValue,
                // New fields (ignored by older clients)
                WideImageUrl = AdminBannerEndpoints.Sign(b.WideImageUrl, blob),
                b.MediaType,
                VideoUrl = AdminBannerEndpoints.Sign(b.VideoUrl, blob),
                Slot = b.AppSlot,
                b.StartDate,
                b.EndDate,
                Version = (b.UpdatedAt ?? b.CreatedAt).Ticks,
                PromoCode = b.PromoCodeId != null && liveCodes.TryGetValue(b.PromoCodeId.Value, out var code) ? code : null,
            }).ToList();

            return Results.Ok(ApiResponse<object>.Ok(dtos));
        });

        // Clients batch impressions/taps here. Anonymous on purpose: guests see
        // banners too. Counts are capped and aggregated per IST day, so this
        // endpoint can only ever nudge a daily counter, never write content.
        group.MapPost("/events", async (BannerEventBatch batch, AppDbContext db) =>
        {
            if (batch?.Events == null || batch.Events.Count == 0)
                return Results.Ok(ApiResponse.Ok());

            var day = BannerPolicy.IstDay(DateTime.UtcNow);
            var grouped = batch.Events
                .Take(50)
                .Where(e => e.Type is "view" or "click" && e.Count > 0)
                .GroupBy(e => (e.BannerId, Surface: e.Surface == "web" ? "web" : "app"))
                .Select(g => new
                {
                    g.Key.BannerId,
                    g.Key.Surface,
                    Views = Math.Min(g.Where(e => e.Type == "view").Sum(e => e.Count), 50),
                    Clicks = Math.Min(g.Where(e => e.Type == "click").Sum(e => e.Count), 20),
                })
                .ToList();
            if (grouped.Count == 0) return Results.Ok(ApiResponse.Ok());

            var ids = grouped.Select(g => g.BannerId).Distinct().ToList();
            var known = await db.Banners.Where(b => ids.Contains(b.Id)).Select(b => b.Id).ToListAsync();

            foreach (var g in grouped.Where(g => known.Contains(g.BannerId)))
            {
                var updated = await db.BannerDailyStats
                    .Where(s => s.BannerId == g.BannerId && s.Date == day && s.Surface == g.Surface)
                    .ExecuteUpdateAsync(u => u
                        .SetProperty(s => s.Views, s => s.Views + g.Views)
                        .SetProperty(s => s.Clicks, s => s.Clicks + g.Clicks));
                if (updated == 0)
                {
                    try
                    {
                        db.BannerDailyStats.Add(new BannerDailyStat
                        {
                            Id = Guid.NewGuid(), BannerId = g.BannerId, Date = day, Surface = g.Surface,
                            Views = g.Views, Clicks = g.Clicks,
                        });
                        await db.SaveChangesAsync();
                    }
                    catch (DbUpdateException)
                    {
                        // Lost a race with another client creating the same day row; add to it instead.
                        db.ChangeTracker.Clear();
                        await db.BannerDailyStats
                            .Where(s => s.BannerId == g.BannerId && s.Date == day && s.Surface == g.Surface)
                            .ExecuteUpdateAsync(u => u
                                .SetProperty(s => s.Views, s => s.Views + g.Views)
                                .SetProperty(s => s.Clicks, s => s.Clicks + g.Clicks));
                    }
                }
            }
            return Results.Ok(ApiResponse.Ok());
        });

        return group;
    }
}
