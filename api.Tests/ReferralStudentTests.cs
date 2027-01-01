namespace Pezvo.API.Tests;

using System.Security.Cryptography;
using System.Text;
using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Notification;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.DTOs.User;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Mappings;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Application.Validators;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.ExternalServices;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Pure checks: code input, upload type sniffing.</summary>
public class ReferralStudentPureTests
{
    [Theory]
    [InlineData("ab3cd4ef", "AB3CD4EF")]
    [InlineData("  AB3CD4EF ", "AB3CD4EF")]
    [InlineData(null, "")]
    public void Referral_codes_are_trimmed_and_upper_cased(string? input, string expected) =>
        Assert.Equal(expected, ReferralService.NormalizeCode(input));

    [Theory]
    [InlineData(" AB3CD4EF ", true)]
    [InlineData("ab3cd4ef", true)]
    [InlineData("AB3", false)]
    [InlineData("   ", false)]
    public void Referral_validator_checks_the_trimmed_code(string code, bool valid) =>
        Assert.Equal(valid, new ApplyReferralRequestValidator().Validate(new ApplyReferralRequest(code)).IsValid);

    [Fact]
    public void Image_type_comes_from_the_bytes_not_the_label()
    {
        Assert.Equal("image/jpeg", ImageSniff.Detect(new byte[] { 0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10 }));
        Assert.Equal("image/png", ImageSniff.Detect(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0 }));
        Assert.Equal("image/webp", ImageSniff.Detect(Encoding.ASCII.GetBytes("RIFF\0\0\0\0WEBPVP8 ")));
        Assert.Null(ImageSniff.Detect(Encoding.ASCII.GetBytes("<html>not a photo")));
        Assert.Null(ImageSniff.Detect(Array.Empty<byte>()));
    }
}

/// <summary>Share &amp; earn and the student discount against a real Postgres.</summary>
[Collection("pg")]
public class ReferralStudentDbTests
{
    private static readonly Guid SteamPressId = Guid.Parse("60000000-0000-0000-0000-000000000002");
    private static readonly Guid ShirtId = Guid.Parse("70000000-0000-0002-0000-000000000001");
    private readonly PostgresFixture _pg;

    public ReferralStudentDbTests(PostgresFixture pg) => _pg = pg;

    // ── Share & earn ────────────────────────────────────────────────────────

    [Fact]
    public async Task Code_typed_in_lower_case_with_spaces_is_accepted()
    {
        var (referrer, _) = await NewCustomerAsync();
        var (friend, _) = await NewCustomerAsync();
        var code = await CodeOfAsync(referrer);

        await using var db = _pg.NewContext();
        var r = await NewReferralService(db, new RecordingNotifications())
            .ApplyReferralCodeAsync(friend, "  " + code.ToLowerInvariant() + " ");
        Assert.True(r.IsSuccess, r.Error);
        Assert.Equal(code, (await db.Referrals.SingleAsync(x => x.ReferredUserId == friend)).ReferralCode);
    }

    [Fact]
    public async Task Reward_pays_both_sides_once_and_tells_them()
    {
        var (referrer, _) = await NewCustomerAsync();
        var (friend, _) = await NewCustomerAsync();
        await using (var db0 = _pg.NewContext())
            Assert.True((await NewReferralService(db0, new RecordingNotifications())
                .ApplyReferralCodeAsync(friend, await CodeOfAsync(referrer))).IsSuccess);

        var notes = new RecordingNotifications();
        // Automatic mode (the admin check switched off).
        await ReferralSettings.SetRequiresReviewAsync(_pg, "false");
        try
        {
            var orderId = await DeliveredOrderAsync(friend, 400m);
            await using (var db = _pg.NewContext())
                await NewReferralService(db, notes).RewardReferralAsync(friend, orderId);
            // A second delivery (or a retry) pays nothing more.
            await using (var db = _pg.NewContext())
                await NewReferralService(db, notes).RewardReferralAsync(friend);
        }
        finally
        {
            await ReferralSettings.SetRequiresReviewAsync(_pg, "true");
        }

        await using var check = _pg.NewContext();
        Assert.Equal(100m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == friend)).WalletBalance);
        Assert.Equal(1, await check.WalletTransactions.CountAsync(w =>
            (w.UserId == referrer || w.UserId == friend) && w.Type == WalletTxnType.Referral));
        var referral = await check.Referrals.SingleAsync(x => x.ReferredUserId == friend);
        Assert.Equal(ReferralStatus.Completed, referral.Status);
        Assert.Equal(100m, referral.RewardRupees);

        Assert.Single(notes.Sent);
        Assert.Contains(notes.Sent, n => n.UserId == referrer && n.Type == NotificationType.Referral);
    }

    [Fact]
    public async Task Payment_capture_does_not_pay_the_referral()
    {
        var (referrer, _) = await NewCustomerAsync();
        var (friend, addressId) = await NewCustomerAsync();
        await using (var db0 = _pg.NewContext())
            Assert.True((await NewReferralService(db0, new RecordingNotifications())
                .ApplyReferralCodeAsync(friend, await CodeOfAsync(referrer))).IsSuccess);

        Guid orderId;
        var rzpOrder = "order_test_" + Guid.NewGuid().ToString("N")[..10];
        await using (var db = _pg.NewContext())
        {
            var placed = await NewOrderService(db).CreateOrderAsync(friend, Booking(addressId, new OrderItemRequest(SteamPressId, ShirtId, 2)));
            Assert.True(placed.IsSuccess, placed.Error);
            orderId = placed.Value!.Id;
            var o = await db.Orders.SingleAsync(x => x.Id == orderId);
            o.RazorpayOrderId = rzpOrder;
            await db.SaveChangesAsync();
        }

        const string secret = "test-webhook-secret";
        var payload = "{\"event\":\"payment.captured\",\"payload\":{\"payment\":{\"entity\":{\"id\":\"pay_t\",\"order_id\":\"" + rzpOrder + "\"}}}}";
        var sig = Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes(payload))).ToLowerInvariant();
        await using (var db = _pg.NewContext())
        {
            var config = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?> { ["RazorpaySettings:WebhookSecret"] = secret })
                .Build();
            var rzp = new RazorpayService(db, config, new RecordingNotifications(), NullObject<IRealtimePusher>.Create(),
                NullLogger<RazorpayService>.Instance);
            var r = await rzp.HandleWebhookAsync(payload, sig);
            Assert.True(r.IsSuccess, r.Error);
        }

        await using var check = _pg.NewContext();
        Assert.Equal(PaymentStatus.Captured, (await check.Orders.SingleAsync(o => o.Id == orderId)).PaymentStatus);
        Assert.Equal(ReferralStatus.Pending, (await check.Referrals.SingleAsync(x => x.ReferredUserId == friend)).Status);
        Assert.Equal(0m, (await check.Users.SingleAsync(u => u.Id == referrer)).WalletBalance);
    }

    // ── Student discount ────────────────────────────────────────────────────

    [Fact]
    public async Task Rider_recount_keeps_the_student_discount_a_percentage_of_the_bill()
    {
        var (student, addressId) = await NewCustomerAsync(studentVerified: true);
        Guid orderId;
        await using (var db = _pg.NewContext())
        {
            var placed = await NewOrderService(db).CreateOrderAsync(student, Booking(addressId, new OrderItemRequest(SteamPressId, ShirtId, 3)));
            Assert.True(placed.IsSuccess, placed.Error);
            orderId = placed.Value!.Id;
            Assert.Equal(placed.Value.SubTotal * 0.20m, placed.Value.StudentDiscount);
        }

        async Task<OrderDetailDto> RecountAsync(int qty)
        {
            await using var db = _pg.NewContext();
            var r = await NewOrderService(db).UpdateOrderItemsAsync(orderId,
                new List<OrderItemRequest> { new(SteamPressId, ShirtId, qty) });
            Assert.True(r.IsSuccess, r.Error);
            return r.Value!;
        }

        var fewer = await RecountAsync(1);
        Assert.Equal(fewer.SubTotal * 0.20m, fewer.StudentDiscount);
        Assert.Equal(fewer.SubTotal - fewer.StudentDiscount, fewer.TotalAmount);

        var more = await RecountAsync(6);
        Assert.Equal(more.SubTotal * 0.20m, more.StudentDiscount);
        Assert.Equal(more.SubTotal - more.StudentDiscount, more.TotalAmount);
    }

    [Fact]
    public async Task Student_status_flow_submit_approve_revoke()
    {
        var (student, addressId) = await NewCustomerAsync();
        await using (var db = _pg.NewContext())
        {
            var users = NewUserService(db);
            Assert.Equal("None", (await users.GetStudentVerificationStatusAsync(student)).Value!.Status);
            Assert.True((await users.SubmitStudentVerificationAsync(student, new StudentVerifyRequest("https://x/id.jpg"))).IsSuccess);
            Assert.False((await users.SubmitStudentVerificationAsync(student, new StudentVerifyRequest("https://x/id2.jpg"))).IsSuccess);
            var st = (await users.GetStudentVerificationStatusAsync(student)).Value!;
            Assert.Equal("Pending", st.Status);
            Assert.False(st.IsVerified);
        }

        Guid verificationId;
        await using (var db = _pg.NewContext())
        {
            var admin = NewAdminService(db);
            var queue = (await admin.GetStudentVerificationsAsync("Pending")).Value!;
            verificationId = queue.Single(v => v.UserId == student).Id;
            Assert.True((await admin.ReviewStudentVerificationAsync(verificationId, new ReviewStudentVerificationRequest(true, null))).IsSuccess);
        }

        await using (var db = _pg.NewContext())
        {
            Assert.True((await db.Users.SingleAsync(u => u.Id == student)).IsStudentVerified);
            // Verified students can't stack up more requests.
            Assert.False((await NewUserService(db).SubmitStudentVerificationAsync(student, new StudentVerifyRequest("https://x/id3.jpg"))).IsSuccess);
            var preview = await NewOrderService(db).PreviewOrderAsync(student, Booking(addressId, new OrderItemRequest(SteamPressId, ShirtId, 5)));
            Assert.True(preview.IsSuccess, preview.Error);
            Assert.Equal(preview.Value!.SubTotal * 0.20m, preview.Value.StudentDiscount);
        }

        // Rejecting the approved request takes the discount away again.
        await using (var db = _pg.NewContext())
            Assert.True((await NewAdminService(db).ReviewStudentVerificationAsync(verificationId,
                new ReviewStudentVerificationRequest(false, "Graduated"))).IsSuccess);

        await using (var db = _pg.NewContext())
        {
            Assert.False((await db.Users.SingleAsync(u => u.Id == student)).IsStudentVerified);
            var st = (await NewUserService(db).GetStudentVerificationStatusAsync(student)).Value!;
            Assert.Equal("Rejected", st.Status);
            Assert.Equal("Graduated", st.ReviewNote);
            var preview = await NewOrderService(db).PreviewOrderAsync(student, Booking(addressId, new OrderItemRequest(SteamPressId, ShirtId, 5)));
            Assert.Equal(0m, preview.Value!.StudentDiscount);
        }
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private async Task<(Guid UserId, Guid AddressId)> NewCustomerAsync(bool studentVerified = false)
    {
        await using var db = _pg.NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        db.Users.Add(new User
        {
            Id = u, FirebaseUid = "ref-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Ref Customer", ReferralCode = tag[..8].ToUpperInvariant(), IsStudentVerified = studentVerified,
        });
        var a = new Address { Id = Guid.NewGuid(), UserId = u, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        db.Addresses.Add(a);
        await db.SaveChangesAsync();
        return (u, a.Id);
    }

    private async Task<Guid> DeliveredOrderAsync(Guid userId, decimal total)
    {
        await using var db = _pg.NewContext();
        var addr = new Address { Id = Guid.NewGuid(), UserId = userId, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        var order = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZT-" + Guid.NewGuid().ToString("N")[..12].ToUpperInvariant(),
            UserId = userId, AddressId = addr.Id, Status = OrderStatus.Delivered, DeliveredAt = DateTime.UtcNow,
            SubTotal = total, TotalAmount = total,
        };
        db.Addresses.Add(addr);
        db.Orders.Add(order);
        await db.SaveChangesAsync();
        return order.Id;
    }

    private async Task<string> CodeOfAsync(Guid userId)
    {
        await using var db = _pg.NewContext();
        return (await db.Users.SingleAsync(u => u.Id == userId)).ReferralCode;
    }

    private static CreateOrderRequest Booking(Guid addressId, params OrderItemRequest[] items) =>
        new(addressId, null, null, items.ToList(), false, null, 0, IsUrgent: true);

    private static IMapper Mapper() => new MapperConfiguration(c => c.AddProfile<MappingProfile>(), NullLoggerFactory.Instance).CreateMapper();

    private static ReferralService NewReferralService(AppDbContext db, INotificationService notes) => new(
        new Repository<User>(db), new Repository<Referral>(db), new Repository<CoinsLedger>(db),
        db, notes, new WalletService(db, NullLogger<WalletService>.Instance), NullLogger<ReferralService>.Instance);

    private static UserService NewUserService(AppDbContext db) => new(
        new Repository<User>(db), new Repository<Address>(db), new Repository<Order>(db),
        new Repository<StudentVerification>(db), Mapper());

    private static AdminService NewAdminService(AppDbContext db) => new(
        db, new OrderRepository(db), new Repository<User>(db), new Repository<Rider>(db),
        new Repository<OrderAssignment>(db), new Repository<PickupSlot>(db),
        new Repository<StudentVerification>(db), new Repository<Expense>(db), new Repository<RiderPayout>(db),
        new RecordingNotifications(), Mapper(), new ConfigurationBuilder().Build());

    private static OrderService NewOrderService(AppDbContext db) => new(
        new OrderRepository(db),
        new Repository<Service>(db),
        new Repository<GarmentType>(db),
        new Repository<PickupSlot>(db),
        new Repository<User>(db),
        new Repository<CoinsLedger>(db),
        NullObject<IFirestoreService>.Create(),
        NullObject<INotificationService>.Create(),
        NullObject<IReferralService>.Create(),
        NullObject<IRealtimePusher>.Create(),
        new WalletService(db, NullLogger<WalletService>.Instance),
        NullObject<IRewardsService>.Create(),
        db,
        Mapper(),
        new ConfigurationBuilder().Build(),
        NullLogger<OrderService>.Instance,
        new GarmentService(db));
}

/// <summary>Remembers SendNotificationAsync calls; everything else does nothing.</summary>
public class RecordingNotifications : INotificationService
{
    public List<(Guid UserId, string Title, string Body, NotificationType Type)> Sent { get; } = new();

    public Task SendNotificationAsync(Guid userId, string title, string body, NotificationType type, Guid? orderId = null)
    {
        Sent.Add((userId, title, body, type));
        return Task.CompletedTask;
    }

    public Task<Result<PaginatedResponse<NotificationDto>>> GetNotificationsAsync(Guid userId, int page, int pageSize) => throw new NotImplementedException();
    public Task<Result<bool>> MarkAsReadAsync(Guid userId, Guid notificationId) => throw new NotImplementedException();
    public Task<Result<bool>> MarkAllAsReadAsync(Guid userId) => throw new NotImplementedException();
    public Task<Result<bool>> DeleteAsync(Guid userId, Guid notificationId) => throw new NotImplementedException();
    public Task<Result<bool>> DeleteAllAsync(Guid userId) => throw new NotImplementedException();
    public Task<int> BroadcastAsync(string title, string body) => Task.FromResult(0);
    public Task NotifyRidersOfNewJobAsync(Guid orderId, string orderNumber, bool isUrgent, string? area, string? address = null, int itemCount = 0, string careKind = "regular") => Task.CompletedTask;
    public Task<TestAlertResult> SendTestJobAlertAsync(Guid userId) => Task.FromResult(new TestAlertResult(0, 0, new List<string>(), ""));
    public Task NotifyPickupReminderAsync(Guid orderId, string orderNumber, string? area, string title, string body, bool siren, Guid? assignedUserId) => Task.CompletedTask;
    public Task NotifyPickupEscalationAsync(Guid orderId, string orderNumber, string? area) => Task.CompletedTask;
    public Task<List<BroadcastHistoryDto>> GetBroadcastHistoryAsync() => Task.FromResult(new List<BroadcastHistoryDto>());
    public Task<Result<bool>> DeleteBroadcastAsync(DateTime sentAt, string title) => Task.FromResult(Result<bool>.Success(true));
}
