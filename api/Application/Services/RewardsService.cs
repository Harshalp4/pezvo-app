namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Interfaces;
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

    // Streak daily rewards (day 1-7, then repeats)
    private static readonly int[] _streakRewards = [5, 5, 10, 10, 15, 20, 50];

    public RewardsService(AppDbContext db, IWalletService wallet, ILogger<RewardsService> logger, IReferralService referrals)
    {
        _referrals = referrals;
        _db = db;
        _wallet = wallet;
        _logger = logger;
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

        // Create coupon / award coins / or nothing for BetterLuck
        Coupon? coupon = null;
        if (reward.type == RewardType.BetterLuck)
        {
            // No reward — just record the spin
        }
        else if (reward.type == RewardType.BonusCoins)
        {
            var user = await _db.Users.FindAsync(userId);
            if (user != null)
            {
                user.CoinBalance += (int)reward.value;
                _db.CoinsLedgers.Add(new CoinsLedger
                {
                    Id = Guid.NewGuid(),
                    UserId = userId,
                    Amount = (int)reward.value,
                    Type = CoinsType.Bonus,
                    Description = $"Spin wheel reward: {(int)reward.value} coins",
                });
            }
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
        var card = await _db.ScratchCards
            .FirstOrDefaultAsync(s => s.Id == cardId && s.UserId == userId);

        if (card == null)
            return Result<ScratchRevealDto>.NotFound("Scratch card not found");
        if (card.IsRevealed)
            return Result<ScratchRevealDto>.Failure("This card has already been revealed");

        card.IsRevealed = true;
        card.RevealedAt = DateTime.UtcNow;

        // Create coupon / award coins / or nothing for BetterLuck
        Coupon? coupon = null;
        string message;

        if (card.RewardType == RewardType.BetterLuck)
        {
            message = "Better luck next time!";
        }
        else if (card.RewardType == RewardType.BonusCoins)
        {
            var user = await _db.Users.FindAsync(userId);
            if (user != null)
            {
                user.CoinBalance += (int)card.RewardValue;
                _db.CoinsLedgers.Add(new CoinsLedger
                {
                    Id = Guid.NewGuid(),
                    UserId = userId,
                    Amount = (int)card.RewardValue,
                    Type = CoinsType.Bonus,
                    Description = $"Scratch card reward: {(int)card.RewardValue} coins",
                });
            }
            message = $"You won {(int)card.RewardValue} bonus coins!";
        }
        else if (card.RewardType == RewardType.WalletCredit)
        {
            var orderNumber = card.OrderId.HasValue
                ? await _db.Orders.Where(o => o.Id == card.OrderId).Select(o => o.OrderNumber).FirstOrDefaultAsync()
                : null;
            await _wallet.AddTransactionAsync(userId, card.RewardValue, WalletTxnType.ScratchWin,
                orderNumber != null ? $"Scratch card win · {orderNumber}" : "Scratch card win",
                card.OrderId);
            message = $"₹{card.RewardValue:0.##} added to your wallet";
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

        return Result<ScratchRevealDto>.Success(new ScratchRevealDto(
            card.RewardType, card.RewardValue, coupon?.Code, coupon?.ExpiresAt, message, coupon?.MinOrderAmount));
    }

    // Delivery scratch card reward table (weighted, total 100).
    private static readonly (RewardType type, decimal value, int weight)[] _deliveryScratchRewards =
    [
        (RewardType.WalletCredit,    10, 30),
        (RewardType.WalletCredit,    20, 20),
        (RewardType.WalletCredit,    50,  8),
        (RewardType.BonusCoins,      20, 20),
        (RewardType.PercentDiscount, 10, 12),
        (RewardType.BetterLuck,       0, 10),
    ];

    public async Task CreateScratchCardForOrderAsync(Guid userId, Guid orderId)
    {
        // Exactly one card per order.
        if (await _db.ScratchCards.AnyAsync(s => s.OrderId == orderId))
            return;

        // Pre-determine the reward (hidden until revealed)
        var rewards = _deliveryScratchRewards;
        var totalWeight = rewards.Sum(r => r.weight);
        var roll = _rng.Next(totalWeight);
        var cumulative = 0;
        var reward = rewards[0];
        foreach (var r in rewards)
        {
            cumulative += r.weight;
            if (roll < cumulative) { reward = r; break; }
        }

        _db.ScratchCards.Add(new ScratchCard
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            OrderId = orderId,
            RewardType = reward.type,
            RewardValue = reward.value,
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

        // 2. Golden-hour bonus coins (once per order)
        try
        {
            if (order.IsGoldenHour && order.GoldenHourCoins > 0 && !order.GoldenHourAwarded)
            {
                var user = await _db.Users.FindAsync(order.UserId);
                if (user != null)
                {
                    user.CoinBalance += order.GoldenHourCoins;
                    _db.CoinsLedgers.Add(new CoinsLedger
                    {
                        Id = Guid.NewGuid(),
                        UserId = order.UserId,
                        OrderId = order.Id,
                        Amount = order.GoldenHourCoins,
                        Type = CoinsType.Bonus,
                        Description = $"Golden hour bonus · {order.OrderNumber}",
                    });
                    order.GoldenHourAwarded = true;
                    await _db.SaveChangesAsync();
                }
            }
        }
        catch (Exception ex)
        {
            DiscardPendingChanges();
            _logger.LogError(ex, "Delivery rewards: golden-hour coins failed for order {OrderNumber}", order.OrderNumber);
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

        // 4. Share & earn: when the friend's first order is delivered a pending
        //    referral either waits for an admin check (referral_requires_review,
        //    default) or pays both sides. Only Pending referrals move, so this
        //    runs at most once per friend.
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
        // Savings from discounts (coupon/promo, coins, student, admin). The
        // wallet is the customer's own reward money, so it isn't counted.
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

    public async Task<Result<StreakDto>> GetStreakAsync(Guid userId)
    {
        var streak = await _db.UserStreaks
            .FirstOrDefaultAsync(s => s.UserId == userId);

        if (streak == null)
        {
            return Result<StreakDto>.Success(new StreakDto(0, 0, 0, false, _streakRewards[0], null));
        }

        var checkedInToday = streak.LastCheckIn?.Date == DateTime.UtcNow.Date;
        var dayIndex = Math.Min(streak.CurrentStreak, _streakRewards.Length - 1);
        var todayReward = checkedInToday
            ? _streakRewards[Math.Max(0, dayIndex - 1)]
            : _streakRewards[dayIndex];

        return Result<StreakDto>.Success(new StreakDto(
            streak.CurrentStreak,
            streak.LongestStreak,
            streak.TotalCoinsEarned,
            checkedInToday,
            todayReward,
            streak.LastCheckIn
        ));
    }

    public async Task<Result<CheckInResultDto>> CheckInAsync(Guid userId)
    {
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
        if (isConsecutive)
        {
            streak.CurrentStreak++;
        }
        else
        {
            streak.CurrentStreak = 1;
        }

        if (streak.CurrentStreak > streak.LongestStreak)
            streak.LongestStreak = streak.CurrentStreak;

        streak.LastCheckIn = DateTime.UtcNow;

        // Calculate reward
        var dayIndex = Math.Min(streak.CurrentStreak - 1, _streakRewards.Length - 1);
        var coinsReward = _streakRewards[dayIndex];

        streak.TotalCoinsEarned += coinsReward;

        // Award coins
        var user = await _db.Users.FindAsync(userId);
        if (user != null)
        {
            user.CoinBalance += coinsReward;
            _db.CoinsLedgers.Add(new CoinsLedger
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                Amount = coinsReward,
                Type = CoinsType.Bonus,
                Description = $"Day {streak.CurrentStreak} streak bonus: {coinsReward} coins",
            });
        }

        await _db.SaveChangesAsync();

        return Result<CheckInResultDto>.Success(new CheckInResultDto(
            coinsReward, streak.CurrentStreak, streak.TotalCoinsEarned,
            $"Day {streak.CurrentStreak}! You earned {coinsReward} coins."));
    }

    // ── Games ──────────────────────────────────────────────────────────────

    // Per-game config: max plays/day and how a raw score maps to coins.
    private const int MaxPlaysPerDay = 3;

    private static readonly HashSet<string> _validGames = new(StringComparer.OrdinalIgnoreCase)
    {
        "bubble_pop",
        "sock_match",
    };

    public async Task<Result<GameStatusDto>> GetGameStatusAsync(Guid userId, string gameType)
    {
        gameType = gameType.ToLowerInvariant();
        if (!_validGames.Contains(gameType))
            return Result<GameStatusDto>.Failure("Unknown game");

        var todayUtc = DateTime.UtcNow.Date;
        var todays = await _db.GamePlays
            .Where(g => g.UserId == userId && g.GameType == gameType && g.PlayedAt >= todayUtc)
            .ToListAsync();

        var playsToday = todays.Count;
        var coinsToday = todays.Sum(g => g.CoinsAwarded);
        var canPlay = playsToday < MaxPlaysPerDay;

        return Result<GameStatusDto>.Success(new GameStatusDto(
            gameType,
            playsToday,
            MaxPlaysPerDay,
            canPlay,
            coinsToday,
            canPlay ? null : todayUtc.AddDays(1)));
    }

    public async Task<Result<GamePlayResultDto>> SubmitGameScoreAsync(Guid userId, string gameType, int score)
    {
        gameType = gameType.ToLowerInvariant();
        if (!_validGames.Contains(gameType))
            return Result<GamePlayResultDto>.Failure("Unknown game");
        if (score < 0) score = 0;

        var todayUtc = DateTime.UtcNow.Date;
        var playsToday = await _db.GamePlays
            .CountAsync(g => g.UserId == userId && g.GameType == gameType && g.PlayedAt >= todayUtc);

        if (playsToday >= MaxPlaysPerDay)
            return Result<GamePlayResultDto>.Failure("Daily play limit reached. Come back tomorrow!");

        var coins = ScoreToCoins(gameType, score);

        var user = await _db.Users.FindAsync(userId);
        if (user == null)
            return Result<GamePlayResultDto>.NotFound("User not found");

        if (coins > 0)
        {
            user.CoinBalance += coins;
            _db.CoinsLedgers.Add(new CoinsLedger
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                Amount = coins,
                Type = CoinsType.Bonus,
                Description = $"{GameLabel(gameType)} game reward: {coins} coins",
            });
        }

        _db.GamePlays.Add(new GamePlay
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            GameType = gameType,
            Score = score,
            CoinsAwarded = coins,
        });

        await _db.SaveChangesAsync();

        var newPlaysToday = playsToday + 1;
        var canPlayAgain = newPlaysToday < MaxPlaysPerDay;
        var msg = coins > 0
            ? $"You earned {coins} coins!"
            : "No coins this time — try again!";

        return Result<GamePlayResultDto>.Success(new GamePlayResultDto(
            coins, user.CoinBalance, newPlaysToday, MaxPlaysPerDay, canPlayAgain, msg));
    }

    // Maps a raw game score to coins (server-authoritative, capped to limit abuse).
    private static int ScoreToCoins(string gameType, int score)
    {
        return gameType switch
        {
            // Bubble Pop: ~1 coin per 3 bubbles, capped at 15
            "bubble_pop" => Math.Clamp(score / 3, 0, 15),
            // Sock Match: score is 0-100 (based on speed/moves), 1 coin per 10, capped at 12
            "sock_match" => Math.Clamp(score / 10, 0, 12),
            _ => 0,
        };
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
