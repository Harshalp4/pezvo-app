namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Service;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Application.Services.PriceOffers;

public static class ServiceEndpoints
{
    public static RouteGroupBuilder MapServiceEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/services").WithTags("Services");

        group.MapGet("/", async (IRepository<Domain.Entities.Service> serviceRepo, IMemoryCache cache,
            Infrastructure.Data.AppDbContext db) =>
        {
            const string cacheKey = "services_all";
            // Live price offers are added per request (the catalogue is cached).
            var offers = await PriceOfferRules.LoadAsync(db);
            var now = DateTime.UtcNow;
            List<ServiceDto> WithOffers(List<ServiceDto> list) => offers.Count == 0
                ? list
                : list.Select(d => d with { Offers = PriceOfferRules.LiveFor(offers, d.Id, now) }).ToList();

            if (cache.TryGetValue(cacheKey, out List<ServiceDto>? cached) && cached != null)
                return Results.Ok(ApiResponse<List<ServiceDto>>.Ok(WithOffers(cached)));

            var services = await serviceRepo.Query()
                .Where(s => s.IsActive)
                .Include(s => s.GarmentTypes.OrderBy(g => g.SortOrder))
                .Include(s => s.Treatments.Where(t => t.IsActive).OrderBy(t => t.SortOrder))
                    .ThenInclude(t => t.ItemPrices)
                .OrderBy(s => s.SortOrder)
                .AsSplitQuery()
                .ToListAsync();

            // Care levels (Regular / Premium / Premium Express) and per-item
            // level prices are additive fields; the 1.0 fields are unchanged.
            // Level shares of the last 30 days' orders, for the automatic
            // "Most chosen" badge (cached with the catalogue).
            Dictionary<(Guid, string), double>? shares = null;
            if (services.Any(s => s.CareLevelsEnabled && s.Treatments.Any(t => t.AutoMostChosen)))
            {
                var countService = services.Where(s => s.CareLevelsEnabled)
                    .OrderBy(s => s.SortOrder).Select(s => (Guid?)s.Id).FirstOrDefault();
                shares = await CareLevelBadge.LoadSharesAsync(db, countService, DateTime.UtcNow);
            }
            var dtos = services.Select(s => ServiceCatalogMapper.ToDto(s, shares)).ToList();
            cache.Set(cacheKey, dtos, TimeSpan.FromHours(1));
            return Results.Ok(ApiResponse<List<ServiceDto>>.Ok(WithOffers(dtos)));
        });

        return group;
    }
}
