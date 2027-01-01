namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.Rewards;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public class RewardsService : IRewardsService
{
    private readonly AppDbContext _db;
    private readonly IWalletService _wallet;
    private readonly ILogger<RewardsService> _logger;
    private readonly IReferralService _referrals;
    private static readonly Random _rng = new();

    // Wardrobe passport: distinct services delivered needed for the reward.
    public const int PassportRequired = 5;
    private const string PassportCouponSource = "passport";
    private const decimal PassportCouponValue = 300m;

    // Loyalty stamp card: the Nth qualifying order within the window earns a
    // free order (a personal flat coupon, capped). Admin-editable AppConfig.
    public const string LoyaltyCouponSource = "loyalty";
    private readonly record struct LoyaltyRules(
        bool Enabled, int Needed, decimal MinOrder, int WindowDays, decimal RewardCap, int ValidDays);

    // Spin wheel reward table (weighted)
    // ~28% win rate = ~2 real rewards per 7 daily spins
    // ~72% "Better Luck" across 3 segments
    private static readonly (RewardType type, decimal value, int weight, string msg)[] _spinRewards =
    [
        (RewardType.PercentDiscount, 10,  10, "You won 10% OFF!"),
        (RewardType.BetterLuck,       0,  24, "Better luck next time!"),
        (RewardType.PercentDiscount, 15,   8, "You won 15% OFF!"),
        (RewardType.PercentDiscount,  5,   7, "You won 5% OFF!"),
        (RewardType.BetterLuck,       0,  24, "Better luck next time!"),
        (RewardType.PercentDiscount, 25,   4, "You won 25% OFF!"),
        (RewardType.PercentDiscount, 20,   5, "You won 20% OFF!"),
        (RewardType.BetterLuck,       0,  18, "Better luck next time!"),
    ];


    public RewardsService(AppDbContext db, IWalletService wallet, ILogger<RewardsService> logger, IReferralService referrals)
    {
        _referrals = referrals;
        _db = db;
        _wallet = wallet;
        _logger = logger;
    }

    /// <summary>
    /// Opens a transaction holding a per-customer Postgres advisory lock
    /// (released on commit/rollback). Checks done after it see every earlier
    /// reward write for this customer.
    /// </summary>
    private async Task<Microsoft.EntityFrameworkCore.Storage.IDbContextTransaction> LockUserAsync(Guid userId)
    {
        var tx = await _db.Database.BeginTransactionAsync();
        var key = BitConverter.ToInt64(userId.ToByteArray(), 0);
        await _db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock({key})");
        return tx;
    }

    // ── Spin ─────────────────────────────────────────────────────────────────

    public async Task<Result<SpinStatusDto>> GetSpinStatusAsync(Guid userId)
    {
        var todayUtc = DateTime.UtcNow.Date;
        var lastSpin = await _db.SpinRewards
            .Where(s => s.UserId == userId)
            .OrderByDescending(s => s.SpunAt)
            .FirstOrDefaultAsync();

        var canSpin = lastSpin == null || lastSpin.SpunAt.Date < todayUtc;
        var nextAvailable = canSpin ? (DateTime?)null : todayUtc.AddDays(1);

        return Result<SpinStatusDto>.Success(new SpinStatusDto(
            canSpin, lastSpin?.SpunAt, nextAvailable));
    }

    public async Task<Result<SpinResultDto>> SpinAsync(Guid userId)
    {
        // One reward action per customer at a time, so parallel requests
        // can't pass the once-a-day / daily-cap checks together.
        await using var tx = await LockUserAsync(userId);
        var todayUtc = DateTime.UtcNow.Date;
        var alreadySpun = await _db.SpinRewards
            .AnyAsync(s => s.UserId == userId && s.SpunAt >= todayUtc);
        if (alreadySpun)
            return Result<SpinResultDto>.Failure("You already spun today! Come back tomorrow.");

        // Weighted random selection
        var totalWeight = _spinRewards.Sum(r => r.weight);
        var roll = _rng.Next(totalWeight);
        var cumulative = 0;
        var reward = _spinRewards[0];
        foreach (var r in _spinRewards)
        {
            cumulative += r.weight;
            if (roll < cumulative) { reward = r; break; }
        }

        // Create coupon, or nothing for BetterLuck (the wheel has no coin prizes).
        Coupon? coupon = null;
        if (reward.type == RewardType.BetterLuck)
        {
            // No reward — just record the spin
        }
        else
        {
            coupon = new Coupon
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                Code = GenerateCouponCode("SPIN"),
                Type = reward.type,
                Value = reward.value,
                MinOrderAmount = reward.type == RewardType.FreeDelivery ? 0 : 199,
                Source = "spin",
                ExpiresAt = DateTime.UtcNow.AddDays(15),
            };
            _db.Coupons.Add(coupon);
        }

        _db.SpinRewards.Add(new SpinReward
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            RewardType = reward.type,
            RewardValue = reward.value,
            CouponId = coupon?.Id,
        });

        await _db.SaveChangesAsync();
        await tx.CommitAsync();

        return Result<SpinResultDto>.Success(new SpinResultDto(
            reward.type, reward.value, coupon?.Code, coupon?.ExpiresAt, reward.msg, coupon?.MinOrderAmount));
    }

    // ── Scratch Cards ────────────────────────────────────────────────────────

    public async Task<Result<List<ScratchCardDto>>> GetScratchCardsAsync(Guid userId)
    {
        var cards = await _db.ScratchCards
            .Where(s => s.UserId == userId)
            .OrderByDescending(s => s.CreatedAt)
            .Take(20)
            .Select(s => new
            {
                s.Id,
                s.OrderId,
                OrderNumber = s.Order != null ? s.Order.OrderNumber : null,
                s.RewardType,
                s.RewardValue,
                s.IsRevealed,
                CouponCode = s.IsRevealed && s.Coupon != null ? s.Coupon.Code : null,
                s.CreatedAt,
                s.RevealedAt,
            })
            .ToListAsync();

        var dtos = cards.Select(s => new ScratchCardDto(
            s.Id,
            s.OrderId,
            s.OrderNumber,
            s.IsRevealed ? s.RewardType.ToString() : null,
            s.IsRevealed ? s.RewardValue : null,
            s.IsRevealed,
            s.CouponCode,
            s.CreatedAt,
            s.RevealedAt
        )).ToList();

        return Result<List<ScratchCardDto>>.Success(dtos);
    }

    public async Task<Result<ScratchRevealDto>> RevealScratchCardAsync(Guid userId, Guid cardId)
    {
        // One reward action per customer at a time, so parallel requests
        // can't pass the once-a-day / daily-cap checks together.
        await using var tx = await LockUserAsync(userId);
        var card = await _db.ScratchCards
            .FirstOrDefaultAsync(s => s.Id == cardId && s.UserId == userId);

        if (card == null)
            return Result<ScratchRevealDto>.NotFound("Scratch card not found");
        if (card.IsRevealed)
            return Result<ScratchRevealDto>.Failure("This card has already been revealed");

        card.IsRevealed = true;
        card.RevealedAt = DateTime.UtcNow;

        // Create coupon / credit Pezvo Cash / or nothing for BetterLuck
        Coupon? coupon = null;
        string message;

        if (card.RewardType == RewardType.BetterLuck)
        {
            message = "Better luck next time!";
        }
        else if (card.RewardType == RewardType.BonusCoins)
        {
            // Legacy coin prize (cards dealt before rewards moved to rupees):
            // pays Pezvo Cash at the conversion rate, rounded down.
            var rules = await RewardConfig.LoadAsync(_db);
            var rupees = RewardConfig.CoinsToRupees((int)card.RewardValue, rules.CoinConversionRate);
            card.RewardType = rupees > 0 ? RewardType.WalletCredit : RewardType.BetterLuck;
            card.RewardValue = rupees;
            if (rupees > 0)
            {
                var orderNumber = card.OrderId.HasValue
                    ? await _db.Orders.Where(o => o.Id == card.OrderId).Select(o => o.OrderNumber).FirstOrDefaultAsync()
                    : null;
                await _wallet.AddTransactionAsync(userId, rupees, WalletTxnType.ScratchWin,
                    orderNumber != null ? $"Scratch card win · {orderNumber}" : "Scratch card win",
                    card.OrderId);
                message = $"₹{rupees:0} added to your Pezvo Cash";
            }
            else message = "Better luck next time!";
        }
        else if (card.RewardType == RewardType.WalletCredit)
        {
            var orderNumber = card.OrderId.HasValue
                ? await _db.Orders.Where(o => o.Id == card.OrderId).Select(o => o.OrderNumber).FirstOrDefaultAsync()
                : null;
            await _wallet.AddTransactionAsync(userId, card.RewardValue, WalletTxnType.ScratchWin,
                orderNumber != null ? $"Scratch card win · {orderNumber}" : "Scratch card win",
                card.OrderId);
            message = $"₹{card.RewardValue:0.##} added to your Pezvo Cash";
        }
        else
        {
            coupon = new Coupon
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                Code = GenerateCouponCode("SCRATCH"),
                Type = card.RewardType,
                Value = card.RewardValue,
                MinOrderAmount = 199,
                Source = "scratch",
                ExpiresAt = DateTime.UtcNow.AddDays(15),
            };
            _db.Coupons.Add(coupon);
            card.CouponId = coupon.Id;
            message = card.RewardType == RewardType.PercentDiscount
                ? $"You won {(int)card.RewardValue}% OFF!"
                : $"You won Rs.{card.RewardValue} OFF!";
        }

        await _db.SaveChangesAsync();
        await tx.CommitAsync();

        return Result<ScratchRevealDto>.Success(new ScratchRevealDto(
            card.RewardType, card.RewardValue, coupon?.Code, coupon?.ExpiresAt, message, coupon?.MinOrderAmount));
    }

    public async Task CreateScratchCardForOrderAsync(Guid userId, Guid orderId)
    {
        // Exactly one card per order.
        if (await _db.ScratchCards.AnyAsync(s => s.OrderId == orderId))
            return;

        // Pre-determine the reward (hidden until revealed). Prize table is
        // admin-editable (scratch_prizes); coin prizes are never dealt.
        var rewards = (await RewardConfig.LoadAsync(_db)).ScratchPrizes;
        var totalWeight = rewards.Sum(r => r.Weight);
        var roll = _rng.Next(totalWeight);
        var cumulative = 0;
        var reward = rewards[0];
        foreach (var r in rewards)
        {
            cumulative += r.Weight;
            if (roll < cumulative) { reward = r; break; }
        }

        _db.ScratchCards.Add(new ScratchCard
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            OrderId = orderId,
            RewardType = reward.Type,
            RewardValue = reward.Value,
        });

        await _db.SaveChangesAsync();
    }

    // ── Delivery side-effects ────────────────────────────────────────────────

    public async Task OnOrderDeliveredAsync(Guid orderId)
    {
        Order? order;
        try
        {
            order = await _db.Orders.FirstOrDefaultAsync(o => o.Id == orderId);
            if (order == null || order.Status != OrderStatus.Delivered) return;
            // Test orders: no scratch card, golden-hour coins, loyalty stamp,
            // referral reward or passport stamp.
            if (order.IsTest)
            {
                _logger.LogInformation("Delivery rewards skipped for test order {OrderNumber}", order.OrderNumber);
                return;
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Delivery rewards: failed to load order {OrderId}", orderId);
            return;
        }

        // 1. Scratch card
        try
        {
            await CreateScratchCardForOrderAsync(order.UserId, order.Id);
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: scratch card failed for order {OrderNumber}", order.OrderNumber);
        }

        RewardRules? rules = null;
        try { rules = await RewardConfig.LoadAsync(_db); }
        catch (Exception ex) { _logger.LogError(ex, "Delivery rewards: could not read reward settings"); }

        // 2. Cashback in Pezvo Cash (once per order)
        try
        {
            if (rules != null) await CreditCashbackAsync(order, rules);
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: cashback failed for order {OrderNumber}", order.OrderNumber);
        }

        // 3. Golden-hour bonus in Pezvo Cash (once per order)
        try
        {
            if (rules != null && order.IsGoldenHour && !order.GoldenHourAwarded)
            {
                // Orders booked before rewards moved to rupees carry coins.
                var rupees = order.GoldenHourRupees > 0
                    ? Math.Floor(order.GoldenHourRupees)
                    : RewardConfig.CoinsToRupees(order.GoldenHourCoins, rules.CoinConversionRate);
                if (rupees > 0)
                {
                    await _wallet.AddTransactionAsync(order.UserId, rupees, WalletTxnType.GoldenHour,
                        $"Golden hour bonus · {order.OrderNumber}", order.Id);
                    order.GoldenHourAwarded = true;
                    await _db.SaveChangesAsync();
                }
            }
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: golden-hour bonus failed for order {OrderNumber}", order.OrderNumber);
        }

        // 3. Loyalty stamp card: every Nth order free
        try
        {
            await IssueFreeOrderIfEarnedAsync(order.UserId);
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: loyalty card failed for order {OrderNumber}", order.OrderNumber);
        }

        // 4. Refer & earn: a delivered order of at least referral_min_order_rupees
        //    releases the referrer's held reward (or sends it for an admin check,
        //    referral_requires_review). Only Pending referrals move, so this runs
        //    at most once per friend.
        try
        {
            await _referrals.RewardReferralAsync(order.UserId, order.Id);
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: referral reward failed for order {OrderNumber}", order.OrderNumber);
        }

        // 4. Wardrobe passport reward coupon (once per user)
        try
        {
            await IssuePassportRewardIfEarnedAsync(order.UserId);
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: passport check failed for order {OrderNumber}", order.OrderNumber);
        }
    }

    /// <summary>
    /// cashback_percent of what the customer paid (TotalAmount, after every
    /// discount and Pezvo Cash), times the care level's cashback multiplier,
    /// rounded down to whole rupees. Credited once per order.
    /// </summary>
    private async Task CreditCashbackAsync(Order order, RewardRules rules)
    {
        if (order.IsTest || order.Status != OrderStatus.Delivered || rules.CashbackPercent <= 0) return;
        if (order.CashbackAmount > 0) return;
        if (await _db.WalletTransactions.AnyAsync(w => w.OrderId == order.Id && w.Type == WalletTxnType.Cashback)) return;

        var lines = await _db.OrderItems.AsNoTracking()
            .Where(i => i.OrderId == order.Id)
            .Select(i => new { i.Subtotal, i.CoinMultiplier })
            .ToListAsync();
        var multiplier = CareLevels.CareLevelPricing.OrderCoinMultiplier(
            lines.Select(l => (l.Subtotal, l.CoinMultiplier)), order.CareCoinMultiplier);
        var cashback = RewardConfig.Cashback(order.TotalAmount, rules.CashbackPercent, multiplier);
        if (cashback <= 0) return;

        await _wallet.AddTransactionAsync(order.UserId, cashback, WalletTxnType.Cashback,
            $"{rules.CashbackPercent:0.##}% cashback · {order.OrderNumber}", order.Id);
        order.CashbackAmount = cashback;
        await _db.SaveChangesAsync();
        _logger.LogInformation("Cashback ₹{Amount} for order {OrderNumber}", cashback, order.OrderNumber);
    }

    // A failed SaveChanges leaves its entities tracked; drop them so the next
    // side-effect (or the caller) doesn't retry the broken write.
    private void DiscardPendingChanges()
    {
        foreach (var entry in _db.ChangeTracker.Entries()
                     .Where(e => e.State is EntityState.Added or EntityState.Modified or EntityState.Deleted)
                     .ToList())
        {
            entry.State = EntityState.Detached;
        }
    }

    private async Task IssuePassportRewardIfEarnedAsync(Guid userId)
    {
        var earned = await GetEarnedPassportServiceIdsAsync(userId);
        if (earned.Count < PassportRequired) return;

        var alreadyIssued = await _db.Coupons.AnyAsync(c => c.UserId == userId && c.Source == PassportCouponSource);
        if (alreadyIssued) return;

        var coupon = new Coupon
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Code = GenerateCouponCode("PASSPORT-"),
            Type = RewardType.FlatDiscount,
            Value = PassportCouponValue,
            MinOrderAmount = 0,
            Source = PassportCouponSource,
            ExpiresAt = DateTime.UtcNow.AddDays(60),
        };
        _db.Coupons.Add(coupon);
        await _db.SaveChangesAsync();
        _logger.LogInformation("Wardrobe passport completed for user {UserId}: coupon {Code}", userId, coupon.Code);
    }

    // ── Wardrobe passport ────────────────────────────────────────────────────

    // Stamps count only ACTIVE services (the same list the passport shows).
    private async Task<HashSet<Guid>> GetEarnedPassportServiceIdsAsync(Guid userId)
    {
        var ids = await _db.OrderItems
            .Where(i => i.Order.UserId == userId && i.Order.Status == OrderStatus.Delivered && !i.Order.IsTest)
            .Select(i => i.ServiceId)
            .Distinct()
            .Where(id => _db.Services.Any(s => s.Id == id && s.IsActive))
            .ToListAsync();
        return ids.ToHashSet();
    }

    public async Task<Result<PassportDto>> GetPassportAsync(Guid userId)
    {
        var services = await _db.Services
            .AsNoTracking()
            .Where(s => s.IsActive)
            .OrderBy(s => s.SortOrder)
            .ThenBy(s => s.Name)
            .Select(s => new { s.Id, s.Name })
            .ToListAsync();
        var earned = await GetEarnedPassportServiceIdsAsync(userId);

        var coupon = await _db.Coupons
            .AsNoTracking()
            .Where(c => c.UserId == userId && c.Source == PassportCouponSource)
            .OrderBy(c => c.CreatedAt)
            .Select(c => c.Code)
            .FirstOrDefaultAsync();

        var stamps = services
            .Select(s => new PassportStampDto(s.Id, s.Name, earned.Contains(s.Id)))
            .ToList();

        return Result<PassportDto>.Success(new PassportDto(
            PassportRequired,
            stamps.Count(s => s.Earned),
            stamps,
            coupon != null,
            coupon));
    }

    // ── Loyalty stamp card ───────────────────────────────────────────────────

    private async Task<LoyaltyRules> GetLoyaltyRulesAsync()
    {
        var cfg = await _db.AppConfigs
            .Where(c => c.IsActive && c.Key.StartsWith("loyalty_"))
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        decimal dec(string key, decimal fallback) =>
            cfg.TryGetValue(key, out var v)
            && decimal.TryParse(v, System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var d) && d >= 0
                ? d : fallback;
        var enabled = !cfg.TryGetValue("loyalty_free_order_enabled", out var e)
            || !string.Equals(e?.Trim(), "false", StringComparison.OrdinalIgnoreCase);
        return new LoyaltyRules(
            enabled,
            Needed: Math.Max(1, (int)dec("loyalty_orders_needed", 5)),
            MinOrder: dec("loyalty_min_order_amount", 300),
            WindowDays: Math.Max(1, (int)dec("loyalty_window_days", 60)),
            RewardCap: dec("loyalty_reward_cap", 300),
            ValidDays: Math.Max(1, (int)dec("loyalty_reward_valid_days", 30)));
    }

    /// <summary>
    /// Stamps on the current card: delivered orders with an items total of at
    /// least the minimum, delivered within the window and after the last free
    /// order was earned. The free order itself never stamps.
    /// </summary>
    private async Task<List<LoyaltyStampDto>> GetLoyaltyStampsAsync(Guid userId, LoyaltyRules r)
    {
        var since = DateTime.UtcNow.AddDays(-r.WindowDays);
        var loyaltyCoupons = _db.Coupons.Where(c => c.UserId == userId && c.Source == LoyaltyCouponSource);
        var lastReward = await loyaltyCoupons.MaxAsync(c => (DateTime?)c.CreatedAt);
        if (lastReward.HasValue && lastReward.Value > since) since = lastReward.Value;
        var loyaltyIds = loyaltyCoupons.Select(c => c.Id);

        var rows = await _db.Orders.AsNoTracking()
            .Where(o => o.UserId == userId && o.Status == OrderStatus.Delivered && !o.IsTest
                && o.DeliveredAt != null && o.DeliveredAt > since
                && o.SubTotal >= r.MinOrder
                && (o.CouponId == null || !loyaltyIds.Contains(o.CouponId.Value)))
            .OrderBy(o => o.DeliveredAt)
            .Select(o => new { o.OrderNumber, o.SubTotal, DeliveredAt = o.DeliveredAt!.Value })
            .ToListAsync();
        return rows.Select(o => new LoyaltyStampDto(
            o.OrderNumber, o.SubTotal, o.DeliveredAt, o.DeliveredAt.AddDays(r.WindowDays))).ToList();
    }

    private async Task IssueFreeOrderIfEarnedAsync(Guid userId)
    {
        var rules = await GetLoyaltyRulesAsync();
        if (!rules.Enabled || rules.RewardCap <= 0) return;
        var stamps = await GetLoyaltyStampsAsync(userId, rules);
        if (stamps.Count < rules.Needed) return;

        _db.Coupons.Add(new Coupon
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Code = GenerateCouponCode("FREE"),
            Type = RewardType.FlatDiscount,
            Value = rules.RewardCap,
            MinOrderAmount = 0,
            Source = LoyaltyCouponSource,
            IsUsed = false,
            ExpiresAt = DateTime.UtcNow.AddDays(rules.ValidDays),
            CreatedAt = DateTime.UtcNow,
        });
        await _db.SaveChangesAsync();
        _logger.LogInformation("Loyalty: free order (up to ₹{Cap}) earned by {UserId}", rules.RewardCap, userId);
    }

    public async Task<Result<LoyaltyCardDto>> GetLoyaltyCardAsync(Guid userId)
    {
        var r = await GetLoyaltyRulesAsync();
        var stamps = r.Enabled ? await GetLoyaltyStampsAsync(userId, r) : new List<LoyaltyStampDto>();
        var now = DateTime.UtcNow;
        var reward = await _db.Coupons.AsNoTracking()
            .Where(c => c.UserId == userId && c.Source == LoyaltyCouponSource && !c.IsUsed && c.ExpiresAt > now)
            .OrderBy(c => c.ExpiresAt)
            .Select(c => new { c.Code, c.Value, c.ExpiresAt })
            .FirstOrDefaultAsync();
        return Result<LoyaltyCardDto>.Success(new LoyaltyCardDto(
            r.Enabled, r.Needed, r.MinOrder, r.WindowDays, r.RewardCap, r.ValidDays,
            Math.Min(stamps.Count, r.Needed), stamps.Take(r.Needed).ToList(),
            reward?.Code, reward?.Value, reward?.ExpiresAt));
    }

    // ── Home-screen summary ──────────────────────────────────────────────────

    public async Task<Result<RewardsSummaryDto>> GetSummaryAsync(Guid userId)
    {
        var user = await _db.Users
            .AsNoTracking()
            .Where(u => u.Id == userId)
            .Select(u => new { u.WalletBalance, u.CoinBalance })
            .FirstOrDefaultAsync();
        if (user == null) return Result<RewardsSummaryDto>.NotFound("User not found");

        var delivered = _db.Orders.Where(o => o.UserId == userId && o.Status == OrderStatus.Delivered);
        var deliveredCount = await delivered.CountAsync();
        // Savings from discounts (coupon/promo, old coin discounts, student,
        // admin). Pezvo Cash is the customer's own reward money, so it isn't counted.
        var savedTotal = await delivered
            .SumAsync(o => (decimal?)(o.CouponDiscount + o.CoinDiscount + o.StudentDiscount + o.AdminDiscount)) ?? 0m;

        var passportEarned = (await GetEarnedPassportServiceIdsAsync(userId)).Count;
        var unrevealed = await _db.ScratchCards.CountAsync(s => s.UserId == userId && !s.IsRevealed);

        return Result<RewardsSummaryDto>.Success(new RewardsSummaryDto(
            user.WalletBalance,
            user.CoinBalance,
            savedTotal,
            deliveredCount,
            passportEarned,
            PassportRequired,
            unrevealed));
    }

    // ── Streak ───────────────────────────────────────────────────────────────
    // Daily check-in pays whole rupees of Pezvo Cash: streak_rewards_rupees
    // (day 1..N, the last day repeats).

    private static int StreakReward(int[] table, int day) =>
        table.Length == 0 ? 0 : table[Math.Clamp(day - 1, 0, table.Length - 1)];

    public async Task<Result<StreakDto>> GetStreakAsync(Guid userId)
    {
        var rules = await RewardConfig.LoadAsync(_db);
        var table = rules.StreakRewardsRupees;
        var streak = await _db.UserStreaks.AsNoTracking()
            .FirstOrDefaultAsync(s => s.UserId == userId);

        if (streak == null)
        {
            var first = StreakReward(table, 1);
            return Result<StreakDto>.Success(new StreakDto(0, 0, 0, false, first, null, first, 0m, table));
        }

        var today = DateTime.UtcNow.Date;
        var checkedInToday = streak.LastCheckIn?.Date == today;
        // Today's reward: what today's check-in pays (or paid). Missing a day
        // starts again from day 1.
        int day;
        if (checkedInToday) day = streak.CurrentStreak;
        else if (streak.LastCheckIn?.Date == today.AddDays(-1)) day = streak.CurrentStreak + 1;
        else day = 1;
        var todayReward = StreakReward(table, day);

        return Result<StreakDto>.Success(new StreakDto(
            streak.CurrentStreak,
            streak.LongestStreak,
            streak.TotalCoinsEarned,
            checkedInToday,
            todayReward,
            streak.LastCheckIn,
            todayReward,
            streak.TotalRupeesEarned,
            table));
    }

    public async Task<Result<CheckInResultDto>> CheckInAsync(Guid userId)
    {
        // One reward action per customer at a time, so parallel requests
        // can't pass the once-a-day / daily-cap checks together.
        await using var tx = await LockUserAsync(userId);
        var streak = await _db.UserStreaks
            .FirstOrDefaultAsync(s => s.UserId == userId);

        var todayUtc = DateTime.UtcNow.Date;

        if (streak != null && streak.LastCheckIn?.Date == todayUtc)
            return Result<CheckInResultDto>.Failure("You already checked in today!");

        if (streak == null)
        {
            streak = new UserStreak
            {
                Id = Guid.NewGuid(),
                UserId = userId,
            };
            _db.UserStreaks.Add(streak);
        }

        // Check if streak continues (yesterday) or resets
        var isConsecutive = streak.LastCheckIn?.Date == todayUtc.AddDays(-1);
        streak.CurrentStreak = isConsecutive ? streak.CurrentStreak + 1 : 1;
        if (streak.CurrentStreak > streak.LongestStreak)
            streak.LongestStreak = streak.CurrentStreak;
        streak.LastCheckIn = DateTime.UtcNow;
        streak.UpdatedAt = DateTime.UtcNow;

        var rules = await RewardConfig.LoadAsync(_db);
        var rupees = StreakReward(rules.StreakRewardsRupees, streak.CurrentStreak);
        streak.TotalRupeesEarned += rupees;

        if (rupees > 0)
            await _wallet.AddTransactionAsync(userId, rupees, WalletTxnType.Streak,
                $"Day {streak.CurrentStreak} check-in bonus");

        await _db.SaveChangesAsync();
        await tx.CommitAsync();

        var msg = rupees > 0
            ? $"Day {streak.CurrentStreak}! ₹{rupees} added to your Pezvo Cash."
            : $"Day {streak.CurrentStreak}! See you tomorrow.";
        return Result<CheckInResultDto>.Success(new CheckInResultDto(
            0, streak.CurrentStreak, streak.TotalCoinsEarned, msg, rupees, streak.TotalRupeesEarned));
    }

    // ── Games ──────────────────────────────────────────────────────────────
    // Each play pays whole rupees from the score (server-side), capped per play
    // (game_max_rupees_per_play) and per day across all games
    // (game_max_rupees_per_day). games_enabled switches games off.

    private static readonly HashSet<string> _validGames = new(StringComparer.OrdinalIgnoreCase)
    {
        "bubble_pop",
        "sock_match",
    };

    private async Task<decimal> GameRupeesTodayAsync(Guid userId, DateTime todayUtc) =>
        await _db.GamePlays
            .Where(g => g.UserId == userId && g.PlayedAt >= todayUtc)
            .SumAsync(g => (decimal?)g.RupeesAwarded) ?? 0m;

    public async Task<Result<GameStatusDto>> GetGameStatusAsync(Guid userId, string gameType)
    {
        gameType = gameType.ToLowerInvariant();
        if (!_validGames.Contains(gameType))
            return Result<GameStatusDto>.Failure("Unknown game");

        var rules = await RewardConfig.LoadAsync(_db);
        var todayUtc = DateTime.UtcNow.Date;
        var playsToday = await _db.GamePlays
            .CountAsync(g => g.UserId == userId && g.GameType == gameType && g.PlayedAt >= todayUtc);
        var rupeesToday = await GameRupeesTodayAsync(userId, todayUtc);
        var canPlay = rules.GamesEnabled && playsToday < rules.GameMaxPlaysPerDay;

        return Result<GameStatusDto>.Success(new GameStatusDto(
            gameType,
            playsToday,
            rules.GameMaxPlaysPerDay,
            canPlay,
            0,
            canPlay ? null : todayUtc.AddDays(1),
            rules.GamesEnabled,
            rupeesToday,
            Math.Max(0m, rules.GameMaxRupeesPerDay - rupeesToday),
            rules.GameMaxRupeesPerPlay,
            rules.GameMaxRupeesPerDay));
    }

    public async Task<Result<GamePlayResultDto>> SubmitGameScoreAsync(Guid userId, string gameType, int score)
    {
        // One reward action per customer at a time, so parallel requests
        // can't pass the once-a-day / daily-cap checks together.
        await using var tx = await LockUserAsync(userId);
        gameType = gameType.ToLowerInvariant();
        if (!_validGames.Contains(gameType))
            return Result<GamePlayResultDto>.Failure("Unknown game");
        if (score < 0) score = 0;

        var rules = await RewardConfig.LoadAsync(_db);
        if (!rules.GamesEnabled)
            return Result<GamePlayResultDto>.Failure("Games are taking a break. Check back soon!");

        var todayUtc = DateTime.UtcNow.Date;
        var playsToday = await _db.GamePlays
            .CountAsync(g => g.UserId == userId && g.GameType == gameType && g.PlayedAt >= todayUtc);
        if (playsToday >= rules.GameMaxPlaysPerDay)
            return Result<GamePlayResultDto>.Failure("Daily play limit reached. Come back tomorrow!");

        var user = await _db.Users.FindAsync(userId);
        if (user == null)
            return Result<GamePlayResultDto>.NotFound("User not found");

        var rupeesToday = await GameRupeesTodayAsync(userId, todayUtc);
        var leftToday = (int)Math.Max(0m, rules.GameMaxRupeesPerDay - rupeesToday);
        var rupees = RewardConfig.GameRupees(gameType, score, rules.GameMaxRupeesPerPlay, leftToday);

        if (rupees > 0)
            await _wallet.AddTransactionAsync(userId, rupees, WalletTxnType.Game,
                $"{GameLabel(gameType)} game reward");

        _db.GamePlays.Add(new GamePlay
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            GameType = gameType,
            Score = score,
            CoinsAwarded = 0,
            RupeesAwarded = rupees,
        });

        await _db.SaveChangesAsync();
        await tx.CommitAsync();

        var newPlaysToday = playsToday + 1;
        var canPlayAgain = newPlaysToday < rules.GameMaxPlaysPerDay;
        var msg = rupees > 0
            ? $"You won ₹{rupees} in Pezvo Cash!"
            : leftToday <= 0 ? "You've won today's maximum. Play again tomorrow!" : "No win this time. Try again!";

        return Result<GamePlayResultDto>.Success(new GamePlayResultDto(
            0, user.CoinBalance, newPlaysToday, rules.GameMaxPlaysPerDay, canPlayAgain, msg,
            rupees, user.WalletBalance, rupeesToday + rupees,
            Math.Max(0m, rules.GameMaxRupeesPerDay - rupeesToday - rupees)));
    }

    private static string GameLabel(string gameType) => gameType switch
    {
        "bubble_pop" => "Bubble Pop",
        "sock_match" => "Sock Match",
        _ => "Game",
    };

    // ── Coupons ──────────────────────────────────────────────────────────────

    public async Task<Result<List<CouponDto>>> GetActiveCouponsAsync(Guid userId)
    {
        var coupons = await _db.Coupons
            .Where(c => c.UserId == userId && !c.IsUsed && c.ExpiresAt > DateTime.UtcNow)
            .OrderBy(c => c.ExpiresAt)
            .Select(c => new CouponDto(
                c.Id, c.Code, c.Type, c.Value, c.MinOrderAmount,
                c.Source, c.IsUsed, c.ExpiresAt, c.CreatedAt
            ))
            .ToListAsync();

        return Result<List<CouponDto>>.Success(coupons);
    }

    // ── Hub ──────────────────────────────────────────────────────────────────

    public async Task<Result<RewardsHubDto>> GetRewardsHubAsync(Guid userId)
    {
        var spinStatus = (await GetSpinStatusAsync(userId)).Value!;
        var streak = (await GetStreakAsync(userId)).Value!;

        var unrevealedCards = await _db.ScratchCards
            .CountAsync(s => s.UserId == userId && !s.IsRevealed);

        var activeCoupons = await _db.Coupons
            .CountAsync(c => c.UserId == userId && !c.IsUsed && c.ExpiresAt > DateTime.UtcNow);

        return Result<RewardsHubDto>.Success(new RewardsHubDto(
            spinStatus, streak, unrevealedCards, activeCoupons));
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private static string GenerateCouponCode(string prefix)
    {
        var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
        var suffix = new string(Enumerable.Range(0, 6)
            .Select(_ => chars[_rng.Next(chars.Length)]).ToArray());
        return $"{prefix}{suffix}";
    }
}
