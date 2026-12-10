namespace Pezvo.API.Application.Services.CareLevels;

using Pezvo.API.Application.DTOs.Service;
using Pezvo.API.Domain.Entities;

/// <summary>Builds the public GET /api/services shape, including care levels.</summary>
public static class ServiceCatalogMapper
{
    /// <param name="service">Service with GarmentTypes, Treatments and Treatments.ItemPrices loaded.</param>
    public static ServiceDto ToDto(Service service) => ToDto(service, null);

    /// <param name="shares">Level share of recent orders per (service, code), for the automatic "Most chosen" badge.</param>
    public static ServiceDto ToDto(Service service,
        IReadOnlyDictionary<(Guid ServiceId, string Code), double>? shares)
    {
        var garments = service.GarmentTypes.OrderBy(g => g.SortOrder).ToList();
        var levels = service.CareLevelsEnabled
            ? service.Treatments.Where(t => t.Code != null && t.IsActive).OrderBy(t => t.SortOrder).ToList()
            : new List<ServiceTreatment>();

        decimal PriceAt(ServiceTreatment level, GarmentType? g)
        {
            var basePrice = g?.PriceOverride ?? service.PricePerPiece;
            decimal? ovr = g == null ? null
                : level.ItemPrices.FirstOrDefault(p => p.GarmentTypeId == g.Id)?.Price;
            return CareLevelPricing.LevelPrice(basePrice, level.PriceMultiplier, ovr);
        }

        var garmentDtos = garments.Select(g => new GarmentTypeDto(
            g.Id, g.Name, g.Emoji, g.PriceOverride, g.SortOrder,
            levels.Count == 0 ? null : levels.ToDictionary(l => l.Code!, l => PriceAt(l, g)))).ToList();

        var levelDtos = levels.Select(l =>
        {
            var perPiece = PriceAt(l, null);
            var from = garments.Count == 0 ? perPiece : garments.Min(g => PriceAt(l, g));
            double? share = shares != null && shares.TryGetValue((service.Id, l.Code!), out var sh) ? sh : null;
            return new CareLevelDto(l.Id, l.Code!, l.Name, l.Benefits, l.PriceMultiplier, l.TurnaroundHours,
                l.CoinMultiplier, l.IsDefault,
                CareLevelBadge.Effective(l.ShowBadge, l.BadgeText, l.AutoMostChosen, share),
                l.SortOrder, perPiece, from,
                CareLevelFeatures.Parse(l.FeaturesJson),
                string.IsNullOrWhiteSpace(l.ImageUrl) ? null : l.ImageUrl);
        }).ToList();

        var treatments = service.Treatments
            .Where(t => t.Code == null && t.IsActive)
            .OrderBy(t => t.SortOrder)
            .Select(t => new ServiceTreatmentDto(t.Id, t.Name, t.Description, t.PriceMultiplier, t.SortOrder))
            .ToList();

        return new ServiceDto(service.Id, service.Name, service.Description, service.Category,
            service.PricePerPiece, service.IconUrl, service.Emoji, service.SortOrder,
            garmentDtos, treatments,
            string.IsNullOrWhiteSpace(service.DisplayName) ? null : service.DisplayName,
            levels.Count > 0, levelDtos, CareLevelBadgeStyle.Normalize(service.BadgeStyle) ?? CareLevelBadgeStyle.Ribbon);
    }
}
