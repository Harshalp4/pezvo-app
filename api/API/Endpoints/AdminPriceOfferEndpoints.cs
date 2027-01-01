namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Application.Services.PriceOffers;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin → Price offers: dated offers that show a crossed list price and an
/// offer price in the apps, and are charged on the bill. The path sits under
/// /admin/promo so it uses the Coupons view / manage permissions.
/// </summary>
public static class AdminPriceOfferEndpoints
{
    public static RouteGroupBuilder MapAdminPriceOfferEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/promo-offers")
            .WithTags("Admin Price Offers")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce);

        // Offers plus the catalogue the form needs (services, levels, items with
        // their real list prices, so the page can preview the offer prices).
        group.MapGet("", async (AppDbContext db) =>
        {
            var offers = await PriceOfferRules.LoadAsync(db);
            var services = await db.Services.AsNoTracking()
                .Where(s => s.IsActive)
                .Include(s => s.GarmentTypes)
                .Include(s => s.Treatments).ThenInclude(t => t.ItemPrices)
                .OrderBy(s => s.SortOrder)
                .AsSplitQuery()
                .ToListAsync();
            var catalogue = services.Select(s =>
            {
                var dto = ServiceCatalogMapper.ToDto(s, null);
                return new
                {
                    dto.Id,
                    Name = dto.DisplayName ?? dto.Name,
                    Levels = (dto.CareLevels ?? new()).Select(l => new { l.Code, l.Name }).ToList(),
                    Items = dto.GarmentTypes.Select(g => new
                    {
                        g.Id,
                        g.Name,
                        Price = g.PriceOverride ?? dto.PricePerPiece,
                        g.CarePrices,
                    }).ToList(),
                };
            }).ToList();
            var today = DateOnly.FromDateTime(DateTime.UtcNow.AddMinutes(330)).ToString("yyyy-MM-dd");
            return Results.Ok(ApiResponse<object>.Ok(new { offers, services = catalogue, today }));
        });

        // Replace the whole list (the page edits it as one). Every offer is
        // checked; nothing is saved if any offer has a problem.
        group.MapPut("", async (List<PriceOffer> offers, AppDbContext db, ClaimsPrincipal user,
            ILogger<Program> logger) =>
        {
            offers ??= new();
            if (offers.Count > 50)
                return Results.BadRequest(ApiResponse.Fail("Up to 50 offers. Delete ended ones first."));
            var serviceIds = (await db.Services.Where(s => s.IsActive).Select(s => s.Id).ToListAsync()).ToHashSet();
            var errors = new List<string>();
            foreach (var o in offers)
            {
                if (o.Id == Guid.Empty) o.Id = Guid.NewGuid();
                o.Name = (o.Name ?? "").Trim();
                o.Badge = string.IsNullOrWhiteSpace(o.Badge) ? null : o.Badge.Trim();
                o.Levels = (o.Levels ?? new()).Select(l => l.Trim().ToLowerInvariant()).Distinct().ToList();
                o.GarmentIds = (o.GarmentIds ?? new()).Distinct().ToList();
                o.Kind = (o.Kind ?? "percent").Trim().ToLowerInvariant();
                errors.AddRange(PriceOfferRules.Validate(o, serviceIds));
            }
            if (errors.Count > 0)
                return Results.BadRequest(ApiResponse.Fail(string.Join(" ", errors.Distinct())));

            var json = JsonSerializer.Serialize(offers, PriceOfferRules.Json);
            var row = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == PriceOfferRules.ConfigKey);
            if (row == null)
            {
                db.AppConfigs.Add(new AppConfig
                {
                    Id = Guid.NewGuid(),
                    Key = PriceOfferRules.ConfigKey,
                    Value = json,
                    ValueType = "json",
                    Description = "Price offers (Admin → Price offers). Edit there, not here.",
                    IsActive = true,
                    UpdatedAt = DateTime.UtcNow,
                });
            }
            else
            {
                row.Value = json;
                row.UpdatedAt = DateTime.UtcNow;
            }
            await db.SaveChangesAsync();
            logger.LogInformation("Price offers saved by {User}: {Count} offers",
                user.FindFirstValue(ClaimTypes.NameIdentifier), offers.Count);
            return Results.Ok(ApiResponse<object>.Ok(new { offers }));
        });

        return group;
    }
}
