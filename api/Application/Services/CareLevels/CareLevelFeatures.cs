namespace Pezvo.API.Application.Services.CareLevels;

using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Service;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// What a care level includes and doesn't ("Steam press ✓", "Hangers ✗"),
/// stored as JSON on the level row and shown as ticks / crosses.
/// </summary>
public static class CareLevelFeatures
{
    public const int MaxFeatures = 12;
    public const int MaxLabelLength = 60;

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    /// <summary>Stored JSON → features; blank or broken JSON → empty list.</summary>
    public static List<CareLevelFeatureDto> Parse(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return new List<CareLevelFeatureDto>();
        try
        {
            return (JsonSerializer.Deserialize<List<CareLevelFeatureDto>>(json, Json) ?? new())
                .Where(f => !string.IsNullOrWhiteSpace(f.Label))
                .Select(f => new CareLevelFeatureDto(f.Label.Trim(), f.Included))
                .ToList();
        }
        catch (JsonException)
        {
            return new List<CareLevelFeatureDto>();
        }
    }

    /// <summary>Trims labels, drops blanks; null when nothing is left.</summary>
    public static string? Serialize(IEnumerable<CareLevelFeatureDto>? features)
    {
        var clean = Clean(features);
        return clean.Count == 0 ? null : JsonSerializer.Serialize(clean, Json);
    }

    public static List<CareLevelFeatureDto> Clean(IEnumerable<CareLevelFeatureDto>? features) =>
        (features ?? Enumerable.Empty<CareLevelFeatureDto>())
            .Where(f => f != null && !string.IsNullOrWhiteSpace(f.Label))
            .Select(f => new CareLevelFeatureDto(
                f.Label.Trim().Length > MaxLabelLength ? f.Label.Trim()[..MaxLabelLength] : f.Label.Trim(),
                f.Included))
            .ToList();

    /// <summary>Starting features for a new level (same as the ironing seed).</summary>
    public static List<CareLevelFeatureDto> Defaults(string code) => code switch
    {
        CareLevelCodes.Regular => new()
        {
            new("Dry iron", true), new("Folded", true), new("Steam press", false), new("Hangers", false),
        },
        CareLevelCodes.Premium => new()
        {
            new("Steam press", true), new("Crisp collar & cuffs", true), new("Stain spot-check", true),
            new("Hangers or folded", true),
        },
        CareLevelCodes.Express => new()
        {
            new("Everything in Premium", true), new("Ready in 24 hrs", true),
        },
        _ => new(),
    };
}

/// <summary>
/// The badge customers see on a level card. "Most chosen" is only ever shown
/// when it is true: either the admin turned on the automatic badge and the
/// level really is over half of the service's recent care-level orders, or
/// the admin typed it themselves.
/// </summary>
public static class CareLevelBadge
{
    public const string MostChosen = "Most chosen";
    public const string Recommended = "Recommended";
    public const string Fastest = "Fastest · 24 hrs";

    /// <summary>Badge offered for a level that isn't saved yet: Premium "Recommended", Express "Fastest · 24 hrs", Regular none.</summary>
    public static string? DefaultFor(string code) => code switch
    {
        CareLevelCodes.Premium => Recommended,
        CareLevelCodes.Express => Fastest,
        _ => null,
    };
    public const int WindowDays = 30;

    /// <param name="share">This level's share (0–1) of the service's care-level orders in the window; null = no data.</param>
    public static string? Effective(bool showBadge, string? badgeText, bool autoMostChosen, double? share)
    {
        if (autoMostChosen && share is double s && s > 0.5) return MostChosen;
        return showBadge && !string.IsNullOrWhiteSpace(badgeText) ? badgeText.Trim() : null;
    }

    /// <summary>
    /// Share of orders per (service, level code). Each order counts once per
    /// service; an order whose lines of one service mix levels counts for each
    /// of them.
    /// </summary>
    public static Dictionary<(Guid ServiceId, string Code), double> Shares(
        IEnumerable<(Guid OrderId, Guid ServiceId, string Code)> rows)
    {
        var distinct = rows
            .Select(r => (r.OrderId, r.ServiceId, Code: CareLevelCodes.Normalize(r.Code)))
            .Where(r => r.Code != null)
            .Distinct()
            .ToList();
        var result = new Dictionary<(Guid, string), double>();
        foreach (var svc in distinct.GroupBy(r => r.ServiceId))
        {
            var orders = svc.Select(r => r.OrderId).Distinct().Count();
            if (orders == 0) continue;
            foreach (var level in svc.GroupBy(r => r.Code!))
                result[(svc.Key, level.Key)] = (double)level.Select(r => r.OrderId).Distinct().Count() / orders;
        }
        return result;
    }

    /// <summary>
    /// Level shares from the last <see cref="WindowDays"/> days of orders
    /// (cancelled ones left out). Lines carry their level and service; an
    /// order with no lines yet (rider counts) counts for
    /// <paramref name="countOrderServiceId"/>, the service whose level covers
    /// such bookings.
    /// </summary>
    public static async Task<Dictionary<(Guid ServiceId, string Code), double>> LoadSharesAsync(
        AppDbContext db, Guid? countOrderServiceId, DateTime utcNow)
    {
        var since = utcNow.AddDays(-WindowDays);
        var lines = await db.OrderItems.AsNoTracking()
            .Where(i => i.CareLevelCode != null && i.Order.CreatedAt >= since && i.Order.Status != OrderStatus.Cancelled)
            .Select(i => new { i.OrderId, i.ServiceId, Code = i.CareLevelCode! })
            .ToListAsync();
        var rows = lines.Select(l => (l.OrderId, l.ServiceId, l.Code)).ToList();
        if (countOrderServiceId is Guid sid)
        {
            var noLines = await db.Orders.AsNoTracking()
                .Where(o => o.CareLevelCode != null && o.CreatedAt >= since && o.Status != OrderStatus.Cancelled
                    && !o.Items.Any())
                .Select(o => new { o.Id, Code = o.CareLevelCode! })
                .ToListAsync();
            rows.AddRange(noLines.Select(o => (o.Id, sid, o.Code)));
        }
        return Shares(rows);
    }
}

/// <summary>How a service's level badges are drawn: corner ribbon, small label chip, or hidden.</summary>
public static class CareLevelBadgeStyle
{
    public const string Ribbon = "ribbon";
    public const string Label = "label";
    public const string None = "none";
    public static readonly string[] All = { Ribbon, Label, None };

    /// <returns>The style in lower case, or null when it isn't one of ribbon / label / none.</returns>
    public static string? Normalize(string? raw)
    {
        var s = raw?.Trim().ToLowerInvariant();
        return s != null && All.Contains(s) ? s : null;
    }
}
