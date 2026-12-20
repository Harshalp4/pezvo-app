namespace Pezvo.API.Application.Services;

using System.Globalization;
using System.Text.RegularExpressions;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Domain.Entities;

/// <summary>
/// The locality an order sits in ("Dombivli East", "Khadakpada"), used by the
/// ops app's AREA filter on both the shop board and the rider job list, so
/// both apps see the same string for the same order.
///
/// Order of preference:
///   1. address City, unless it is just the city name (Kalyan, Thane, …)
///   2. address AddressLine2 (same rule)
///   3. the service zone matched by pincode: its Area, else its Name
/// If every candidate is a generic city name, the first one is used anyway.
/// </summary>
public static partial class OrderArea
{
    private static readonly HashSet<string> GenericNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "kalyan", "dombivli", "thane", "mumbai", "navi mumbai", "maharashtra",
    };

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();

    /// <summary>Trim, collapse spaces, drop stray commas/dots at the ends, Title Case.</summary>
    public static string? Normalize(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var s = Spaces().Replace(value.Trim(), " ").Trim(' ', ',', '.', '-');
        if (s.Length == 0) return null;
        return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(s.ToLowerInvariant());
    }

    public static bool IsGeneric(string? value)
    {
        var n = Normalize(value);
        return n == null || GenericNames.Contains(n);
    }

    /// <summary>Area string for an address and its pincode's service zone (either may be null).</summary>
    public static string? For(string? city, string? addressLine2, ServiceZone? zone)
    {
        var candidates = new[] { city, addressLine2, zone?.Area, zone?.Name }
            .Select(Normalize)
            .Where(c => c != null)
            .Cast<string>()
            .ToList();
        if (candidates.Count == 0) return null;
        return candidates.FirstOrDefault(c => !GenericNames.Contains(c)) ?? candidates[0];
    }

    public static string? For(Address? address, ServiceZone? zone) =>
        For(address?.City, address?.AddressLine2, zone);

    /// <summary>
    /// Zone for a pincode: an active zone first, else any zone with that
    /// pincode. Null when the pincode is blank or not configured.
    /// </summary>
    public static ServiceZone? ZoneFor(IReadOnlyCollection<ServiceZone> zones, string? pincode)
    {
        var pin = pincode?.Trim();
        if (string.IsNullOrEmpty(pin) || zones.Count == 0) return null;
        return zones.Where(z => z.Pincode.Trim() == pin)
            .OrderByDescending(z => z.IsActive)
            .ThenBy(z => z.SortOrder)
            .FirstOrDefault();
    }
}

/// <summary>"regular" | "premium" | "express" for a whole order, for card styling and sorting.</summary>
public static class OrderCareKind
{
    public const string Regular = "regular";
    public const string Premium = "premium";
    public const string Express = "express";

    /// <summary>
    /// Express when the order is express delivery or any line is express;
    /// else Premium when any line is premium; else Regular. When the order
    /// has no counted lines yet (pickup before counting), the level booked
    /// on the order itself decides.
    /// </summary>
    public static string Compute(bool isExpressDelivery, string? orderLevel, IEnumerable<string?> lineLevels)
    {
        var lines = lineLevels.Select(CareLevelCodes.Normalize).ToList();
        if (isExpressDelivery || lines.Contains(CareLevelCodes.Express)) return Express;
        if (lines.Contains(CareLevelCodes.Premium)) return Premium;
        if (lines.Count == 0)
        {
            var booked = CareLevelCodes.Normalize(orderLevel);
            if (booked == CareLevelCodes.Express) return Express;
            if (booked == CareLevelCodes.Premium) return Premium;
        }
        return Regular;
    }
}

/// <summary>Care + area fields added to every ops list row (shop board, rider jobs).</summary>
public record OrderListTags(string? Area, string CareKind, int PremiumItemCount, int TotalItemCount)
{
    public static OrderListTags For(Order order, ServiceZone? zone)
    {
        var items = order.Items ?? new List<OrderItem>();
        var premium = items
            .Where(i => CareLevelCodes.Normalize(i.CareLevelCode) is CareLevelCodes.Premium or CareLevelCodes.Express)
            .Sum(i => i.Quantity);
        return new OrderListTags(
            OrderArea.For(order.Address, zone),
            OrderCareKind.Compute(order.IsExpressDelivery, order.CareLevelCode, items.Select(i => i.CareLevelCode)),
            premium,
            items.Sum(i => i.Quantity));
    }

    public static OrderListTags For(Order order, IReadOnlyCollection<ServiceZone> zones) =>
        For(order, OrderArea.ZoneFor(zones, order.Address?.Pincode));
}
