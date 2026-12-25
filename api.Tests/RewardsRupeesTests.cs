namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Rewards;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Reward maths in rupees: rounding, settings fallbacks, scratch table.</summary>
public class RewardRupeesPureTests
{
    [Theory]
    [InlineData(299, 1, 1, 2)]      // ₹2.99 → ₹2 (always rounded down)
    [InlineData(99, 1, 1, 0)]       // under ₹1 → nothing
    [InlineData(1000, 1, 1, 10)]
    [InlineData(1000, 1.5, 1, 15)]
    [InlineData(450, 1, 2, 9)]      // care level "double cashback"
    [InlineData(1000, 0, 1, 0)]     // cashback off
    [InlineData(0, 1, 1, 0)]
    public void Cashback_is_whole_rupees_rounded_down(decimal paid, decimal pct, decimal mult, decimal expected) =>
        Assert.Equal(expected, RewardConfig.Cashback(paid, pct, mult));

    [Fact]
    public void Missing_settings_fall_back_to_the_defaults()
    {
        var r = RewardConfig.Parse(new Dictionary<string, string>());
        Assert.Equal(1m, r.CashbackPercent);
        Assert.Equal(100m, r.ReferralRewardRupees);
        Assert.Equal(0m, r.ReferralFriendRewardRupees);
        Assert.Equal(299m, r.ReferralMinOrderRupees);
        Assert.Equal("delivered", r.ReferralCreditOn);
        Assert.True(r.ReferralRequiresReview);
        Assert.Equal(7, r.ReferralReminderDays);
        Assert.Equal(10, r.GoldenHourRupees);
        Assert.Equal(new[] { 1, 1, 2, 2, 3, 5, 10 }, r.StreakRewardsRupees);
        Assert.True(r.GamesEnabled);
        Assert.Equal((2, 5, 3), (r.GameMaxRupeesPerPlay, r.GameMaxRupeesPerDay, r.GameMaxPlaysPerDay));
        Assert.Equal(10, r.CoinConversionRate);
        Assert.DoesNotContain(r.ScratchPrizes, p => p.Type == RewardType.BonusCoins);
    }

    [Fact]
    public void Bad_values_are_ignored_and_credit_on_only_accepts_placed()
    {
        var r = RewardConfig.Parse(new Dictionary<string, string>
        {
            ["cashback_percent"] = "abc", ["referral_credit_on"] = "PLACED", ["streak_rewards_rupees"] = "[1,",
            ["referral_requires_review"] = "false", ["coin_conversion_rate"] = "0", ["coins_per_rupee"] = "20",
        });
        Assert.Equal(1m, r.CashbackPercent);
        Assert.Equal("placed", r.ReferralCreditOn);
        Assert.Equal(new[] { 1, 1, 2, 2, 3, 5, 10 }, r.StreakRewardsRupees);
        Assert.False(r.ReferralRequiresReview);
        Assert.Equal(10, r.CoinConversionRate);
        Assert.Equal("delivered", RewardConfig.Parse(new Dictionary<string, string> { ["referral_credit_on"] = "x" }).ReferralCreditOn);
        // Old coins-per-rupee is the fallback for the conversion rate.
        Assert.Equal(20, RewardConfig.Parse(new Dictionary<string, string> { ["coins_per_rupee"] = "20" }).CoinConversionRate);
    }

    [Fact]
    public void Scratch_prizes_never_include_coins()
    {
        var prizes = RewardConfig.ParseScratchPrizes(
            "[{\"type\":\"BonusCoins\",\"value\":20,\"weight\":50},{\"type\":\"WalletCredit\",\"value\":7.9,\"weight\":10}," +
            "{\"type\":\"PercentDiscount\",\"value\":150,\"weight\":5},{\"type\":\"FreeDelivery\",\"value\":0,\"weight\":5}]");
        Assert.Equal(2, prizes.Count);
        Assert.Equal(new ScratchPrize(RewardType.WalletCredit, 7m, 10), prizes[0]);
        Assert.Equal(RewardType.FreeDelivery, prizes[1].Type);
        // Only coin prizes / nonsense → the default table.
        Assert.Equal(RewardConfig.ParseScratchPrizes(null), RewardConfig.ParseScratchPrizes("[{\"type\":\"BonusCoins\",\"value\":5,\"weight\":1}]"));
    }

    [Theory]
    [InlineData("bubble_pop", 45, 2, 5, 2)]   // best score → the per-play cap
    [InlineData("bubble_pop", 24, 2, 5, 1)]   // 8 of 15 points → ₹1
    [InlineData("bubble_pop", 3, 2, 5, 0)]
    [InlineData("sock_match", 100, 2, 5, 2)]
    [InlineData("sock_match", 100, 2, 1, 1)]  // only ₹1 left today
    [InlineData("bubble_pop", 45, 2, 0, 0)]
    [InlineData("other", 999, 2, 5, 0)]
    public void Game_rupees_follow_the_score_and_both_caps(string game, int score, int perPlay, int left, int expected) =>
        Assert.Equal(expected, RewardConfig.GameRupees(game, score, perPlay, left));

    [Fact]
    public void Coins_convert_to_whole_rupees()
    {
        Assert.Equal(10m, RewardConfig.CoinsToRupees(105, 10));
        Assert.Equal(0m, RewardConfig.CoinsToRupees(9, 10));
        Assert.Equal("Your 105 coins are now ₹10 in Pezvo Cash.",
            RewardConfig.ConversionMessage("Your {coins} coins are now ₹{rupees} in Pezvo Cash.", 105, 10m));
    }
}

/// <summary>Pezvo Cash rewards against a real Postgres.</summary>
[Collection("pg")]
public class RewardsRupeesDbTests
{
    private readonly PostgresFixture _pg;
    public RewardsRupeesDbTests(PostgresFixture pg) => _pg = pg;

    // ── Cashback ────────────────────────────────────────────────────────────

    [Fact]
    public async Task Delivery_credits_cashback_once_rounded_down()
    {
        var user = await NewUserAsync();
        var orderId = await NewOrderAsync(user, OrderStatus.Delivered, total: 349m);

        await DeliverRewardsAsync(orderId);
        await DeliverRewardsAsync(orderId); // second call pays nothing more

        await using var db = _pg.NewContext();
        var cash = await db.WalletTransactions.Where(w => w.UserId == user && w.Type == WalletTxnType.Cashback).ToListAsync();
        Assert.Single(cash);
        Assert.Equal(3m, cash[0].Amount); // 1% of ₹349 = ₹3.49 → ₹3
        Assert.Equal(3m, (await db.Orders.SingleAsync(o => o.Id == orderId)).CashbackAmount);
        Assert.Equal(0, (await db.Users.SingleAsync(u => u.Id == user)).CoinBalance);
    }

    [Fact]
    public async Task Cashback_uses_the_care_multiplier_and_skips_test_orders_and_off()
    {
        var user = await NewUserAsync();
        var premium = await NewOrderAsync(user, OrderStatus.Delivered, total: 500m, careMultiplier: 2m);
        var test = await NewOrderAsync(user, OrderStatus.Delivered, total: 500m, isTest: true);
        await DeliverRewardsAsync(premium);
        await DeliverRewardsAsync(test);

        await _pg.SetConfigAsync("cashback_percent", "0");
        Guid off;
        try
        {
            off = await NewOrderAsync(user, OrderStatus.Delivered, total: 900m);
            await DeliverRewardsAsync(off);
        }
        finally { await _pg.SetConfigAsync("cashback_percent", "1"); }

        await using var db = _pg.NewContext();
        Assert.Equal(10m, (await db.Orders.SingleAsync(o => o.Id == premium)).CashbackAmount);
        Assert.Equal(0m, (await db.Orders.SingleAsync(o => o.Id == test)).CashbackAmount);
        Assert.Equal(0m, (await db.Orders.SingleAsync(o => o.Id == off)).CashbackAmount);
        Assert.Equal(10m, (await db.Users.SingleAsync(u => u.Id == user)).WalletBalance);
    }

    // ── Pezvo Cash per order ────────────────────────────────────────────────

    [Fact]
    public async Task Pezvo_cash_per_order_is_flat_75_unless_a_percent_is_set()
    {
        await using (var db = _pg.NewContext())
        {
            var wallet = new WalletService(db, NullLogger<WalletService>.Instance);
            Assert.Equal(75m, await wallet.MaxWalletForOrderAsync(1000m));
            Assert.Equal(75m, await wallet.MaxWalletForOrderAsync(120m)); // no % limit by default
        }
        await _pg.SetConfigAsync("wallet_max_percent_per_order", "20");
        try
        {
            await using var db = _pg.NewContext();
            var wallet = new WalletService(db, NullLogger<WalletService>.Instance);
            Assert.Equal(24m, await wallet.MaxWalletForOrderAsync(120m));  // 20% of ₹120
            Assert.Equal(75m, await wallet.MaxWalletForOrderAsync(1000m)); // still max ₹75
        }
        finally { await _pg.SetConfigAsync("wallet_max_percent_per_order", "0"); }
    }

    [Fact]
    public async Task Order_uses_at_most_75_of_pezvo_cash()
    {
        var user = await NewUserAsync(wallet: 300m);
        var orderId = await NewOrderAsync(user, OrderStatus.Pending, total: 0m, subTotal: 600m);
        await using var db = _pg.NewContext();
        var order = await db.Orders.SingleAsync(o => o.Id == orderId);
        order.WalletRequested = true;
        await new WalletService(db, NullLogger<WalletService>.Instance).ApplyToOrderAsync(order, 600m);
        await db.SaveChangesAsync();
        Assert.Equal(75m, order.WalletDiscount);
        Assert.Equal(525m, order.TotalAmount);
        Assert.Equal(225m, (await db.Users.AsNoTracking().SingleAsync(u => u.Id == user)).WalletBalance);
    }

    // ── Referral ────────────────────────────────────────────────────────────

    [Fact]
    public async Task Referral_is_held_then_credited_on_delivery()
    {
        await SetReferralAsync(review: false, creditOn: "delivered");
        try
        {
            var (referrer, friend) = await PairAsync();
            var notes = new RecordingNotifications();
            var orderId = await NewOrderAsync(friend, OrderStatus.Pending, total: 350m);

            await using (var db = _pg.NewContext())
            {
                await Referral(db, notes).OnFriendOrderAsync(friend, orderId);
                await Referral(db, notes).OnFriendOrderAsync(friend, orderId); // told once
            }
            await using (var db = _pg.NewContext())
            {
                var f = (await Referral(db, notes).GetFriendsAsync(referrer)).Value!;
                Assert.Equal(ReferralService.StatusOrderInProgress, f.Friends.Single().Status);
                Assert.Equal(100m, f.OnHoldRupees);
                Assert.Equal(0m, f.TotalEarnedRupees);
                Assert.Equal(0m, (await db.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            }
            Assert.Single(notes.Sent);
            Assert.Contains("after it is delivered", notes.Sent[0].Body);

            await SetStatusAsync(orderId, OrderStatus.Delivered);
            await using (var db = _pg.NewContext())
                await Referral(db, notes).RewardReferralAsync(friend, orderId);

            await using var check = _pg.NewContext();
            Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == friend)).WalletBalance);
            var friends = (await Referral(check, notes).GetFriendsAsync(referrer)).Value!;
            Assert.Equal(ReferralService.StatusCredited, friends.Friends.Single().Status);
            Assert.Equal(100m, friends.TotalEarnedRupees);
            Assert.Equal(0m, friends.OnHoldRupees);
            Assert.NotNull(friends.Friends.Single().CreditedAt);
            Assert.Equal(2, notes.Sent.Count);
        }
        finally { await SetReferralAsync(review: true, creditOn: "delivered"); }
    }

    [Fact]
    public async Task Referral_credit_on_placed_pays_when_the_order_is_placed()
    {
        await SetReferralAsync(review: false, creditOn: "placed");
        try
        {
            var (referrer, friend) = await PairAsync();
            var orderId = await NewOrderAsync(friend, OrderStatus.Pending, total: 299m);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).OnFriendOrderAsync(friend, orderId);

            await using var check = _pg.NewContext();
            Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            Assert.Equal(ReferralStatus.Completed, (await check.Referrals.SingleAsync(r => r.ReferredUserId == friend)).Status);
        }
        finally { await SetReferralAsync(review: true, creditOn: "delivered"); }
    }

    [Fact]
    public async Task Order_below_minimum_does_not_count_but_a_later_one_does()
    {
        await SetReferralAsync(review: false, creditOn: "delivered");
        try
        {
            var (referrer, friend) = await PairAsync();
            var small = await NewOrderAsync(friend, OrderStatus.Delivered, total: 200m);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).RewardReferralAsync(friend, small);
            await using (var db = _pg.NewContext())
            {
                var f = (await Referral(db, new RecordingNotifications()).GetFriendsAsync(referrer)).Value!.Friends.Single();
                Assert.Equal(ReferralService.StatusOrderedBelowMin, f.Status);
                Assert.Equal(200m, f.OrderAmount);
                Assert.Equal(0m, (await db.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            }

            // Pezvo Cash used on the order still counts towards the minimum.
            var big = await NewOrderAsync(friend, OrderStatus.Delivered, total: 250m, walletUsed: 75m);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).RewardReferralAsync(friend, big);
            await using var check = _pg.NewContext();
            Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            Assert.Equal(big, (await check.Referrals.SingleAsync(r => r.ReferredUserId == friend)).FirstOrderId);
        }
        finally { await SetReferralAsync(review: true, creditOn: "delivered"); }
    }

    [Fact]
    public async Task Cancelled_orders_never_count_and_put_a_check_back_on_hold()
    {
        await SetReferralAsync(review: true, creditOn: "placed");
        try
        {
            var (referrer, friend) = await PairAsync();
            var cancelled = await NewOrderAsync(friend, OrderStatus.Cancelled, total: 500m);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).OnFriendOrderAsync(friend, cancelled);
            await using (var db = _pg.NewContext())
                Assert.Equal(ReferralStatus.Pending, (await db.Referrals.SingleAsync(r => r.ReferredUserId == friend)).Status);

            // Placed → waits for the admin check; cancelled → back on hold.
            var placed = await NewOrderAsync(friend, OrderStatus.Pending, total: 500m);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).OnFriendOrderAsync(friend, placed);
            await using (var db = _pg.NewContext())
            {
                var r = await db.Referrals.SingleAsync(x => x.ReferredUserId == friend);
                Assert.Equal(ReferralStatus.AwaitingCheck, r.Status);
                Assert.Equal(placed, r.FirstOrderId);
                var f = (await Referral(db, new RecordingNotifications()).GetFriendsAsync(referrer)).Value!.Friends.Single();
                Assert.Equal(ReferralService.StatusWaitingCheck, f.Status);
            }
            await SetStatusAsync(placed, OrderStatus.Cancelled);
            await using (var db = _pg.NewContext())
                await Referral(db, new RecordingNotifications()).OnFriendOrderAsync(friend, placed);

            await using var check = _pg.NewContext();
            var back = await check.Referrals.SingleAsync(x => x.ReferredUserId == friend);
            Assert.Equal(ReferralStatus.Pending, back.Status);
            Assert.Null(back.FirstOrderId);
            Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
            var friend0 = (await Referral(check, new RecordingNotifications()).GetFriendsAsync(referrer)).Value!.Friends.Single();
            Assert.Equal(ReferralService.StatusJoinedNoOrder, friend0.Status);
        }
        finally { await SetReferralAsync(review: true, creditOn: "delivered"); }
    }

    [Fact]
    public async Task Joining_puts_the_reward_on_hold_and_tells_the_referrer()
    {
        var referrer = await NewUserAsync();
        var friend = await NewUserAsync();
        var notes = new RecordingNotifications();
        await using (var db = _pg.NewContext())
        {
            var code = (await db.Users.SingleAsync(u => u.Id == referrer)).ReferralCode;
            Assert.True((await Referral(db, notes).ApplyReferralCodeAsync(friend, code)).IsSuccess);
        }
        await using var check = _pg.NewContext();
        var r = await check.Referrals.SingleAsync(x => x.ReferredUserId == friend);
        Assert.Equal((100m, 0m), (r.RewardRupees, r.FriendRewardRupees));
        var sent = Assert.Single(notes.Sent);
        Assert.Equal(referrer, sent.UserId);
        Assert.Contains("₹100 is on hold", sent.Body);
        var f = (await Referral(check, notes).GetFriendsAsync(referrer)).Value!;
        Assert.Equal(ReferralService.StatusJoinedNoOrder, f.Friends.Single().Status);
        Assert.Equal(100m, f.OnHoldRupees);
        var stats = (await Referral(check, notes).GetReferralStatsAsync(referrer)).Value!;
        Assert.Equal(100m, stats.OnHoldRupees);
    }

    [Fact]
    public async Task Reminder_goes_once_to_referrers_whose_friend_has_not_ordered()
    {
        var (referrer, friend) = await PairAsync();
        await using (var db = _pg.NewContext())
        {
            var r = await db.Referrals.SingleAsync(x => x.ReferredUserId == friend);
            r.CreatedAt = DateTime.UtcNow.AddDays(-8);
            await db.SaveChangesAsync();
        }
        var notes = new RecordingNotifications();
        await using (var db = _pg.NewContext())
        {
            await Referral(db, notes).SendRemindersAsync(500);
            await Referral(db, notes).SendRemindersAsync(500);
        }
        Assert.Single(notes.Sent, n => n.UserId == referrer);
    }

    // ── Golden hour, streak, games ──────────────────────────────────────────

    [Fact]
    public async Task Golden_hour_pays_rupees_and_converts_legacy_coins()
    {
        var user = await NewUserAsync();
        var golden = await NewOrderAsync(user, OrderStatus.Delivered, total: 0m, golden: (10m, 0));
        var legacy = await NewOrderAsync(user, OrderStatus.Delivered, total: 0m, golden: (0m, 20));
        await DeliverRewardsAsync(golden);
        await DeliverRewardsAsync(legacy);
        await DeliverRewardsAsync(golden);

        await using var db = _pg.NewContext();
        var rows = await db.WalletTransactions.Where(w => w.UserId == user && w.Type == WalletTxnType.GoldenHour)
            .Select(w => w.Amount).OrderBy(a => a).ToListAsync();
        Assert.Equal(new[] { 2m, 10m }, rows); // 20 old coins = ₹2
        Assert.Equal(0, (await db.Users.SingleAsync(u => u.Id == user)).CoinBalance);
    }

    [Fact]
    public async Task Streak_check_in_pays_pezvo_cash()
    {
        var user = await NewUserAsync();
        await using (var db = _pg.NewContext())
        {
            var r = await Rewards(db).CheckInAsync(user);
            Assert.True(r.IsSuccess, r.Error);
            Assert.Equal(1, r.Value!.RupeesEarned);
            Assert.Equal(0, r.Value.CoinsEarned);
            Assert.False((await Rewards(db).CheckInAsync(user)).IsSuccess);
        }
        // Day 7 of a streak pays the 7th value.
        await using (var db = _pg.NewContext())
        {
            var s = await db.UserStreaks.SingleAsync(x => x.UserId == user);
            s.CurrentStreak = 6;
            s.LastCheckIn = DateTime.UtcNow.Date.AddDays(-1).AddHours(5);
            await db.SaveChangesAsync();
            Assert.Equal(10, (await Rewards(db).GetStreakAsync(user)).Value!.TodayRewardRupees);
            Assert.Equal(10, (await Rewards(db).CheckInAsync(user)).Value!.RupeesEarned);
        }
        await using var check = _pg.NewContext();
        Assert.Equal(11m, (await check.Users.SingleAsync(u => u.Id == user)).WalletBalance);
        Assert.Equal(11m, (await check.UserStreaks.SingleAsync(x => x.UserId == user)).TotalRupeesEarned);
        Assert.Equal(0, (await check.Users.SingleAsync(u => u.Id == user)).CoinBalance);
    }

    [Fact]
    public async Task Games_pay_rupees_within_the_per_play_and_daily_caps()
    {
        var user = await NewUserAsync();
        var won = new List<decimal>();
        await using (var db = _pg.NewContext())
        {
            for (var i = 0; i < 3; i++)
                won.Add((await Rewards(db).SubmitGameScoreAsync(user, "bubble_pop", 999)).Value!.RupeesAwarded);
            Assert.False((await Rewards(db).SubmitGameScoreAsync(user, "bubble_pop", 999)).IsSuccess); // 3 plays a day
            won.Add((await Rewards(db).SubmitGameScoreAsync(user, "sock_match", 100)).Value!.RupeesAwarded);
            var status = (await Rewards(db).GetGameStatusAsync(user, "sock_match")).Value!;
            Assert.Equal(5m, status.RupeesEarnedToday);
            Assert.Equal(0m, status.RupeesLeftToday);
        }
        Assert.Equal(new[] { 2m, 2m, 1m, 0m }, won); // ₹2 a play, ₹5 a day across games

        await _pg.SetConfigAsync("games_enabled", "false");
        try
        {
            var other = await NewUserAsync();
            await using var db = _pg.NewContext();
            Assert.False((await Rewards(db).SubmitGameScoreAsync(other, "bubble_pop", 45)).IsSuccess);
            Assert.False((await Rewards(db).GetGameStatusAsync(other, "bubble_pop")).Value!.CanPlay);
        }
        finally { await _pg.SetConfigAsync("games_enabled", "true"); }

        await using var check = _pg.NewContext();
        Assert.Equal(5m, (await check.Users.SingleAsync(u => u.Id == user)).WalletBalance);
        Assert.Equal(0, (await check.Users.SingleAsync(u => u.Id == user)).CoinBalance);
    }

    // ── Scratch cards ───────────────────────────────────────────────────────

    [Fact]
    public async Task Old_coin_scratch_card_pays_pezvo_cash_when_revealed()
    {
        var user = await NewUserAsync();
        var cardId = Guid.NewGuid();
        await using (var db = _pg.NewContext())
        {
            db.ScratchCards.Add(new ScratchCard { Id = cardId, UserId = user, RewardType = RewardType.BonusCoins, RewardValue = 20 });
            await db.SaveChangesAsync();
        }
        await using (var db = _pg.NewContext())
        {
            var r = await Rewards(db).RevealScratchCardAsync(user, cardId);
            Assert.True(r.IsSuccess, r.Error);
            Assert.Equal(RewardType.WalletCredit, r.Value!.RewardType);
            Assert.Equal(2m, r.Value.RewardValue);
        }
        await using var check = _pg.NewContext();
        Assert.Equal(2m, (await check.Users.SingleAsync(u => u.Id == user)).WalletBalance);
        Assert.Equal(0, (await check.Users.SingleAsync(u => u.Id == user)).CoinBalance);
        Assert.Equal(RewardType.WalletCredit, (await check.ScratchCards.SingleAsync(c => c.Id == cardId)).RewardType);
    }

    [Fact]
    public async Task New_scratch_cards_never_hold_coins()
    {
        var user = await NewUserAsync();
        await using var db = _pg.NewContext();
        for (var i = 0; i < 30; i++)
            await Rewards(db).CreateScratchCardForOrderAsync(user, await NewOrderAsync(user, OrderStatus.Delivered, total: 0m));
        Assert.Equal(30, await db.ScratchCards.CountAsync(c => c.UserId == user));
        Assert.False(await db.ScratchCards.AnyAsync(c => c.UserId == user && c.RewardType == RewardType.BonusCoins));
    }

    // ── Coins → Pezvo Cash ──────────────────────────────────────────────────

    [Fact]
    public async Task Converting_coins_is_idempotent_and_skips_test_customers()
    {
        var a = await NewUserAsync(coins: 105);
        var b = await NewUserAsync(coins: 7);
        var tester = await NewUserAsync(coins: 500, isTest: true);
        var notes = new RecordingNotifications();

        await using (var db = _pg.NewContext())
        {
            var preview = await Conversion(db, notes).PreviewAsync(skipTestCustomers: true);
            Assert.True(preview.Customers >= 2);
            Assert.True(preview.TestCustomersSkipped >= 1);
            Assert.Equal(10, preview.Rate);
            await Conversion(db, notes).ConvertAllAsync(true, Guid.NewGuid());
        }
        var second = default(CoinConversionResultDto);
        await using (var db = _pg.NewContext())
            second = await Conversion(db, notes).ConvertAllAsync(true, Guid.NewGuid());

        await using var check = _pg.NewContext();
        var ua = await check.Users.SingleAsync(u => u.Id == a);
        Assert.Equal((0, 10m), (ua.CoinBalance, ua.WalletBalance));
        var ub = await check.Users.SingleAsync(u => u.Id == b);
        Assert.Equal((0, 0m), (ub.CoinBalance, ub.WalletBalance)); // under ₹1: cleared, nothing credited
        var ut = await check.Users.SingleAsync(u => u.Id == tester);
        Assert.Equal((500, 0m), (ut.CoinBalance, ut.WalletBalance));
        Assert.Equal(1, await check.WalletTransactions.CountAsync(w => w.UserId == a && w.Type == WalletTxnType.CoinsConverted));
        Assert.Equal(1, await check.CoinsLedgers.CountAsync(l => l.UserId == a && l.Amount == -105));
        Assert.Single(notes.Sent, n => n.UserId == a && n.Body.Contains("105 coins are now ₹10"));
        Assert.DoesNotContain(notes.Sent, n => n.UserId == b || n.UserId == tester);
        Assert.Equal(0, second.Converted);
        Assert.NotNull(await check.AppConfigs.SingleOrDefaultAsync(c => c.Key == CoinConversionService.LastRunKey));

        // With the box unticked the test customer is converted too.
        await using (var db = _pg.NewContext())
            await Conversion(db, notes).ConvertAllAsync(false, Guid.NewGuid());
        await using var after = _pg.NewContext();
        Assert.Equal(50m, (await after.Users.SingleAsync(u => u.Id == tester)).WalletBalance);
    }

    [Fact]
    public async Task Old_app_coin_conversion_uses_whole_rupees()
    {
        var user = await NewUserAsync(coins: 155);
        await using var db = _pg.NewContext();
        var r = await new WalletService(db, NullLogger<WalletService>.Instance).ConvertCoinsAsync(user, 155);
        Assert.True(r.IsSuccess, r.Error);
        Assert.Equal(15m, r.Value!.Balance);
        Assert.Equal(5, (await db.Users.AsNoTracking().SingleAsync(u => u.Id == user)).CoinBalance);
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private static WalletService Wallet(AppDbContext db) => new(db, NullLogger<WalletService>.Instance);

    private static ReferralService Referral(AppDbContext db, INotificationService notes) => new(
        new Repository<User>(db), new Repository<Referral>(db), new Repository<CoinsLedger>(db),
        db, notes, Wallet(db), NullLogger<ReferralService>.Instance);

    private static RewardsService Rewards(AppDbContext db) =>
        new(db, Wallet(db), NullLogger<RewardsService>.Instance, Referral(db, new RecordingNotifications()));

    private static CoinConversionService Conversion(AppDbContext db, INotificationService notes) =>
        new(db, Wallet(db), notes, NullLogger<CoinConversionService>.Instance);

    private async Task DeliverRewardsAsync(Guid orderId)
    {
        await using var db = _pg.NewContext();
        await Rewards(db).OnOrderDeliveredAsync(orderId);
    }

    private async Task SetReferralAsync(bool review, string creditOn)
    {
        await _pg.SetConfigAsync("referral_requires_review", review ? "true" : "false");
        await _pg.SetConfigAsync("referral_credit_on", creditOn);
    }

    private async Task SetStatusAsync(Guid orderId, OrderStatus status)
    {
        await using var db = _pg.NewContext();
        var o = await db.Orders.SingleAsync(x => x.Id == orderId);
        o.Status = status;
        if (status == OrderStatus.Delivered) o.DeliveredAt = DateTime.UtcNow;
        await db.SaveChangesAsync();
    }

    private async Task<Guid> NewUserAsync(decimal wallet = 0m, int coins = 0, bool isTest = false)
    {
        await using var db = _pg.NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        db.Users.Add(new User
        {
            Id = u, FirebaseUid = "rr-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Rupee " + tag[..4], ReferralCode = tag[..8].ToUpperInvariant(),
            WalletBalance = wallet, CoinBalance = coins, IsTestCustomer = isTest,
        });
        await db.SaveChangesAsync();
        return u;
    }

    private async Task<(Guid Referrer, Guid Friend)> PairAsync()
    {
        var referrer = await NewUserAsync();
        var friend = await NewUserAsync();
        await using var db = _pg.NewContext();
        var code = (await db.Users.SingleAsync(u => u.Id == referrer)).ReferralCode;
        Assert.True((await Referral(db, new RecordingNotifications()).ApplyReferralCodeAsync(friend, code)).IsSuccess);
        return (referrer, friend);
    }

    private async Task<Guid> NewOrderAsync(Guid userId, OrderStatus status, decimal total, decimal? subTotal = null,
        decimal walletUsed = 0m, bool isTest = false, decimal? careMultiplier = null, (decimal Rupees, int Coins)? golden = null)
    {
        await using var db = _pg.NewContext();
        var addr = new Address { Id = Guid.NewGuid(), UserId = userId, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        var order = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZR-" + Guid.NewGuid().ToString("N")[..12].ToUpperInvariant(),
            UserId = userId, AddressId = addr.Id, Status = status,
            DeliveredAt = status == OrderStatus.Delivered ? DateTime.UtcNow : null,
            SubTotal = subTotal ?? total + walletUsed, TotalAmount = total, WalletDiscount = walletUsed, IsTest = isTest,
            CareCoinMultiplier = careMultiplier,
            IsGoldenHour = golden != null, GoldenHourRupees = golden?.Rupees ?? 0m, GoldenHourCoins = golden?.Coins ?? 0,
        };
        db.Addresses.Add(addr);
        db.Orders.Add(order);
        await db.SaveChangesAsync();
        return order.Id;
    }
}
