namespace Pezvo.API.Application.Services.CareLevels;

/// <summary>Care level codes. Stored lower-case on levels, order lines and orders.</summary>
public static class CareLevelCodes
{
    public const string Regular = "regular";
    public const string Premium = "premium";
    public const string Express = "express";

    public static readonly string[] All = { Regular, Premium, Express };

    /// <summary>"Premium" / " premium " → "premium"; unknown or blank → null.</summary>
    public static string? Normalize(string? code)
    {
        var c = (code ?? "").Trim().ToLowerInvariant();
        if (c is "premium_express" or "premium-express" or "premiumexpress") c = Express;
        return All.Contains(c) ? c : null;
    }

    /// <summary>Default name, multiplier, turnaround, coins and benefits for a new level.</summary>
    public static (string Name, decimal Multiplier, int Hours, decimal Coins, string Benefits, int Sort) Defaults(string code) => code switch
    {
        Regular => ("Regular", 0.80m, 48, 1m, "Dry iron, folded", 1),
        Premium => ("Premium", 1.15m, 48, 2m, "Steam press, crisp collar & cuffs, stain spot-check, on hangers or folded", 2),
        Express => ("Premium Express", 1.70m, 24, 2m, "Everything in Premium, ready in 24 hrs", 3),
        _ => throw new ArgumentOutOfRangeException(nameof(code)),
    };
}

/// <summary>
/// Pure care level money maths, shared by booking, the rider count and
/// delivery coins so every path charges and rewards the same way.
/// </summary>
public static class CareLevelPricing
{
    /// <summary>Whole rupees, halves rounded up (₹15.50 → ₹16).</summary>
    public static decimal RoundRupees(decimal value) => Math.Round(value, 0, MidpointRounding.AwayFromZero);

    /// <summary>
    /// Price of one item at a level: the admin override when set, otherwise the
    /// item's normal price × the level multiplier, rounded to whole rupees.
    /// Shirt ₹19: Regular ×0.80 = ₹15, Premium ×1.15 = ₹22, Express ×1.70 = ₹32.
    /// </summary>
    public static decimal LevelPrice(decimal basePrice, decimal multiplier, decimal? overridePrice = null) =>
        overridePrice is decimal o && o >= 0 ? o : RoundRupees(basePrice * multiplier);

    /// <summary>
    /// Coins multiplier for a whole order. Lines are weighted by their money,
    /// so a ₹100 Premium (2×) line plus a ₹100 plain line earns 1.5×. With no
    /// lines (rider still to count) the order's own level decides. Lines and
    /// orders without a level earn 1× — exactly today's coins.
    /// </summary>
    public static decimal OrderCoinMultiplier(
        IEnumerable<(decimal Subtotal, decimal CoinMultiplier)> lines, decimal? orderMultiplier)
    {
        var list = lines.Where(l => l.Subtotal > 0).ToList();
        if (list.Count == 0) return orderMultiplier is decimal m && m > 0 ? m : 1m;
        var total = list.Sum(l => l.Subtotal);
        var weighted = list.Sum(l => l.Subtotal * (l.CoinMultiplier > 0 ? l.CoinMultiplier : 1m));
        return total > 0 ? weighted / total : 1m;
    }

    /// <summary>Coins earned on delivery. Multiplier 1 gives exactly the old formula.</summary>
    public static int CoinsEarned(decimal totalAmount, decimal coinEarnPercent, int coinsPerRupee, decimal coinMultiplier = 1m) =>
        (int)(totalAmount * (coinEarnPercent / 100m) * coinsPerRupee * coinMultiplier);

    /// <summary>
    /// Part of the subtotal the express surcharge applies to. Care level lines
    /// already carry their turnaround in the price (Premium Express), so they
    /// are never charged the express surcharge again. Without care level lines
    /// this is the whole subtotal, as before.
    /// </summary>
    public static decimal ExpressChargeBase(decimal subTotal, decimal careLevelSubtotal) =>
        Math.Max(0m, subTotal - Math.Max(0m, careLevelSubtotal));

    /// <summary>
    /// Promised turnaround: the level's hours when the order has a level,
    /// else express or standard hours from settings.
    /// </summary>
    public static int TurnaroundHours(int? levelHours, bool isExpress, int standardHours, int expressHours) =>
        levelHours is int h && h > 0 ? h : (isExpress ? expressHours : standardHours);
}
