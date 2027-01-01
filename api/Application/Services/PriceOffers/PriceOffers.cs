namespace Pezvo.API.Application.Services.PriceOffers;

using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// A dated price offer on a service ("Ironing 25% off until 31 Jan").
///
/// Honesty rules, enforced here and nowhere else:
/// - the crossed price is always the item's real list price (never typed);
/// - every offer has a start and an end date;
/// - one offer per item: when two match, the lower price wins;
/// - the offer price is rounded DOWN to the rupee, so "25% off" is never less;
/// - coupons and Pezvo Cash apply after, on the offer price (the bill uses it).
/// Stored as JSON in AppConfig["price_offers"], so no schema change is needed.
/// </summary>
public sealed class PriceOffer
{
    public Guid Id { get; set; }
    public string Name { get; set; } = "";
    public Guid ServiceId { get; set; }
    /// <summary>Care level codes it covers; empty = every line of the service.</summary>
    public List<string> Levels { get; set; } = new();
    /// <summary>Items it covers; empty = every item of the service.</summary>
    public List<Guid> GarmentIds { get; set; } = new();
    /// <summary>"percent" or "flat" (rupees off per piece).</summary>
    public string Kind { get; set; } = "percent";
    public decimal Value { get; set; }
    /// <summary>First and last day, inclusive, India time (yyyy-MM-dd).</summary>
    public string Starts { get; set; } = "";
    public string Ends { get; set; } = "";
    public string? Badge { get; set; }
    public bool Active { get; set; } = true;

    public string BadgeText => string.IsNullOrWhiteSpace(Badge)
        ? (Kind == "flat" ? $"₹{Value:0} OFF" : $"{Value:0.##}% OFF")
        : Badge!.Trim();
}

/// <summary>What the apps get for one live offer (inside /api/services).</summary>
public sealed record PriceOfferDto(
    Guid Id, string Name, List<string> Levels, List<Guid> GarmentIds,
    string Kind, decimal Value, string Starts, string Ends, string Badge);

public static class PriceOfferRules
{
    public const string ConfigKey = "price_offers";
    private static readonly TimeSpan Ist = TimeSpan.FromMinutes(330);

    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.Never,
    };

    public static List<PriceOffer> Parse(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return new();
        try { return JsonSerializer.Deserialize<List<PriceOffer>>(json, Json) ?? new(); }
        catch (JsonException) { return new(); }
    }

    public static async Task<List<PriceOffer>> LoadAsync(AppDbContext db)
    {
        var raw = await db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == ConfigKey)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        return Parse(raw);
    }

    static bool TryDay(string s, out DateOnly d) =>
        DateOnly.TryParseExact(s?.Trim(), "yyyy-MM-dd", out d);

    /// <summary>Live at <paramref name="utc"/>: switched on and inside its dates (India time).</summary>
    public static bool IsLive(PriceOffer o, DateTime utc)
    {
        if (!o.Active || o.Value <= 0) return false;
        if (!TryDay(o.Starts, out var s) || !TryDay(o.Ends, out var e)) return false;
        var today = DateOnly.FromDateTime(utc.Add(Ist));
        return today >= s && today <= e;
    }

    public static bool Covers(PriceOffer o, Guid serviceId, Guid? garmentId, string? levelCode)
    {
        if (o.ServiceId != serviceId) return false;
        if (o.GarmentIds.Count > 0 && (garmentId == null || !o.GarmentIds.Contains(garmentId.Value)))
            return false;
        if (o.Levels.Count > 0 && (levelCode == null || !o.Levels.Contains(levelCode)))
            return false;
        return true;
    }

    public static decimal PriceAfter(PriceOffer o, decimal list)
    {
        var p = o.Kind == "flat" ? list - o.Value : list * (100m - o.Value) / 100m;
        p = Math.Floor(p);
        return p < 1 ? Math.Min(1m, list) : p;
    }

    /// <summary>
    /// Best live offer for one line and its price. Returns the list price and
    /// null when nothing applies (or the offer would not lower the price).
    /// </summary>
    public static (decimal Price, PriceOffer? Offer) Best(
        IEnumerable<PriceOffer> offers, decimal list, Guid serviceId, Guid? garmentId,
        string? levelCode, DateTime utc)
    {
        decimal best = list;
        PriceOffer? hit = null;
        foreach (var o in offers)
        {
            if (!IsLive(o, utc) || !Covers(o, serviceId, garmentId, levelCode)) continue;
            var p = PriceAfter(o, list);
            if (p < best) { best = p; hit = o; }
        }
        return (best, hit);
    }

    public static PriceOfferDto ToDto(PriceOffer o) =>
        new(o.Id, o.Name.Trim(), o.Levels, o.GarmentIds, o.Kind, o.Value, o.Starts, o.Ends, o.BadgeText);

    /// <summary>Live offers for a service, for the apps.</summary>
    public static List<PriceOfferDto>? LiveFor(IEnumerable<PriceOffer> offers, Guid serviceId, DateTime utc)
    {
        var live = offers.Where(o => o.ServiceId == serviceId && IsLive(o, utc)).Select(ToDto).ToList();
        return live.Count == 0 ? null : live;
    }

    /// <summary>Problems that stop an offer from being saved (empty = fine).</summary>
    public static List<string> Validate(PriceOffer o, ISet<Guid> serviceIds)
    {
        var errors = new List<string>();
        var label = string.IsNullOrWhiteSpace(o.Name) ? "An offer" : $"\"{o.Name.Trim()}\"";
        if (string.IsNullOrWhiteSpace(o.Name) || o.Name.Trim().Length > 60)
            errors.Add($"{label}: give it a name (up to 60 characters).");
        if (!serviceIds.Contains(o.ServiceId))
            errors.Add($"{label}: choose a service.");
        if (o.Kind is not ("percent" or "flat"))
            errors.Add($"{label}: discount must be a % or ₹ off.");
        if (o.Kind == "percent" && (o.Value <= 0 || o.Value > 90))
            errors.Add($"{label}: % off must be between 1 and 90.");
        if (o.Kind == "flat" && (o.Value <= 0 || o.Value > 5000))
            errors.Add($"{label}: ₹ off must be between 1 and 5000.");
        if (!TryDay(o.Starts, out var s) || !TryDay(o.Ends, out var e))
            errors.Add($"{label}: every offer needs a start and an end date.");
        else if (e < s)
            errors.Add($"{label}: the end date is before the start date.");
        else if (e.DayNumber - s.DayNumber > 92)
            errors.Add($"{label}: an offer can run up to 3 months. Start a new one after.");
        if (o.Levels.Any(l => l is not ("regular" or "premium" or "express")))
            errors.Add($"{label}: unknown care level.");
        if (o.Badge is { Length: > 16 })
            errors.Add($"{label}: badge text up to 16 characters.");
        return errors;
    }
}
