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
        if (await ExpireWelcomeIfDueAsync(userId))
            await _db.SaveChangesAsync();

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

        var rules = await GetRulesAsync();
        var (welcomeLeft, welcomeEnds) = await WelcomeLeftAsync(userId, balance.Value, rules);
        return Result<WalletDto>.Success(new WalletDto(balance.Value, dtos,
            welcomeLeft, welcomeLeft > 0 ? welcomeEnds : null,
            rules.MaxPercentPerOrder, rules.MaxRupeesPerOrder));
    }

    public async Task<Result<WalletDto>> ConvertCoinsAsync(Guid userId, int coins)
    {
        if (coins < MinCoinsToConvert)
            return Result<WalletDto>.Failure($"Convert at least {MinCoinsToConvert} coins.");

        var user = await _db.Users.FindAsync(userId);
        if (user == null) return Result<WalletDto>.NotFound("User not found");
        if (coins > user.CoinBalance)
            return Result<WalletDto>.Failure("You don't have that many coins.");

        // Same rate as the admin "convert all coins" run (coin_conversion_rate,
        // default 10 coins = ₹1), whole rupees only.
        var rules = await Rewards.RewardConfig.LoadAsync(_db);
        var rupees = Rewards.RewardConfig.CoinsToRupees(coins, rules.CoinConversionRate);
        if (rupees <= 0)
            return Result<WalletDto>.Failure("Not enough coins to convert.");
        // Only the coins that make whole rupees are taken.
        coins = (int)(rupees * rules.CoinConversionRate);

        user.CoinBalance -= coins;
        _db.CoinsLedgers.Add(new CoinsLedger
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Amount = -coins,
            Type = CoinsType.Redeemed,
            Description = $"Converted to Pezvo Cash · ₹{rupees:0}",
        });
        await AddTransactionAsync(userId, rupees, WalletTxnType.CoinsConverted,
            $"{coins} coins converted to Pezvo Cash");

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

        // Atomic in the database: two requests at the same moment can't both
        // read the old balance and overwrite each other (spending the same
        // Pezvo Cash twice). Spending can never take the balance below zero.
        if (_db.Entry(user).State == EntityState.Added)
        {
            // Not saved yet (e.g. a welcome credit at sign-up): nothing to race.
            user.WalletBalance += amount;
            AddTxn(userId, amount, type, description, orderId);
            return;
        }

        var rows = type == WalletTxnType.OrderPayment
            ? await _db.Users
                .Where(u => u.Id == userId && u.WalletBalance + amount >= 0)
                .ExecuteUpdateAsync(s => s.SetProperty(u => u.WalletBalance, u => u.WalletBalance + amount))
            : await _db.Users
                .Where(u => u.Id == userId)
                .ExecuteUpdateAsync(s => s.SetProperty(u => u.WalletBalance, u => u.WalletBalance + amount));
        if (rows == 0)
            throw new InvalidOperationException("Not enough Pezvo Cash for this payment. Please try again.");

        // Keep the tracked copy in step without marking it changed, so a later
        // SaveChanges never writes a stale balance back.
        var fresh = await _db.Users.Where(u => u.Id == userId).Select(u => u.WalletBalance).FirstAsync();
        var balance = _db.Entry(user).Property(u => u.WalletBalance);
        balance.CurrentValue = fresh;
        balance.OriginalValue = fresh;
        balance.IsModified = false;

        AddTxn(userId, amount, type, description, orderId);
    }

    private void AddTxn(Guid userId, decimal amount, WalletTxnType type, string description, Guid? orderId) =>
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

    public async Task ApplyToOrderAsync(Order order, decimal payableBeforeWallet)
    {
        var payable = Math.Max(payableBeforeWallet, 0m);
        var held = order.WalletDiscount;

        decimal target = 0m;
        await ExpireWelcomeIfDueAsync(order.UserId);
        // One offer per order (admin: wallet_coupon_exclusive, default on): an
        // order that carries a coupon, promo code or student discount doesn't
        // take Pezvo Cash.
        var hasOffer = order.CouponId != null || order.PromoCodeId != null || order.StudentDiscount > 0;
        var useWallet = order.WalletRequested && !(hasOffer && await WalletCouponExclusiveAsync());
        if (useWallet)
        {
            var user = await _db.Users.FindAsync(order.UserId);
            var available = (user?.WalletBalance ?? 0m) + held;
            target = Math.Max(0m, Math.Min(available, payable));
            // Per-order limit (admin): flat ₹75 by default
            // (wallet_max_rupees_per_order), optionally also a % of the items
            // total (wallet_max_percent_per_order, 0 = off).
            var cap = await MaxWalletForOrderAsync(order.SubTotal);
            if (cap.HasValue) target = Math.Min(target, cap.Value);
            target = Math.Floor(target);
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

    // ── Welcome money and per-order limit ──────────────────────────────────

    public async Task<WalletRules> GetRulesAsync()
    {
        var keys = new[] { "welcome_wallet_amount", "welcome_wallet_expiry_days",
            "wallet_max_percent_per_order", "wallet_max_rupees_per_order" };
        var cfg = await _db.AppConfigs
            .Where(c => c.IsActive && keys.Contains(c.Key))
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        decimal dec(string key, decimal fallback) =>
            cfg.TryGetValue(key, out var v)
            && decimal.TryParse(v, System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var d) && d >= 0
                ? d : fallback;
        return new WalletRules(
            WelcomeAmount: dec("welcome_wallet_amount", 300),
            WelcomeExpiryDays: (int)dec("welcome_wallet_expiry_days", 90),
            MaxPercentPerOrder: dec("wallet_max_percent_per_order", 0),
            MaxRupeesPerOrder: dec("wallet_max_rupees_per_order", 75));
    }

    public async Task<decimal?> MaxWalletForOrderAsync(decimal itemsTotal)
    {
        var rules = await GetRulesAsync();
        decimal? cap = null;
        if (rules.MaxPercentPerOrder > 0)
            cap = Math.Floor(Math.Max(itemsTotal, 0m) * rules.MaxPercentPerOrder / 100m);
        if (rules.MaxRupeesPerOrder > 0)
            cap = Math.Min(cap ?? decimal.MaxValue, rules.MaxRupeesPerOrder);
        return cap;
    }

    public async Task GrantWelcomeCreditAsync(Guid userId)
    {
        var rules = await GetRulesAsync();
        if (rules.WelcomeAmount <= 0) return;
        var already = await _db.WalletTransactions
            .AnyAsync(w => w.UserId == userId && w.Type == WalletTxnType.WelcomeBonus);
        if (already) return;

        var days = rules.WelcomeExpiryDays > 0 ? $" · use within {rules.WelcomeExpiryDays} days" : "";
        await AddTransactionAsync(userId, rules.WelcomeAmount, WalletTxnType.WelcomeBonus,
            $"Welcome money{days}");
        await _db.SaveChangesAsync();
        _logger.LogInformation("Welcome wallet ₹{Amount} credited to {UserId}", rules.WelcomeAmount, userId);
    }

    /// <summary>
    /// Welcome money not yet spent. Order payments are taken from the welcome
    /// money first (net of refunds), so it's what's left of it, capped by the
    /// balance. Zero once it has expired.
    /// </summary>
    private async Task<(decimal Left, DateTime? EndsAt)> WelcomeLeftAsync(Guid userId, decimal balance, WalletRules rules)
    {
        var welcome = await _db.WalletTransactions.AsNoTracking()
            .Where(w => w.UserId == userId && w.Type == WalletTxnType.WelcomeBonus)
            .OrderBy(w => w.CreatedAt)
            .Select(w => new { w.Amount, w.CreatedAt })
            .FirstOrDefaultAsync();
        if (welcome == null) return (0m, null);

        var expired = await _db.WalletTransactions
            .AnyAsync(w => w.UserId == userId && w.Type == WalletTxnType.WelcomeExpired);
        if (expired) return (0m, null);

        var netPaid = -await _db.WalletTransactions
            .Where(w => w.UserId == userId && w.CreatedAt >= welcome.CreatedAt
                && (w.Type == WalletTxnType.OrderPayment || w.Type == WalletTxnType.OrderPaymentReversal))
            .SumAsync(w => (decimal?)w.Amount) ?? 0m;

        var left = Math.Clamp(welcome.Amount - Math.Max(netPaid, 0m), 0m, Math.Max(balance, 0m));
        DateTime? ends = rules.WelcomeExpiryDays > 0 ? welcome.CreatedAt.AddDays(rules.WelcomeExpiryDays) : null;
        return (left, ends);
    }

    /// <summary>
    /// Takes back unspent welcome money once its days are up. Returns true when
    /// it wrote a ledger row (caller saves).
    /// </summary>
    private async Task<bool> ExpireWelcomeIfDueAsync(Guid userId)
    {
        var rules = await GetRulesAsync();
        if (rules.WelcomeExpiryDays <= 0) return false;
        var balance = await _db.Users.Where(u => u.Id == userId)
            .Select(u => (decimal?)u.WalletBalance).FirstOrDefaultAsync();
        if (balance is not > 0) return false;

        var (left, ends) = await WelcomeLeftAsync(userId, balance.Value, rules);
        if (left <= 0 || ends == null || ends > DateTime.UtcNow) return false;

        await AddTransactionAsync(userId, -left, WalletTxnType.WelcomeExpired, "Welcome money expired");
        _logger.LogInformation("Welcome wallet ₹{Left} expired for {UserId}", left, userId);
        return true;
    }
}
