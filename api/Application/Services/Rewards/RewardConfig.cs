namespace Pezvo.API.Application.Services.Rewards;

using System.Globalization;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>One scratch card prize option: type, value (₹ or %) and weight.</summary>
public record ScratchPrize(RewardType Type, decimal Value, int Weight);

/// <summary>
/// Every reward amount, limit and switch, read from AppConfig (admin Settings →
/// Rewards (₹)). A missing or unreadable key falls back to the default here, so
/// a database that never got a key still behaves sensibly.
/// </summary>
public record RewardRules(
    decimal CashbackPercent,
    decimal ReferralRewardRupees,
    decimal ReferralFriendRewardRupees,
    decimal ReferralMinOrderRupees,
    string ReferralCreditOn,
    bool ReferralRequiresReview,
    int ReferralReminderDays,
    bool GoldenHourEnabled,
    int GoldenHourRupees,
    int[] StreakRewardsRupees,
    bool GamesEnabled,
    int GameMaxRupeesPerPlay,
    int GameMaxRupeesPerDay,
    int GameMaxPlaysPerDay,
    int CoinConversionRate,
    string CoinConversionMessage,
    IReadOnlyList<ScratchPrize> ScratchPrizes)
{
    public bool CreditOnPlaced => ReferralCreditOn == RewardConfig.CreditOnPlaced;
}

public static class RewardConfig
{
    public const string CreditOnDelivered = "delivered";
    public const string CreditOnPlaced = "placed";

    // ── Keys ──
    public const string CashbackPercentKey = "cashback_percent";
    public const string ReferralRewardKey = "referral_reward_rupees";
    public const string ReferralFriendRewardKey = "referral_friend_reward_rupees";
    public const string ReferralMinOrderKey = "referral_min_order_rupees";
    public const string ReferralCreditOnKey = "referral_credit_on";
    public const string ReferralRequiresReviewKey = "referral_requires_review";
    public const string ReferralReminderDaysKey = "referral_reminder_days";
    public const string GoldenHourEnabledKey = "golden_hour_enabled";
    public const string GoldenHourRupeesKey = "golden_hour_rupees";
    public const string StreakRewardsKey = "streak_rewards_rupees";
    public const string GamesEnabledKey = "games_enabled";
    public const string GameMaxPerPlayKey = "game_max_rupees_per_play";
    public const string GameMaxPerDayKey = "game_max_rupees_per_day";
    public const string GameMaxPlaysKey = "game_max_plays_per_day";
    public const string CoinConversionRateKey = "coin_conversion_rate";
    public const string CoinConversionMessageKey = "coin_conversion_message";
    public const string ScratchPrizesKey = "scratch_prizes";

    // ── Defaults (also seeded in AppConfigConfiguration + migration) ──
    public const string DefaultStreak = "[1,1,2,2,3,5,10]";
    public const string DefaultConversionMessage =
        "Your {coins} coins are now \u20B9{rupees} in Pezvo Cash. Use it on your next order.";
    public const string DefaultScratchPrizes =
        "[{\"type\":\"WalletCredit\",\"value\":10,\"weight\":30},{\"type\":\"WalletCredit\",\"value\":20,\"weight\":20}," +
        "{\"type\":\"WalletCredit\",\"value\":50,\"weight\":8},{\"type\":\"WalletCredit\",\"value\":5,\"weight\":20}," +
        "{\"type\":\"PercentDiscount\",\"value\":10,\"weight\":12},{\"type\":\"BetterLuck\",\"value\":0,\"weight\":10}]";

    public static readonly string[] Keys =
    [
        CashbackPercentKey, ReferralRewardKey, ReferralFriendRewardKey, ReferralMinOrderKey, ReferralCreditOnKey,
        ReferralRequiresReviewKey, ReferralReminderDaysKey, GoldenHourEnabledKey, GoldenHourRupeesKey, StreakRewardsKey,
        GamesEnabledKey, GameMaxPerPlayKey, GameMaxPerDayKey, GameMaxPlaysKey, CoinConversionRateKey,
        CoinConversionMessageKey, ScratchPrizesKey, "coins_per_rupee",
    ];

    /// <summary>Scratch prize types that can still be offered (no coins).</summary>
    public static readonly RewardType[] AllowedScratchTypes =
    [
        RewardType.WalletCredit, RewardType.FlatDiscount, RewardType.PercentDiscount,
        RewardType.FreeDelivery, RewardType.BetterLuck,
    ];

    public static async Task<RewardRules> LoadAsync(AppDbContext db)
    {
        var cfg = await db.AppConfigs.AsNoTracking()
            .Where(c => c.IsActive && Keys.Contains(c.Key))
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        return Parse(cfg);
    }

    public static RewardRules Parse(IReadOnlyDictionary<string, string> cfg)
    {
        decimal dec(string key, decimal fallback, decimal max = 100000m)
        {
            if (cfg.TryGetValue(key, out var v)
                && decimal.TryParse(v?.Trim(), NumberStyles.Number, CultureInfo.InvariantCulture, out var d)
                && d >= 0 && d <= max)
                return d;
            return fallback;
        }
        int integer(string key, int fallback, int max = 100000) => (int)Math.Floor(dec(key, fallback, max));
        bool flag(string key, bool fallback)
        {
            if (!cfg.TryGetValue(key, out var v) || string.IsNullOrWhiteSpace(v)) return fallback;
            return bool.TryParse(v.Trim(), out var b) ? b : fallback;
        }

        var creditOn = cfg.TryGetValue(ReferralCreditOnKey, out var co) ? co?.Trim().ToLowerInvariant() : null;
        if (creditOn != CreditOnPlaced) creditOn = CreditOnDelivered;

        // Old "coins per ₹1" rate is the fallback for the conversion rate.
        var legacyRate = integer("coins_per_rupee", 10);
        var rate = integer(CoinConversionRateKey, legacyRate > 0 ? legacyRate : 10);
        if (rate <= 0) rate = 10;

        var message = cfg.TryGetValue(CoinConversionMessageKey, out var m) && !string.IsNullOrWhiteSpace(m)
            ? m.Trim() : DefaultConversionMessage;

        return new RewardRules(
            CashbackPercent: dec(CashbackPercentKey, 1m, 100m),
            ReferralRewardRupees: Math.Floor(dec(ReferralRewardKey, 100m)),
            ReferralFriendRewardRupees: Math.Floor(dec(ReferralFriendRewardKey, 0m)),
            ReferralMinOrderRupees: dec(ReferralMinOrderKey, 299m),
            ReferralCreditOn: creditOn,
            ReferralRequiresReview: flag(ReferralRequiresReviewKey, true),
            ReferralReminderDays: integer(ReferralReminderDaysKey, 7, 365),
            GoldenHourEnabled: flag(GoldenHourEnabledKey, true),
            GoldenHourRupees: integer(GoldenHourRupeesKey, 10, 10000),
            StreakRewardsRupees: ParseStreak(cfg.TryGetValue(StreakRewardsKey, out var s) ? s : null),
            GamesEnabled: flag(GamesEnabledKey, true),
            GameMaxRupeesPerPlay: integer(GameMaxPerPlayKey, 2, 10000),
            GameMaxRupeesPerDay: integer(GameMaxPerDayKey, 5, 10000),
            GameMaxPlaysPerDay: integer(GameMaxPlaysKey, 3, 100),
            CoinConversionRate: rate,
            CoinConversionMessage: message,
            ScratchPrizes: ParseScratchPrizes(cfg.TryGetValue(ScratchPrizesKey, out var sp) ? sp : null));
    }

    /// <summary>Whole-rupee list, day 1..N (repeats the last day). Bad input = default.</summary>
    public static int[] ParseStreak(string? raw)
    {
        var fallback = new[] { 1, 1, 2, 2, 3, 5, 10 };
        if (string.IsNullOrWhiteSpace(raw)) return fallback;
        try
        {
            var values = JsonSerializer.Deserialize<decimal[]>(raw.Trim());
            if (values == null || values.Length == 0 || values.Length > 31 || values.Any(v => v < 0 || v > 10000))
                return fallback;
            return values.Select(v => (int)Math.Floor(v)).ToArray();
        }
        catch (JsonException) { return fallback; }
    }

    /// <summary>
    /// Scratch prize table. Unknown or coin types are dropped; an empty or bad
    /// table falls back to the default.
    /// </summary>
    public static IReadOnlyList<ScratchPrize> ParseScratchPrizes(string? raw)
    {
        var parsed = TryParseScratch(raw);
        return parsed is { Count: > 0 } ? parsed : TryParseScratch(DefaultScratchPrizes)!;
    }

    private static List<ScratchPrize>? TryParseScratch(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return null;
        try
        {
            using var doc = JsonDocument.Parse(raw.Trim());
            if (doc.RootElement.ValueKind != JsonValueKind.Array) return null;
            var list = new List<ScratchPrize>();
            foreach (var el in doc.RootElement.EnumerateArray())
            {
                if (el.ValueKind != JsonValueKind.Object) continue;
                string? typeName = null;
                decimal value = 0; int weight = 0;
                foreach (var p in el.EnumerateObject())
                {
                    var name = p.Name.ToLowerInvariant();
                    if (name == "type" && p.Value.ValueKind == JsonValueKind.String) typeName = p.Value.GetString();
                    else if (name == "value" && p.Value.ValueKind == JsonValueKind.Number) value = p.Value.GetDecimal();
                    else if (name == "weight" && p.Value.ValueKind == JsonValueKind.Number) weight = (int)p.Value.GetDecimal();
                }
                if (!Enum.TryParse<RewardType>(typeName, true, out var type) || !AllowedScratchTypes.Contains(type)) continue;
                if (weight <= 0 || value < 0 || value > 10000) continue;
                if (type == RewardType.WalletCredit) value = Math.Floor(value);
                if (type is RewardType.WalletCredit or RewardType.FlatDiscount or RewardType.PercentDiscount && value <= 0) continue;
                if (type == RewardType.PercentDiscount && value > 100) continue;
                list.Add(new ScratchPrize(type, value, weight));
            }
            return list;
        }
        catch (JsonException) { return null; }
    }

    /// <summary>Whole rupees of cashback: floor(paid × percent × multiplier / 100); never negative.</summary>
    public static decimal Cashback(decimal paid, decimal percent, decimal multiplier = 1m)
    {
        if (paid <= 0 || percent <= 0) return 0m;
        if (multiplier <= 0) multiplier = 1m;
        return Math.Floor(paid * percent * multiplier / 100m);
    }

    /// <summary>
    /// Game reward for one play: the score's share of the game's best score
    /// times the per-play cap, rounded down, then limited by what's left today.
    /// </summary>
    public static int GameRupees(string gameType, int score, int maxPerPlay, int leftToday)
    {
        if (maxPerPlay <= 0 || leftToday <= 0) return 0;
        var (points, best) = gameType switch
        {
            "bubble_pop" => (Math.Clamp(score / 3, 0, 15), 15),
            // Sock Match scores 0-100: a perfect game is the per-play cap.
            "sock_match" => (Math.Clamp(score / 10, 0, 10), 10),
            _ => (0, 1),
        };
        var rupees = (int)Math.Floor((decimal)maxPerPlay * points / best);
        return Math.Min(rupees, leftToday);
    }

    /// <summary>Whole rupees for a coin amount at the conversion rate.</summary>
    public static decimal CoinsToRupees(int coins, int rate) =>
        coins <= 0 || rate <= 0 ? 0m : Math.Floor((decimal)coins / rate);

    public static string ConversionMessage(string template, int coins, decimal rupees) =>
        template.Replace("{coins}", coins.ToString(CultureInfo.InvariantCulture))
            .Replace("{rupees}", rupees.ToString("0", CultureInfo.InvariantCulture));
}
