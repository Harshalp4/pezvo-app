namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Public list of active campaign promo codes, for the home-screen offers strip.
/// These are meant to be advertised, so no auth. Per-user/total limits are still
/// enforced at checkout in OrderService.
/// </summary>
public static class PromoEndpoints
{
    public static RouteGroupBuilder MapPromoEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/promos").WithTags("Promos");

        group.MapGet("", async (AppDbContext db, ClaimsPrincipal user) =>
        {
            var now = DateTime.UtcNow;
            // Logged-in customer: hide codes they've already used up, so the
            // app never offers a code that checkout will refuse.
            Guid? userId = Guid.TryParse(user.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var uid)
                ? uid : null;
            var promos = await db.PromoCodes
                .Where(p => p.IsActive
                    && !p.IsHidden   // hidden/influencer codes never appear in-app
                    && p.ExpiresAt > now
                    && (p.StartsAt == null || p.StartsAt <= now)
                    && (p.MaxTotalRedemptions == null || p.TimesRedeemed < p.MaxTotalRedemptions)
                    && (userId == null
                        || db.PromoRedemptions.Count(r => r.PromoCodeId == p.Id && r.UserId == userId) < p.MaxPerUser))
                .OrderByDescending(p => p.CreatedAt)
                .Take(5)
                .Select(p => new
                {
                    p.Code,
                    p.Title,
                    Type = p.Type.ToString(),
                    p.Value,
                    p.MinOrderAmount,
                    p.MaxDiscountAmount,
                    p.ExpiresAt,
                })
                .ToListAsync();

            return Results.Ok(ApiResponse<object>.Ok(promos));
        });

        return group;
    }
}
