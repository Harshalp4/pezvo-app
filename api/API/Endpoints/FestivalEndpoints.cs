namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Public, cached snapshot the website uses for festive mode: whether a
/// festival is on, its copy, the live website banner, the "book by" instants
/// derived from real turnaround hours, and the first visible promo code.
/// </summary>
public static class FestivalEndpoints
{
    public static RouteGroupBuilder MapFestivalEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/festival").WithTags("Festival");

        group.MapGet("/", async (AppDbContext db, IAzureBlobService blob, IMemoryCache cache) =>
        {
            const string cacheKey = "festival_snapshot";
            if (cache.TryGetValue(cacheKey, out object? cached) && cached != null)
                return Results.Ok(ApiResponse<object>.Ok(cached));

            var now = DateTime.UtcNow;
            var keys = FestivalPolicy.ConfigKeys
                .Concat(new[] { "delivery_hours_standard", "delivery_hours_specialty", "delivery_hours_express" })
                .ToArray();
            var cfg = await db.AppConfigs.AsNoTracking()
                .Where(c => c.IsActive && keys.Contains(c.Key))
                .ToDictionaryAsync(c => c.Key, c => c.Value);

            var f = FestivalPolicy.Build(cfg, now);

            object? banner = null;
            object? promo = null;
            if (f.Active)
            {
                var b = await db.Banners.AsNoTracking()
                    .Where(x => x.IsActive && x.ShowOnWebsite
                        && (x.StartDate == null || x.StartDate <= now)
                        && (x.EndDate == null || x.EndDate >= now))
                    .OrderBy(x => x.DisplayOrder).ThenBy(x => x.CreatedAt)
                    .FirstOrDefaultAsync();
                if (b != null)
                    banner = new
                    {
                        b.Id, b.Title, b.Subtitle,
                        ImageUrl = AdminBannerEndpoints.Sign(b.ImageUrl, blob),
                        WideImageUrl = AdminBannerEndpoints.Sign(b.WideImageUrl, blob),
                        b.MediaType,
                        VideoUrl = AdminBannerEndpoints.Sign(b.VideoUrl, blob),
                        b.Emoji, b.GradientStart, b.GradientEnd, b.ActionType, b.ActionValue,
                        Version = (b.UpdatedAt ?? b.CreatedAt).Ticks,
                    };

                var p = await db.PromoCodes.AsNoTracking()
                    .Where(x => x.IsActive && !x.IsHidden && x.ExpiresAt > now
                        && (x.StartsAt == null || x.StartsAt <= now)
                        && (x.MaxTotalRedemptions == null || x.TimesRedeemed < x.MaxTotalRedemptions))
                    .OrderByDescending(x => x.CreatedAt)
                    .FirstOrDefaultAsync();
                if (p != null)
                    promo = new { p.Code, p.Title, Type = p.Type.ToString(), p.Value, p.MinOrderAmount, p.MaxDiscountAmount, p.ExpiresAt, p.NewCustomersOnly };
            }

            var snapshot = new
            {
                f.Active, f.Skin, f.Name, f.Date, f.StartDate, f.Slug, f.RibbonText, f.Headline, f.Subline, f.Tips,
                Banner = banner,
                HeroImageUrl = AdminBannerEndpoints.Sign(f.HeroImageUrl, blob),
                HeroImageMobileUrl = AdminBannerEndpoints.Sign(f.HeroImageMobileUrl, blob),
                HeroVideoUrl = AdminBannerEndpoints.Sign(f.HeroVideoUrl, blob),
                ReadyBy = f.ReadyBy.Select(r => new { r.Key, r.Label, r.Hours, r.BookByUtc, r.BookByIst, r.Passed }),
                f.LastPickupUtc,
                Promo = promo,
                GeneratedAt = now,
            };
            cache.Set(cacheKey, snapshot, TimeSpan.FromSeconds(60));
            return Results.Ok(ApiResponse<object>.Ok(snapshot));
        });

        return group;
    }
}
