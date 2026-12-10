namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Public list of offer ribbons that are live for the caller right now.
/// Anonymous allowed; when a bearer token is present the audience and the
/// linked promo's per-user limit are evaluated for that customer.
/// </summary>
public static class OfferRibbonEndpoints
{
    public static RouteGroupBuilder MapOfferRibbonEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/offer-ribbons").WithTags("Offer Ribbons");

        group.MapGet("", async (AppDbContext db, ClaimsPrincipal user) =>
        {
            var now = DateTime.UtcNow;
            Guid? userId = Guid.TryParse(user.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var uid) ? uid : null;

            var ribbons = await db.OfferRibbons.AsNoTracking()
                .Where(r => r.IsActive
                    && (r.StartsAt == null || r.StartsAt <= now)
                    && (r.EndsAt == null || r.EndsAt >= now))
                .OrderBy(r => r.DisplayOrder).ThenBy(r => r.CreatedAt)
                .ToListAsync();

            // "new" = no delivered or in-progress orders (anything not cancelled). Anonymous = new.
            var isNewCustomer = userId == null
                || !await db.Orders.AnyAsync(o => o.UserId == userId && o.Status != OrderStatus.Cancelled);
            ribbons = ribbons.Where(r => OfferRibbonPolicy.AudienceMatches(r.Audience, isNewCustomer)).ToList();

            // Linked promos, exposed only while live and (for a logged-in user) not used up,
            // the same rule GET /api/promos applies.
            var promoIds = ribbons.Where(r => r.PromoCodeId != null).Select(r => r.PromoCodeId!.Value).Distinct().ToList();
            var livePromos = promoIds.Count == 0
                ? new Dictionary<Guid, PromoCode>()
                : await db.PromoCodes.AsNoTracking()
                    .Where(p => promoIds.Contains(p.Id)
                        && p.IsActive
                        && p.ExpiresAt > now
                        && (p.StartsAt == null || p.StartsAt <= now)
                        && (p.MaxTotalRedemptions == null || p.TimesRedeemed < p.MaxTotalRedemptions)
                        && (!p.NewCustomersOnly || isNewCustomer)
                        && (userId == null
                            || db.PromoRedemptions.Count(x => x.PromoCodeId == p.Id && x.UserId == userId) < p.MaxPerUser))
                    .ToDictionaryAsync(p => p.Id);

            var items = new List<object>();
            foreach (var r in ribbons)
            {
                PromoCode? promo = r.PromoCodeId != null && livePromos.TryGetValue(r.PromoCodeId.Value, out var p) ? p : null;
                if (r.ActionType == OfferRibbonPolicy.ActionApplyCode && promo == null) continue;
                // Wording with coupon placeholders needs the live coupon to fill them.
                var usesPromo = OfferRibbonPolicy.HasPromoPlaceholders(r.Text)
                    || OfferRibbonPolicy.HasPromoPlaceholders(r.TicketTitle)
                    || OfferRibbonPolicy.HasPromoPlaceholders(r.TicketSubtitle)
                    || OfferRibbonPolicy.HasPromoPlaceholders(r.CornerLabel);
                if (usesPromo && promo == null) continue;
                string? Fill(string? t) => promo == null ? t : OfferRibbonPolicy.FillFromPromo(t, promo);

                var endsAt = r.EndsAt;
                if (promo != null && (endsAt == null || promo.ExpiresAt < endsAt)) endsAt = promo.ExpiresAt;

                items.Add(new
                {
                    r.Id,
                    Version = (r.UpdatedAt ?? r.CreatedAt).Ticks,
                    Text = Fill(r.Text),
                    Code = promo?.Code,
                    MinOrderAmount = promo?.MinOrderAmount,
                    MaxDiscountAmount = promo?.MaxDiscountAmount,
                    DiscountType = promo == null ? null : DiscountType(promo.Type),
                    DiscountValue = promo?.Value,
                    r.ActionType,
                    r.ActionValue,
                    r.Style,
                    r.HomeStyle,
                    TicketTitle = Fill(r.TicketTitle),
                    TicketSubtitle = Fill(r.TicketSubtitle),
                    Screens = OfferRibbonPolicy.SplitCsv(r.Screens),
                    r.ShowSideTab,
                    CornerLabel = Fill(r.CornerLabel),
                    CornerServiceIds = OfferRibbonPolicy.SplitCsv(r.CornerServiceIds),
                    r.CornerOnBookCard,
                    r.CornerOnRewardsCard,
                    EndsAt = endsAt,
                    r.ShowCountdown,
                    r.Dismissible,
                });
            }

            return Results.Ok(ApiResponse<object>.Ok(new { ServerNow = now, Items = items }));
        });

        return group;
    }

    private static string DiscountType(RewardType type) => type switch
    {
        RewardType.PercentDiscount => "percent",
        RewardType.FlatDiscount => "flat",
        _ => "other",
    };
}
