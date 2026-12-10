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

public record StreakDto(
    int CurrentStreak,
    int LongestStreak,
    int TotalCoinsEarned,
    bool CheckedInToday,
    int TodayReward,
    DateTime? LastCheckIn
);

public record CheckInResultDto(
    int CoinsEarned,
    int NewStreak,
    int TotalCoinsEarned,
    string Message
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

public record GameStatusDto(
    string GameType,
    int PlaysToday,
    int MaxPlaysPerDay,
    bool CanPlay,
    int CoinsEarnedToday,
    DateTime? NextAvailableAt
);

public record GamePlayResultDto(
    int CoinsAwarded,
    int NewCoinBalance,
    int PlaysToday,
    int MaxPlaysPerDay,
    bool CanPlayAgain,
    string Message
);

public record GameScoreRequest(int Score);

// ── Combined Rewards Hub ─────────────────────────────────────────────────────

public record RewardsHubDto(
    SpinStatusDto Spin,
    StreakDto Streak,
    int UnrevealedScratchCards,
    int ActiveCoupons
);
