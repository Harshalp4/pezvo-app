namespace Pezvo.API.Domain.Enums;

public enum RewardType
{
    PercentDiscount = 0,
    FlatDiscount = 1,
    FreeDelivery = 2,
    // Legacy: no longer offered. Unscratched cards pay Pezvo Cash when revealed.
    BonusCoins = 3,
    BetterLuck = 4,
    // Credits the rewards wallet (₹). Append-only — existing values are persisted.
    WalletCredit = 5
}
