namespace Pezvo.API.Application.DTOs.Rewards;

using Pezvo.API.Domain.Enums;

// ── Spin ─────────────────────────────────────────────────────────────────────

public record SpinResultDto(
    RewardType RewardType,
    decimal RewardValue,
    string? CouponCode,
    DateTime? CouponExpiresAt,
    string Message,
    // Min order of the won coupon, so the app shows the real rule (null = no coupon).
    decimal? CouponMinOrderAmount = null
);

public record SpinStatusDto(
    bool CanSpin,
    DateTime? LastSpinAt,
    DateTime? NextSpinAvailableAt
);

// ── Scratch Cards ────────────────────────────────────────────────────────────

// RewardType is serialised as its name (e.g. "WalletCredit"). RewardType and
// RewardValue stay null until the card is revealed so the prize can't be read
// off the list before scratching.
public record ScratchCardDto(
    Guid Id,
    Guid? OrderId,
    string? OrderNumber,
    string? RewardType,
    decimal? RewardValue,
    bool IsRevealed,
    string? CouponCode,
    DateTime CreatedAt,
    DateTime? RevealedAt
);

public record ScratchRevealDto(
    RewardType RewardType,
    decimal RewardValue,
    string? CouponCode,
    DateTime? CouponExpiresAt,
    string Message,
    // Min order of the won coupon, so the app shows the real rule (null = no coupon).
    decimal? CouponMinOrderAmount = null
);

// ── Streak ───────────────────────────────────────────────────────────────────

// TodayReward is now whole rupees (same as TodayRewardRupees).
// TotalCoinsEarned is legacy (coins from before rewards moved to rupees).
public record StreakDto(
    int CurrentStreak,
    int LongestStreak,
    int TotalCoinsEarned,
    bool CheckedInToday,
    int TodayReward,
    DateTime? LastCheckIn,
    int TodayRewardRupees = 0,
    decimal TotalRupeesEarned = 0,
    int[]? RewardsRupees = null
);

// CoinsEarned is always 0 now (legacy); RupeesEarned is what was credited.
public record CheckInResultDto(
    int CoinsEarned,
    int NewStreak,
    int TotalCoinsEarned,
    string Message,
    int RupeesEarned = 0,
    decimal TotalRupeesEarned = 0
);

// ── Coupons ──────────────────────────────────────────────────────────────────

// ── Loyalty stamp card: every Nth order free ───────────────────────────────

public record LoyaltyStampDto(string OrderNumber, decimal ItemsTotal, DateTime DeliveredAt, DateTime DropsOffAt);

public record LoyaltyCardDto(
    bool Enabled,
    int OrdersNeeded,
    decimal MinOrderAmount,
    int WindowDays,
    decimal RewardCap,
    int RewardValidDays,
    int Count,
    List<LoyaltyStampDto> Stamps,
    // Earned and not used yet: the free-order coupon.
    string? RewardCode,
    decimal? RewardValue,
    DateTime? RewardExpiresAt
);

public record CouponDto(
    Guid Id,
    string Code,
    RewardType Type,
    decimal Value,
    decimal MinOrderAmount,
    string Source,
    bool IsUsed,
    DateTime ExpiresAt,
    DateTime CreatedAt
);

// ── Games ──────────────────────────────────────────────────────────────────

// CoinsEarnedToday is always 0 now (legacy).
public record GameStatusDto(
    string GameType,
    int PlaysToday,
    int MaxPlaysPerDay,
    bool CanPlay,
    int CoinsEarnedToday,
    DateTime? NextAvailableAt,
    bool GamesEnabled = true,
    decimal RupeesEarnedToday = 0,
    decimal RupeesLeftToday = 0,
    int MaxRupeesPerPlay = 0,
    int MaxRupeesPerDay = 0
);

// CoinsAwarded is always 0 now (legacy); NewCoinBalance is the leftover coin balance.
public record GamePlayResultDto(
    int CoinsAwarded,
    int NewCoinBalance,
    int PlaysToday,
    int MaxPlaysPerDay,
    bool CanPlayAgain,
    string Message,
    decimal RupeesAwarded = 0,
    decimal NewWalletBalance = 0,
    decimal RupeesEarnedToday = 0,
    decimal RupeesLeftToday = 0
);

public record GameScoreRequest(int Score);

// ── Combined Rewards Hub ─────────────────────────────────────────────────────

public record RewardsHubDto(
    SpinStatusDto Spin,
    StreakDto Streak,
    int UnrevealedScratchCards,
    int ActiveCoupons
);
