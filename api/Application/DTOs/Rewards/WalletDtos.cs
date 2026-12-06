namespace Pezvo.API.Application.DTOs.Rewards;

// ── Wallet (rewards-only, no top-ups) ───────────────────────────────────────

public record WalletTransactionDto(
    Guid Id,
    decimal Amount,
    string Type,
    string Description,
    Guid? OrderId,
    string? OrderNumber,
    DateTime CreatedAt
);

public record WalletDto(
    decimal Balance,
    List<WalletTransactionDto> Transactions,
    // Welcome money still unspent, and when it lapses (null = none left).
    decimal WelcomeRemaining = 0,
    DateTime? WelcomeExpiresAt = null,
    // Most wallet money one order can use: % of the items total, and a ₹ cap
    // (0 = no limit).
    decimal MaxPercentPerOrder = 0,
    decimal MaxRupeesPerOrder = 0
);

/// <summary>Admin-editable wallet rules (AppConfig). 0 turns a rule off.</summary>
public record WalletRules(
    decimal WelcomeAmount,
    int WelcomeExpiryDays,
    decimal MaxPercentPerOrder,
    decimal MaxRupeesPerOrder);

public record ConvertCoinsRequest(int Coins);

// ── Wardrobe passport ───────────────────────────────────────────────────────

public record PassportStampDto(Guid ServiceId, string ServiceName, bool Earned);

public record PassportDto(
    int Required,
    int EarnedCount,
    List<PassportStampDto> Stamps,
    bool RewardIssued,
    string? RewardCouponCode
);

// ── Home-screen rewards summary ─────────────────────────────────────────────

public record RewardsSummaryDto(
    decimal WalletBalance,
    int CoinBalance,
    decimal SavedTotal,
    int DeliveredOrders,
    int PassportEarned,
    int PassportRequired,
    int UnrevealedScratchCards
);

// ── Gift cards ──────────────────────────────────────────────────────────────

public record RedeemGiftCardRequest(string? Code);

public record RedeemGiftCardResultDto(decimal Amount, decimal WalletBalance);
