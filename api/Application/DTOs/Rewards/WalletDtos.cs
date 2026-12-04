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
    List<WalletTransactionDto> Transactions
);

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
