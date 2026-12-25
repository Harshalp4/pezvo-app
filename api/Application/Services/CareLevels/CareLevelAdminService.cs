namespace Pezvo.API.Application.Services.CareLevels;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>Admin: switch care levels on per service, edit levels and per-item level prices.</summary>
public class CareLevelAdminService
{
    private const string ServicesCacheKey = "services_all"; // public GET /api/services cache
    private readonly AppDbContext _db;
    private readonly IMemoryCache _cache;

    public CareLevelAdminService(AppDbContext db, IMemoryCache cache)
    {
        _db = db;
        _cache = cache;
    }

    public async Task<Result<AdminCareLevelsDto>> GetAsync(Guid serviceId)
    {
        var service = await _db.Services.AsNoTracking()
            .Include(s => s.GarmentTypes)
            .Include(s => s.Treatments.Where(t => t.Code != null)).ThenInclude(t => t.ItemPrices)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == serviceId);
        if (service == null) return Result<AdminCareLevelsDto>.NotFound("Service not found");
        return Result<AdminCareLevelsDto>.Success(ToDto(service));
    }

    public async Task<Result<AdminCareLevelsDto>> UpdateAsync(Guid serviceId, UpdateCareLevelsRequest request)
    {
        var service = await _db.Services
            .Include(s => s.Treatments.Where(t => t.Code != null))
            .FirstOrDefaultAsync(s => s.Id == serviceId);
        if (service == null) return Result<AdminCareLevelsDto>.NotFound("Service not found");

        string? badgeStyle = null;
        if (request.BadgeStyle != null)
        {
            badgeStyle = CareLevelBadgeStyle.Normalize(request.BadgeStyle);
            if (badgeStyle == null) return Fail("Badge style must be ribbon, label or none.");
        }

        var incoming = request.Levels ?? new List<UpdateCareLevelRequest>();
        var seen = new HashSet<string>();
        foreach (var l in incoming)
        {
            var code = CareLevelCodes.Normalize(l.Code);
            if (code == null) return Fail($"Unknown care level \"{l.Code}\". Use regular, premium or express.");
            if (!seen.Add(code)) return Fail($"The {code} level is listed twice.");
            if (string.IsNullOrWhiteSpace(l.Name)) return Fail("Every level needs a name.");
            if (l.PriceMultiplier <= 0 || l.PriceMultiplier > 10)
                return Fail($"{l.Name}: the price multiplier must be between 0.01 and 10 (1 = today's price).");
            if (l.TurnaroundHours is int h && (h < 1 || h > 720))
                return Fail($"{l.Name}: turnaround must be between 1 and 720 hours.");
            if (l.CoinMultiplier < 0 || l.CoinMultiplier > 10)
                return Fail($"{l.Name}: the cashback multiplier must be between 0 and 10 (1 = normal, 2 = double).");
            if (l.Features != null && CareLevelFeatures.Clean(l.Features).Count > CareLevelFeatures.MaxFeatures)
                return Fail($"{l.Name}: keep it to {CareLevelFeatures.MaxFeatures} lines or fewer.");
            if (!string.IsNullOrWhiteSpace(l.ImageUrl) &&
                !(Uri.TryCreate(l.ImageUrl.Trim(), UriKind.Absolute, out var u) && u.Scheme == Uri.UriSchemeHttps))
                return Fail($"{l.Name}: the picture must be an https:// link.");
        }

        var now = DateTime.UtcNow;
        foreach (var l in incoming)
        {
            var code = CareLevelCodes.Normalize(l.Code)!;
            var row = service.Treatments.FirstOrDefault(t => t.Code == code);
            if (row == null)
            {
                row = new ServiceTreatment
                {
                    Id = Guid.NewGuid(), ServiceId = service.Id, Code = code,
                    SortOrder = CareLevelCodes.Defaults(code).Sort, CreatedAt = now,
                    FeaturesJson = CareLevelFeatures.Serialize(CareLevelFeatures.Defaults(code)),
                };
                _db.ServiceTreatments.Add(row);
                service.Treatments.Add(row);
            }
            row.Name = Trim(l.Name, 100)!;
            row.Benefits = Trim(l.Benefits, 500);
            row.Description = row.Benefits;
            row.PriceMultiplier = Math.Round(l.PriceMultiplier, 2);
            row.TurnaroundHours = l.TurnaroundHours;
            row.CoinMultiplier = Math.Round(l.CoinMultiplier, 2);
            row.IsDefault = l.IsDefault;
            row.BadgeText = Trim(l.BadgeText, 40);
            row.ShowBadge = l.ShowBadge && row.BadgeText != null;
            row.IsActive = l.IsActive;
            if (l.Features != null) row.FeaturesJson = CareLevelFeatures.Serialize(l.Features);
            row.ImageUrl = Trim(l.ImageUrl, 500);
            row.AutoMostChosen = l.AutoMostChosen;
            row.UpdatedAt = now;
        }

        var active = service.Treatments.Where(t => t.IsActive).OrderBy(t => t.SortOrder).ToList();
        if (request.CareLevelsEnabled && active.Count == 0)
            return Fail("Turn on at least one level before switching care levels on.");

        // Exactly one pre-selected level among the active ones (Premium if unclear).
        var defaults = active.Where(t => t.IsDefault).ToList();
        if (defaults.Count != 1 && active.Count > 0)
        {
            var keep = defaults.FirstOrDefault()
                ?? active.FirstOrDefault(t => t.Code == CareLevelCodes.Premium) ?? active[0];
            foreach (var t in service.Treatments) t.IsDefault = t == keep;
        }
        foreach (var t in service.Treatments.Where(t => !t.IsActive)) t.IsDefault = false;

        service.CareLevelsEnabled = request.CareLevelsEnabled;
        service.DisplayName = Trim(request.DisplayName, 100);
        if (badgeStyle != null) service.BadgeStyle = badgeStyle;
        service.UpdatedAt = now;
        await _db.SaveChangesAsync();
        _cache.Remove(ServicesCacheKey);
        return await GetAsync(serviceId);
    }

    public async Task<Result<AdminCareLevelsDto>> SetItemPriceAsync(Guid serviceId, string code, Guid garmentTypeId, SetCareItemPriceRequest request)
    {
        var c = CareLevelCodes.Normalize(code);
        if (c == null) return Fail("Unknown care level.");
        var level = await _db.ServiceTreatments.FirstOrDefaultAsync(t => t.ServiceId == serviceId && t.Code == c);
        if (level == null) return Fail("Save the care levels first, then set item prices.");
        var garment = await _db.GarmentTypes.FirstOrDefaultAsync(g => g.Id == garmentTypeId && g.ServiceId == serviceId);
        if (garment == null) return Result<AdminCareLevelsDto>.NotFound("Item not found in this service");
        if (request.Price is decimal p && (p < 0 || p > 100000)) return Fail("Enter a price between ₹0 and ₹1,00,000.");

        var row = await _db.GarmentTypeTreatmentPrices
            .FirstOrDefaultAsync(x => x.GarmentTypeId == garmentTypeId && x.ServiceTreatmentId == level.Id);
        var now = DateTime.UtcNow;
        if (request.Price is decimal price)
        {
            if (row == null)
                _db.GarmentTypeTreatmentPrices.Add(new GarmentTypeTreatmentPrice
                {
                    Id = Guid.NewGuid(), GarmentTypeId = garmentTypeId, ServiceTreatmentId = level.Id,
                    Price = Math.Round(price, 2), CreatedAt = now, UpdatedAt = now,
                });
            else { row.Price = Math.Round(price, 2); row.UpdatedAt = now; }
        }
        else if (row != null)
        {
            _db.GarmentTypeTreatmentPrices.Remove(row);
        }
        await _db.SaveChangesAsync();
        _cache.Remove(ServicesCacheKey);
        return await GetAsync(serviceId);
    }

    private static AdminCareLevelsDto ToDto(Service service)
    {
        var saved = service.Treatments.Where(t => t.Code != null).ToList();
        var levels = CareLevelCodes.All.Select(code =>
        {
            var row = saved.FirstOrDefault(t => t.Code == code);
            if (row != null)
                return new AdminCareLevelDto(row.Id, code, row.Name, row.Benefits, row.PriceMultiplier,
                    row.TurnaroundHours, row.CoinMultiplier, row.IsDefault, row.BadgeText, row.ShowBadge,
                    row.IsActive, row.SortOrder, CareLevelFeatures.Parse(row.FeaturesJson), row.ImageUrl,
                    row.AutoMostChosen);
            var d = CareLevelCodes.Defaults(code);
            var isPremium = code == CareLevelCodes.Premium;
            var badge = CareLevelBadge.DefaultFor(code);
            return new AdminCareLevelDto(null, code, d.Name, d.Benefits, d.Multiplier, d.Hours, d.Coins,
                isPremium, badge, badge != null, true, d.Sort,
                CareLevelFeatures.Defaults(code), null, false);
        }).OrderBy(l => l.SortOrder).ToList();

        var items = service.GarmentTypes.OrderBy(g => g.SortOrder).Select(g =>
        {
            var basePrice = g.PriceOverride ?? service.PricePerPiece;
            var prices = levels.Select(l =>
            {
                var computed = CareLevelPricing.LevelPrice(basePrice, l.PriceMultiplier);
                var row = saved.FirstOrDefault(t => t.Code == l.Code);
                decimal? ovr = row?.ItemPrices.FirstOrDefault(p => p.GarmentTypeId == g.Id)?.Price;
                return new AdminCareItemPriceDto(l.Code, computed, ovr, ovr ?? computed);
            }).ToList();
            return new AdminCareItemDto(g.Id, g.Name, basePrice, prices);
        }).ToList();

        return new AdminCareLevelsDto(service.Id, service.Name, service.DisplayName, service.CareLevelsEnabled,
            service.PricePerPiece, levels, items,
            CareLevelBadgeStyle.Normalize(service.BadgeStyle) ?? CareLevelBadgeStyle.Ribbon);
    }

    private static string? Trim(string? s, int max)
    {
        if (string.IsNullOrWhiteSpace(s)) return null;
        s = s.Trim();
        return s.Length > max ? s[..max] : s;
    }

    private static Result<AdminCareLevelsDto> Fail(string message) => Result<AdminCareLevelsDto>.Failure(message);
}
