namespace Pezvo.API.Domain.Enums;

// Append-only: values are persisted as ints.
public enum WalletTxnType
{
    ScratchWin = 0,
    Referral = 1,
    Refund = 2,
    CoinsConverted = 3,
    OrderPayment = 4,
    OrderPaymentReversal = 5,
    AdminAdjustment = 6,
    GiftCard = 7,
    WelcomeBonus = 8,
    WelcomeExpired = 9,
    Cashback = 10,
    GoldenHour = 11,
    Streak = 12,
    Game = 13
}
