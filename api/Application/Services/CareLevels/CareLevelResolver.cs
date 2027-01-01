namespace Pezvo.API.Application.Services.CareLevels;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Application.Services.PriceOffers;
using Pezvo.API.Infrastructure.Data;

/// <summary>Price and level of one billing line, as decided at booking / count.</summary>
public sealed record LineQuote(
    decimal PricePerPiece,
    decimal TreatmentMultiplier,
    Guid? TreatmentId,
    string? TreatmentName,
    string? CareLevelCode,
    decimal CoinMultiplier,
    ServiceTreatment? Level,
    // Price before a price offer (null = no offer applied) and the offer.
    decimal? ListPrice = null,
    string? OfferName = null);

/// <summary>
/// Works out the price of an order line from the catalogue, including care
/// levels. One place for booking, walk-in, phone orders and the rider count.
///
/// Legacy rule: a line with no level asked for (old app builds, older
/// orders) is charged the plain item price exactly as before, never Regular.
/// A level applies only when the service has care levels switched on and the
/// client (or the order) asked for one.
/// </summary>
public sealed class CareLevelResolver
{
    private readonly AppDbContext _db;
    private readonly Dictionary<Guid, List<ServiceTreatment>> _levels = new();

    private readonly DateTime _pricedAt;
    private List<PriceOffer>? _offers;

    /// <param name="pricedAt">
    /// When the order was booked (UTC). Price offers are judged at this time,
    /// so a counted or edited order keeps the offer it was booked with.
    /// </param>
    public CareLevelResolver(AppDbContext db, DateTime? pricedAt = null)
    {
        _db = db;
        _pricedAt = pricedAt ?? DateTime.UtcNow;
    }

    /// <summary>Applies the best live price offer to a quoted line (see PriceOfferRules).</summary>
    private async Task<LineQuote> WithOfferAsync(Service service, GarmentType? garment, LineQuote q)
    {
        _offers ??= await PriceOfferRules.LoadAsync(_db);
        if (_offers.Count == 0) return q;
        var (price, offer) = PriceOfferRules.Best(_offers, q.PricePerPiece, service.Id, garment?.Id,
            q.CareLevelCode, _pricedAt);
        return offer == null ? q : q with { PricePerPiece = price, ListPrice = q.PricePerPiece, OfferName = offer.Name };
    }

    /// <summary>Active care levels of a service (empty when switched off).</summary>
    public async Task<List<ServiceTreatment>> LevelsForAsync(Service service)
    {
        if (!service.CareLevelsEnabled) return new List<ServiceTreatment>();
        if (_levels.TryGetValue(service.Id, out var cached)) return cached;
        var levels = await _db.ServiceTreatments.AsNoTracking()
            .Where(t => t.ServiceId == service.Id && t.Code != null && t.IsActive)
            .OrderBy(t => t.SortOrder)
            .ToListAsync();
        _levels[service.Id] = levels;
        return levels;
    }

    /// <summary>
    /// The level row for an order-level code. Used for rider-count orders,
    /// where there is no line yet: the preferred service when given and it has
    /// that level, else the first service (by sort order) offering it.
    /// </summary>
    public async Task<ServiceTreatment?> FindOrderLevelAsync(string? code, Guid? preferredServiceId = null)
    {
        var c = CareLevelCodes.Normalize(code);
        if (c == null) return null;
        var q = _db.ServiceTreatments.AsNoTracking()
            .Where(t => t.Code == c && t.IsActive && t.Service.CareLevelsEnabled && t.Service.IsActive);
        if (preferredServiceId is Guid sid)
        {
            var preferred = await q.FirstOrDefaultAsync(t => t.ServiceId == sid);
            if (preferred != null) return preferred;
        }
        return await q.OrderBy(t => t.Service.SortOrder).FirstOrDefaultAsync();
    }

    /// <param name="itemLevel">Level the client sent on the line (code).</param>
    /// <param name="treatmentId">Treatment the client sent on the line (older option or a level id).</param>
    /// <param name="orderLevel">Level chosen for the whole order; used when the line has none.</param>
    public async Task<LineQuote> QuoteAsync(Service service, GarmentType? garment,
        string? itemLevel, Guid? treatmentId, string? orderLevel) =>
        await WithOfferAsync(service, garment, await ListQuoteAsync(service, garment, itemLevel, treatmentId, orderLevel));

    /// <summary>The line at its list price (care level applied, no price offer).</summary>
    private async Task<LineQuote> ListQuoteAsync(Service service, GarmentType? garment,
        string? itemLevel, Guid? treatmentId, string? orderLevel)
    {
        var basePrice = garment?.PriceOverride ?? service.PricePerPiece;

        var levels = await LevelsForAsync(service);
        if (levels.Count > 0)
        {
            ServiceTreatment? level = null;
            var code = CareLevelCodes.Normalize(itemLevel);
            if (code != null) level = levels.FirstOrDefault(l => l.Code == code);
            else if (treatmentId is Guid tid) level = levels.FirstOrDefault(l => l.Id == tid);
            if (level == null && code == null && treatmentId == null)
            {
                var oc = CareLevelCodes.Normalize(orderLevel);
                if (oc != null) level = levels.FirstOrDefault(l => l.Code == oc);
            }

            if (level != null)
            {
                decimal? overridePrice = garment == null
                    ? null
                    : await _db.GarmentTypeTreatmentPrices.AsNoTracking()
                        .Where(p => p.GarmentTypeId == garment.Id && p.ServiceTreatmentId == level.Id)
                        .Select(p => (decimal?)p.Price)
                        .FirstOrDefaultAsync();
                var price = CareLevelPricing.LevelPrice(basePrice, level.PriceMultiplier, overridePrice);
                return new LineQuote(price, level.PriceMultiplier, level.Id, level.Name, level.Code,
                    level.CoinMultiplier > 0 ? level.CoinMultiplier : 1m, level);
            }
        }

        // Older free-form treatments (bags / shoes): unchanged behaviour.
        if (treatmentId is Guid id)
        {
            var treatment = await _db.ServiceTreatments.FindAsync(id);
            if (treatment != null && treatment.ServiceId == service.Id && treatment.Code == null)
                return new LineQuote(basePrice * treatment.PriceMultiplier, treatment.PriceMultiplier,
                    treatment.Id, treatment.Name, null, 1m, null);
        }

        // No level: today's price exactly.
        return new LineQuote(basePrice, 1.0m, null, null, null, 1m, null);
    }

    /// <summary>
    /// Level that describes the whole order: the one asked for at order level,
    /// else the level covering most pieces among the lines.
    /// </summary>
    public static string? DominantCode(string? requested, IEnumerable<OrderItem> items)
    {
        var r = CareLevelCodes.Normalize(requested);
        if (r != null) return r;
        return items.Where(i => i.CareLevelCode != null)
            .GroupBy(i => i.CareLevelCode!)
            .OrderByDescending(g => g.Sum(i => i.Quantity))
            .ThenByDescending(g => Array.IndexOf(CareLevelCodes.All, g.Key))
            .Select(g => g.Key)
            .FirstOrDefault();
    }
}
