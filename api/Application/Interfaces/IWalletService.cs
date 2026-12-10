namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public interface IWalletService
{
    Task<Result<WalletDto>> GetWalletAsync(Guid userId);
    Task<Result<WalletDto>> ConvertCoinsAsync(Guid userId, int coins);

    /// <summary>
    /// Redeems a single-use gift card into the user's wallet. Saves its own changes.
    /// </summary>
    Task<Result<RedeemGiftCardResultDto>> RedeemGiftCardAsync(Guid userId, string? code);

    /// <summary>
    /// Adds a wallet ledger row and moves User.WalletBalance by the same amount.
    /// Does NOT call SaveChanges — the caller saves it with its own changes.
    /// </summary>
    Task AddTransactionAsync(Guid userId, decimal amount, WalletTxnType type, string description, Guid? orderId = null);

    /// <summary>
    /// Applies the wallet LAST to an order's bill. <paramref name="payableBeforeWallet"/>
    /// is the total after every other discount/charge. Sets order.WalletDiscount
    /// and order.TotalAmount, writing only the delta to the ledger, so calling it
    /// again on recomputation is idempotent. Does NOT call SaveChanges.
    /// </summary>
    Task ApplyToOrderAsync(Order order, decimal payableBeforeWallet);

    /// <summary>
    /// Returns whatever the order holds from the wallet (cancel path) and zeroes
    /// it. Does NOT call SaveChanges.
    /// </summary>
    Task RefundOrderAsync(Order order);

    /// <summary>
    /// Credits the one-time welcome money (AppConfig welcome_wallet_amount) to a
    /// new customer. Safe to call twice. Saves its own changes.
    /// </summary>
    Task GrantWelcomeCreditAsync(Guid userId);

    /// <summary>
    /// Most wallet money one order may use for an items total of
    /// <paramref name="itemsTotal"/> (wallet_max_percent_per_order and
    /// wallet_max_rupees_per_order). Null = no limit.
    /// </summary>
    Task<decimal?> MaxWalletForOrderAsync(decimal itemsTotal);

    /// <summary>Welcome money and per-order limits as currently configured.</summary>
    Task<WalletRules> GetRulesAsync();
}
