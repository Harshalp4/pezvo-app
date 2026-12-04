namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Rewards-only wallet. Credits come from scratch wins, coin conversion and
/// order refunds; debits only from paying for orders. Every balance change goes
/// through <see cref="AddTransactionAsync"/> so User.WalletBalance always equals
/// the ledger sum.
/// </summary>
public class WalletService : IWalletService
{
    public const int MinCoinsToConvert = 100;
    private const int MaxTransactions = 50;

    private readonly AppDbContext _db;
    private readonly ILogger<WalletService> _logger;

    public WalletService(AppDbContext db, ILogger<WalletService> logger)
    {
        _db = db;
        _logger = logger;
    }

    public async Task<Result<WalletDto>> GetWalletAsync(Guid userId)
    {
        var balance = await _db.Users
            .Where(u => u.Id == userId)
            .Select(u => (decimal?)u.WalletBalance)
            .FirstOrDefaultAsync();
        if (balance == null) return Result<WalletDto>.NotFound("User not found");

        var txns = await _db.WalletTransactions
            .AsNoTracking()
            .Where(w => w.UserId == userId)
            .OrderByDescending(w => w.CreatedAt)
            .Take(MaxTransactions)
            .Select(w => new
            {
                w.Id, w.Amount, w.Type, w.Description, w.OrderId,
                OrderNumber = w.Order != null ? w.Order.OrderNumber : null,
                w.CreatedAt,
            })
            .ToListAsync();

        var dtos = txns.Select(w => new WalletTransactionDto(
            w.Id, w.Amount, w.Type.ToString(), w.Description, w.OrderId, w.OrderNumber, w.CreatedAt)).ToList();

        return Result<WalletDto>.Success(new WalletDto(balance.Value, dtos));
    }

    public async Task<Result<WalletDto>> ConvertCoinsAsync(Guid userId, int coins)
    {
        if (coins < MinCoinsToConvert)
            return Result<WalletDto>.Failure($"Convert at least {MinCoinsToConvert} coins.");

        var user = await _db.Users.FindAsync(userId);
        if (user == null) return Result<WalletDto>.NotFound("User not found");
        if (coins > user.CoinBalance)
            return Result<WalletDto>.Failure("You don't have that many coins.");

        // Same rate the app shows and checkout uses: coins_per_rupee
        // (default 10 coins = ₹1, i.e. ₹0.1 per coin).
        var cprRaw = await _db.AppConfigs
            .Where(c => c.Key == "coins_per_rupee" && c.IsActive)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        var coinsPerRupee = int.TryParse(cprRaw, out var cpr) && cpr > 0 ? cpr : 10;
        var rupees = Math.Round((decimal)coins / coinsPerRupee, 2, MidpointRounding.ToZero);
        if (rupees <= 0)
            return Result<WalletDto>.Failure("Not enough coins to convert.");

        user.CoinBalance -= coins;
        _db.CoinsLedgers.Add(new CoinsLedger
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Amount = -coins,
            Type = CoinsType.Redeemed,
            Description = $"Converted to wallet · ₹{rupees:0.##}",
        });
        await AddTransactionAsync(userId, rupees, WalletTxnType.CoinsConverted,
            $"Converted {coins} coins");

        await _db.SaveChangesAsync();
        return await GetWalletAsync(userId);
    }

    public const string GiftCardsDisabledMessage = "Gift cards aren't available right now.";
    public const string GiftCardInvalidMessage = "This gift card code isn't valid or was already used.";

    public async Task<Result<RedeemGiftCardResultDto>> RedeemGiftCardAsync(Guid userId, string? code)
    {
        var enabled = await _db.AppConfigs
            .Where(c => c.Key == "gift_cards_enabled" && c.IsActive)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        if (!string.Equals(enabled?.Trim(), "true", StringComparison.OrdinalIgnoreCase))
            return Result<RedeemGiftCardResultDto>.Failure(GiftCardsDisabledMessage);

        var normalized = GiftCardCodes.Normalize(code);
        if (normalized == null)
            return Result<RedeemGiftCardResultDto>.Failure(GiftCardInvalidMessage);

        var now = DateTime.UtcNow;
        var card = await _db.GiftCards.AsNoTracking()
            .Where(g => g.Code == normalized)
            .Select(g => new { g.Id, g.Amount })
            .FirstOrDefaultAsync();
        if (card == null)
            return Result<RedeemGiftCardResultDto>.Failure(GiftCardInvalidMessage);

        await using var tx = await _db.Database.BeginTransactionAsync();

        // Conditional claim: only one request can flip an unredeemed, active,
        // unexpired card to redeemed, so a double tap can never credit twice.
        var claimed = await _db.GiftCards
            .Where(g => g.Id == card.Id && g.IsActive && g.RedeemedByUserId == null && g.RedeemedAt == null
                && (g.ExpiresAt == null || g.ExpiresAt > now))
            .ExecuteUpdateAsync(u => u
                .SetProperty(g => g.RedeemedByUserId, userId)
                .SetProperty(g => g.RedeemedAt, now));
        if (claimed == 0)
            return Result<RedeemGiftCardResultDto>.Failure(GiftCardInvalidMessage);

        await AddTransactionAsync(userId, card.Amount, WalletTxnType.GiftCard, $"Gift card {normalized}");
        await _db.SaveChangesAsync();
        await tx.CommitAsync();

        var balance = await _db.Users.Where(u => u.Id == userId).Select(u => u.WalletBalance).FirstAsync();
        _logger.LogInformation("Gift card {Code} redeemed by {UserId} for ₹{Amount}", normalized, userId, card.Amount);
        return Result<RedeemGiftCardResultDto>.Success(new RedeemGiftCardResultDto(card.Amount, balance));
    }

    public async Task AddTransactionAsync(Guid userId, decimal amount, WalletTxnType type, string description, Guid? orderId = null)
    {
        if (amount == 0) return;
        var user = await _db.Users.FindAsync(userId)
            ?? throw new InvalidOperationException($"User {userId} not found for wallet transaction");

        user.WalletBalance += amount;
        _db.WalletTransactions.Add(new WalletTransaction
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Amount = amount,
            Type = type,
            Description = description.Length > 200 ? description[..200] : description,
            OrderId = orderId,
            CreatedAt = DateTime.UtcNow,
        });
    }

    public async Task ApplyToOrderAsync(Order order, decimal payableBeforeWallet)
    {
        var payable = Math.Max(payableBeforeWallet, 0m);
        var held = order.WalletDiscount;

        decimal target = 0m;
        // Coupon OR wallet (admin: wallet_coupon_exclusive, default on): an
        // order that carries a coupon or promo code doesn't take wallet money.
        var hasCode = order.CouponId != null || order.PromoCodeId != null;
        var useWallet = order.WalletRequested && !(hasCode && await WalletCouponExclusiveAsync());
        if (useWallet)
        {
            var user = await _db.Users.FindAsync(order.UserId);
            var available = (user?.WalletBalance ?? 0m) + held;
            target = Math.Max(0m, Math.Min(available, payable));
            target = Math.Round(target, 2, MidpointRounding.ToZero);
        }

        var delta = target - held;
        if (delta > 0)
        {
            await AddTransactionAsync(order.UserId, -delta, WalletTxnType.OrderPayment,
                $"Paid for order {order.OrderNumber}", order.Id);
        }
        else if (delta < 0)
        {
            await AddTransactionAsync(order.UserId, -delta, WalletTxnType.OrderPaymentReversal,
                $"Wallet adjusted · order {order.OrderNumber}", order.Id);
        }

        order.WalletDiscount = target;
        order.TotalAmount = Math.Max(payable - target, 0m);

        if (delta != 0)
            _logger.LogInformation("Order {OrderNumber}: wallet applied ₹{Target} (delta ₹{Delta})",
                order.OrderNumber, target, delta);
    }

    /// <summary>True unless admin turned off "coupon or wallet" (missing key = on).</summary>
    public async Task<bool> WalletCouponExclusiveAsync()
    {
        var v = await _db.AppConfigs
            .Where(c => c.Key == "wallet_coupon_exclusive" && c.IsActive)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        return !string.Equals(v?.Trim(), "false", StringComparison.OrdinalIgnoreCase);
    }

    public async Task RefundOrderAsync(Order order)
    {
        if (order.WalletDiscount <= 0) return;
        var refund = order.WalletDiscount;
        await AddTransactionAsync(order.UserId, refund, WalletTxnType.OrderPaymentReversal,
            $"Refund for cancelled order {order.OrderNumber}", order.Id);
        order.WalletDiscount = 0m;
        order.TotalAmount += refund;
    }
}
