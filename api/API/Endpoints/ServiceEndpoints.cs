namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Service;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.CareLevels;

public static class ServiceEndpoints
{
    public static RouteGroupBuilder MapServiceEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/services").WithTags("Services");

        group.MapGet("/", async (IRepository<Domain.Entities.Service> serviceRepo, IMemoryCache cache) =>
        {
            const string cacheKey = "services_all";
            if (cache.TryGetValue(cacheKey, out List<ServiceDto>? cached) && cached != null)
                return Results.Ok(ApiResponse<List<ServiceDto>>.Ok(cached));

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
            var dtos = services.Select(ServiceCatalogMapper.ToDto).ToList();
            cache.Set(cacheKey, dtos, TimeSpan.FromHours(1));
            return Results.Ok(ApiResponse<List<ServiceDto>>.Ok(dtos));
        });

        return group;
    }
}
