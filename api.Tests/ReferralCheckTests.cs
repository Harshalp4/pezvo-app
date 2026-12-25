namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Mobile number rules used by the referral pre-checks.</summary>
public class ReferralCheckPureTests
{
    [Theory]
    [InlineData("+919876543210", "9876543210")]
    [InlineData("+91 98765 43210", "9876543210")]
    [InlineData("919876543210", "9876543210")]
    [InlineData("09876543210", "9876543210")]
    [InlineData("98765-43210", "9876543210")]
    [InlineData("6000000001", "6000000001")]
    [InlineData("5876543210", null)]   // must start 6-9
    [InlineData("987654321", null)]    // 9 digits
    [InlineData("+1 415 555 0100", null)]
    [InlineData("98765abc10", null)]
    [InlineData("", null)]
    [InlineData(null, null)]
    public void Indian_mobile_is_normalised_to_ten_digits(string? input, string? expected) =>
        Assert.Equal(expected, ReferralService.NormalizeIndianMobile(input));

    [Fact]
    public void Masked_phone_keeps_only_the_ends()
    {
        Assert.Equal("+91 98•••••210", ReferralService.MaskPhone("+919876543210"));
        Assert.Equal("", ReferralService.MaskPhone(""));
    }
}

/// <summary>Referral reward waits for an admin check of the friend's number.</summary>
[Collection("pg")]
public class ReferralCheckDbTests
{
    private readonly PostgresFixture _pg;
    public ReferralCheckDbTests(PostgresFixture pg) => _pg = pg;

    [Fact]
    public async Task Delivery_moves_the_referral_to_awaiting_check_and_pays_nothing()
    {
        var (referrer, friend) = await ReferredPairAsync();
        var orderId = await DeliveredOrderAsync(friend);
        var notes = new RecordingNotifications();

        await using (var db = _pg.NewContext())
            await Service(db, notes).RewardReferralAsync(friend, orderId);
        // Another delivery changes nothing.
        await using (var db = _pg.NewContext())
            await Service(db, notes).RewardReferralAsync(friend, Guid.NewGuid());

        await using var check = _pg.NewContext();
        var r = await check.Referrals.SingleAsync(x => x.ReferredUserId == friend);
        Assert.Equal(ReferralStatus.AwaitingCheck, r.Status);
        Assert.Equal(orderId, r.FirstOrderId);
        Assert.NotNull(r.AwaitingCheckSince);
        Assert.Equal(0, r.CoinsEarned);
        Assert.Equal(100m, r.RewardRupees);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == friend)).WalletBalance);
        Assert.Empty(notes.Sent);

        // The customer app sees it as waiting; the admin list has it with the order.
        var history = (await Service(check, notes).GetReferralHistoryAsync(referrer)).Value!;
        Assert.Equal("AwaitingCheck", history.Single().Status);
        Assert.Equal("waiting_check", history.Single().RewardStatus);
        var list = (await Service(check, notes).GetReferralsForCheckAsync(null, showFullPhone: true)).Value!;
        var row = list.Single(x => x.Id == r.Id);
        Assert.StartsWith("PZT-", row.FirstOrderNumber);
        Assert.NotNull(row.FirstOrderDeliveredAt);
        Assert.True(await Service(check, notes).CountAwaitingCheckAsync() >= 1);
    }

    [Fact]
    public async Task Approve_pays_both_sides_exactly_once()
    {
        var (referrer, friend) = await ReferredPairAsync();
        var referralId = await AwaitingCheckAsync(friend);
        var admin = Guid.NewGuid();
        var notes = new RecordingNotifications();

        await using (var db = _pg.NewContext())
            Assert.True((await Service(db, notes).ApproveReferralAsync(referralId, admin)).IsSuccess);
        await using (var db = _pg.NewContext())
            Assert.False((await Service(db, notes).ApproveReferralAsync(referralId, admin)).IsSuccess);
        await using (var db = _pg.NewContext())
            Assert.False((await Service(db, notes).RejectReferralAsync(referralId, admin, "Too late")).IsSuccess);

        await using var check = _pg.NewContext();
        // Only the person who shared the code is paid: ₹100 Pezvo Cash, once.
        Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == friend)).WalletBalance);
        Assert.Equal(1, await check.WalletTransactions.CountAsync(w =>
            (w.UserId == referrer || w.UserId == friend) && w.Type == WalletTxnType.Referral));
        Assert.Equal(0, (await check.Users.SingleAsync(u => u.Id == referrer)).CoinBalance);
        var r = await check.Referrals.SingleAsync(x => x.Id == referralId);
        Assert.Equal(ReferralStatus.Completed, r.Status);
        Assert.Equal(100m, r.RewardRupees);
        Assert.NotNull(r.CreditedAt);
        Assert.Equal(admin, r.CheckedByUserId);
        Assert.NotNull(r.CheckedAt);
        Assert.Single(notes.Sent);
        Assert.Contains(notes.Sent, n => n.UserId == referrer && n.Type == NotificationType.Referral);
    }

    [Fact]
    public async Task Approve_only_works_on_referrals_waiting_for_a_check()
    {
        var (_, friend) = await ReferredPairAsync();
        await using var db = _pg.NewContext();
        var id = (await db.Referrals.SingleAsync(x => x.ReferredUserId == friend)).Id;
        Assert.False((await Service(db, new RecordingNotifications()).ApproveReferralAsync(id, Guid.NewGuid())).IsSuccess);
        Assert.Equal(ReferralStatus.Pending, (await db.Referrals.AsNoTracking().SingleAsync(x => x.Id == id)).Status);
    }

    [Fact]
    public async Task Reject_needs_a_reason_pays_nothing_and_tells_both_why()
    {
        var (referrer, friend) = await ReferredPairAsync();
        var referralId = await AwaitingCheckAsync(friend);
        var admin = Guid.NewGuid();
        var notes = new RecordingNotifications();

        await using (var db = _pg.NewContext())
        {
            Assert.False((await Service(db, notes).RejectReferralAsync(referralId, admin, "  ")).IsSuccess);
            Assert.False((await Service(db, notes).RejectReferralAsync(referralId, admin, null)).IsSuccess);
        }
        await using (var db = _pg.NewContext())
            Assert.True((await Service(db, notes).RejectReferralAsync(referralId, admin, " Same person as the referrer ")).IsSuccess);
        // Approving afterwards does nothing.
        await using (var db = _pg.NewContext())
            Assert.False((await Service(db, notes).ApproveReferralAsync(referralId, admin)).IsSuccess);

        await using var check = _pg.NewContext();
        var r = await check.Referrals.SingleAsync(x => x.Id == referralId);
        Assert.Equal(ReferralStatus.Rejected, r.Status);
        Assert.Equal("Same person as the referrer", r.RejectionReason);
        Assert.Equal(admin, r.CheckedByUserId);
        Assert.Equal(0, r.CoinsEarned);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == friend)).WalletBalance);
        Assert.Equal(0, await check.CoinsLedgers.CountAsync(l => l.UserId == referrer || l.UserId == friend));

        // The friend had no reward of their own, so only the referrer is told.
        Assert.Single(notes.Sent);
        Assert.All(notes.Sent, n => Assert.Contains("Same person as the referrer", n.Body));
        Assert.Contains(notes.Sent, n => n.UserId == referrer);

        var history = (await Service(check, notes).GetReferralHistoryAsync(referrer)).Value!.Single();
        Assert.Equal("Rejected", history.Status);
        Assert.Equal("Same person as the referrer", history.RejectionReason);
        Assert.Equal("rejected", history.RewardStatus);
    }

    [Fact]
    public async Task Setting_off_pays_automatically_on_delivery()
    {
        var (referrer, friend) = await ReferredPairAsync();
        var orderId = await DeliveredOrderAsync(friend);
        await ReferralSettings.SetRequiresReviewAsync(_pg, "false");
        try
        {
            await using (var db = _pg.NewContext())
                await Service(db, new RecordingNotifications()).RewardReferralAsync(friend, orderId);
        }
        finally
        {
            await ReferralSettings.SetRequiresReviewAsync(_pg, "true");
        }

        await using var check = _pg.NewContext();
        var r = await check.Referrals.SingleAsync(x => x.ReferredUserId == friend);
        Assert.Equal(ReferralStatus.Completed, r.Status);
        Assert.Null(r.CheckedByUserId);
        Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
    }

    [Fact]
    public async Task Flags_same_number_as_referrer_and_same_phone()
    {
        var mobile = RandomMobile();
        var token = "fcm-" + Guid.NewGuid().ToString("N");
        var referrer = await NewUserAsync("+91" + mobile, token);
        // Same number typed differently, and signed in on the referrer's phone.
        var friend = await NewUserAsync("0" + mobile, token);
        var id = await ApplyAndAwaitAsync(referrer, friend);

        var codes = await FlagsAsync(id);
        Assert.Contains("same_as_referrer", codes);
        Assert.Contains("same_device", codes);
        Assert.DoesNotContain("phone_invalid", codes);
        Assert.DoesNotContain("phone_used_elsewhere", codes);
    }

    [Fact]
    public async Task Flags_number_on_another_account_or_referral()
    {
        var mobile = RandomMobile();
        var other = await NewUserAsync("+91" + mobile);
        var otherReferrer = await NewUserAsync("+91" + RandomMobile());
        await ApplyAndAwaitAsync(otherReferrer, other);

        var referrer = await NewUserAsync("+91" + RandomMobile());
        var friend = await NewUserAsync(mobile);
        var id = await ApplyAndAwaitAsync(referrer, friend);

        var codes = await FlagsAsync(id);
        Assert.Equal(new[] { "phone_used_elsewhere" }, codes);
    }

    [Fact]
    public async Task Flags_missing_and_invalid_numbers_and_clean_referrals()
    {
        var referrer = await NewUserAsync("+91" + RandomMobile());
        var noPhone = await NewUserAsync("");
        var badPhone = await NewUserAsync("+9112345");
        var clean = await NewUserAsync("+91" + RandomMobile());

        Assert.Equal(new[] { "phone_missing" }, await FlagsAsync(await ApplyAndAwaitAsync(referrer, noPhone)));
        Assert.Equal(new[] { "phone_invalid" }, await FlagsAsync(await ApplyAndAwaitAsync(referrer, badPhone)));
        Assert.Empty(await FlagsAsync(await ApplyAndAwaitAsync(referrer, clean)));
    }

    [Fact]
    public async Task Admin_list_masks_the_phone_unless_allowed()
    {
        var referrer = await NewUserAsync("+91" + RandomMobile());
        var mobile = RandomMobile();
        var friend = await NewUserAsync("+91" + mobile);
        var id = await ApplyAndAwaitAsync(referrer, friend);

        await using var db = _pg.NewContext();
        var svc = Service(db, new RecordingNotifications());
        var full = (await svc.GetReferralsForCheckAsync("AwaitingCheck", true)).Value!.Single(x => x.Id == id);
        var masked = (await svc.GetReferralsForCheckAsync("AwaitingCheck", false)).Value!.Single(x => x.Id == id);
        Assert.Equal("+91" + mobile, full.FriendPhone);
        Assert.DoesNotContain(mobile, masked.FriendPhone);
        Assert.EndsWith(mobile[7..], masked.FriendPhone);
        Assert.False((await svc.GetReferralsForCheckAsync("nonsense", true)).IsSuccess);
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private static string RandomMobile() => Random.Shared.NextInt64(6000000000, 9999999999).ToString();

    private static ReferralService Service(AppDbContext db, INotificationService notes) => new(
        new Repository<User>(db), new Repository<Referral>(db), new Repository<CoinsLedger>(db),
        db, notes, new WalletService(db, NullLogger<WalletService>.Instance), NullLogger<ReferralService>.Instance);

    private async Task<Guid> NewUserAsync(string phone, string? fcmToken = null)
    {
        await using var db = _pg.NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        db.Users.Add(new User
        {
            Id = u, FirebaseUid = "chk-" + tag, Phone = phone, Name = "Check " + tag[..4],
            ReferralCode = tag[..8].ToUpperInvariant(), FcmToken = fcmToken,
        });
        await db.SaveChangesAsync();
        return u;
    }

    private async Task<(Guid Referrer, Guid Friend)> ReferredPairAsync()
    {
        var referrer = await NewUserAsync("+91" + RandomMobile());
        var friend = await NewUserAsync("+91" + RandomMobile());
        await ApplyAsync(referrer, friend);
        return (referrer, friend);
    }

    private async Task ApplyAsync(Guid referrer, Guid friend)
    {
        await using var db = _pg.NewContext();
        var code = (await db.Users.SingleAsync(u => u.Id == referrer)).ReferralCode;
        var r = await Service(db, new RecordingNotifications()).ApplyReferralCodeAsync(friend, code);
        Assert.True(r.IsSuccess, r.Error);
    }

    private async Task<Guid> ApplyAndAwaitAsync(Guid referrer, Guid friend)
    {
        await ApplyAsync(referrer, friend);
        return await AwaitingCheckAsync(friend);
    }

    private async Task<Guid> AwaitingCheckAsync(Guid friend)
    {
        var orderId = await DeliveredOrderAsync(friend);
        await using var db = _pg.NewContext();
        await Service(db, new RecordingNotifications()).RewardReferralAsync(friend, orderId);
        var r = await db.Referrals.AsNoTracking().SingleAsync(x => x.ReferredUserId == friend);
        Assert.Equal(ReferralStatus.AwaitingCheck, r.Status);
        return r.Id;
    }

    private async Task<Guid> DeliveredOrderAsync(Guid userId)
    {
        await using var db = _pg.NewContext();
        var addr = new Address { Id = Guid.NewGuid(), UserId = userId, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        var order = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZT-" + Guid.NewGuid().ToString("N")[..12].ToUpperInvariant(),
            UserId = userId, AddressId = addr.Id, Status = OrderStatus.Delivered, DeliveredAt = DateTime.UtcNow,
            SubTotal = 400m, TotalAmount = 400m,
        };
        db.Addresses.Add(addr);
        db.Orders.Add(order);
        await db.SaveChangesAsync();
        return order.Id;
    }

    private async Task<string[]> FlagsAsync(Guid referralId)
    {
        await using var db = _pg.NewContext();
        var list = (await Service(db, new RecordingNotifications()).GetReferralsForCheckAsync("all", true)).Value!;
        return list.Single(x => x.Id == referralId).Flags.Select(f => f.Code).ToArray();
    }
}

public static class ReferralSettings
{
    public static async Task SetRequiresReviewAsync(PostgresFixture pg, string value)
    {
        await using var db = pg.NewContext();
        var row = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == "referral_requires_review");
        if (row == null)
            db.AppConfigs.Add(new AppConfig { Id = Guid.NewGuid(), Key = "referral_requires_review", Value = value, IsActive = true });
        else row.Value = value;
        await db.SaveChangesAsync();
    }
}
