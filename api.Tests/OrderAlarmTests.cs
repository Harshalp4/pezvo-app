namespace Pezvo.API.Tests;

using System.Security.Claims;
using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.DeliverySlots;
using Pezvo.API.Application.Services.Marketing;
using Pezvo.API.Application.Services.OwnerSummary;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.BackgroundServices;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Pure rules: effective alarm, test phones, online-paid, push keys.</summary>
public class OrderAlarmPolicyTests
{
    [Theory]
    [InlineData(OrderAlarmMode.Normal, false, "silent", "ring")]   // real order: always rings
    [InlineData(OrderAlarmMode.Normal, true, "silent", "silent")]  // test order: shop setting
    [InlineData(OrderAlarmMode.Normal, true, "off", "off")]
    [InlineData(OrderAlarmMode.Normal, true, "ring", "ring")]
    [InlineData(OrderAlarmMode.Normal, true, null, "silent")]     // default silent
    [InlineData(OrderAlarmMode.Normal, true, "garbage", "silent")]
    [InlineData(OrderAlarmMode.Silent, false, "ring", "silent")]   // order's own mode wins
    [InlineData(OrderAlarmMode.Off, false, "ring", "off")]
    [InlineData(OrderAlarmMode.Silent, true, "ring", "silent")]
    [InlineData(OrderAlarmMode.Off, true, "silent", "off")]
    public void Effective_alarm_follows_order_mode_then_test_setting(OrderAlarmMode mode, bool isTest, string? testMode, string expected)
        => Assert.Equal(expected, OrderAlarmPolicy.Effective(mode, isTest, testMode));

    [Fact]
    public void Test_phones_are_normalised_to_last_10_digits()
    {
        Assert.Equal(new[] { "9876543210", "9123456780" },
            OrderAlarmPolicy.ParsePhones("+91 98765 43210, 09123456780;\n123, 9876543210"));
        Assert.Equal("9876543210, 9123456780", OrderAlarmPolicy.NormalizePhonesSetting("+919876543210,9123456780"));
        Assert.True(OrderAlarmPolicy.IsTestPhone("+919876543210", "98765 43210"));
        Assert.False(OrderAlarmPolicy.IsTestPhone("+919876543211", "9876543210"));
        Assert.False(OrderAlarmPolicy.IsTestPhone(null, "9876543210"));
    }

    [Fact]
    public void Test_at_creation_for_test_customers_and_listed_phones()
    {
        Assert.True(OrderAlarmPolicy.IsTestAtCreation(new User { Phone = "+911111111111", IsTestCustomer = true }, null));
        Assert.True(OrderAlarmPolicy.IsTestAtCreation(new User { Phone = "+919876543210" }, "9876543210"));
        Assert.False(OrderAlarmPolicy.IsTestAtCreation(new User { Phone = "+919876543210" }, ""));
        Assert.False(OrderAlarmPolicy.IsTestAtCreation(null, "9876543210"));
    }

    [Fact]
    public void Online_paid_means_gateway_payment_captured()
    {
        Assert.True(OrderAlarmPolicy.IsPaidOnline(new Order { PaymentStatus = PaymentStatus.Captured, PaymentMethod = PaymentMethod.Razorpay }));
        Assert.True(OrderAlarmPolicy.IsPaidOnline(new Order { PaymentStatus = PaymentStatus.Captured, RazorpayPaymentId = "pay_1" }));
        Assert.False(OrderAlarmPolicy.IsPaidOnline(new Order { PaymentStatus = PaymentStatus.Captured, PaymentMethod = PaymentMethod.Cash }));
        Assert.False(OrderAlarmPolicy.IsPaidOnline(new Order { PaymentStatus = PaymentStatus.Pending, PaymentMethod = PaymentMethod.Razorpay }));
    }

    [Fact]
    public void Silent_push_uses_quiet_channel_and_carries_keys()
    {
        var silent = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-1", isUrgent: true, "Kalyan", null, 2, "express",
            alarm: new OrderAlarmInfo(OrderAlarmMode.Normal, true, OrderAlarmPolicy.Silent));
        Assert.Equal("quiet_jobs", silent.Channel);
        Assert.False(silent.Loud);
        Assert.Equal("silent", silent.Data["alarmMode"]);
        Assert.Equal("true", silent.Data["isTest"]);

        var normal = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-2", isUrgent: true, "Kalyan", null, 2, "regular");
        Assert.Equal("urgent_jobs", normal.Channel);
        Assert.Equal("ring", normal.Data["alarmMode"]);
        Assert.Equal("false", normal.Data["isTest"]);
    }

    [Fact]
    public void Catalog_has_the_alarm_area_and_shop_operator_defaults()
    {
        var area = Permissions.Catalog.Single(a => a.Name == "Alarms & test orders");
        Assert.Equal(new[] { "alarms.stop_order", "orders.mark_test", "alarms.settings" }, area.Caps.Select(c => c.Key));
        var op = Permissions.OpsRoles.Single(r => r.StaffRole == "Operator");
        Assert.Contains("alarms.stop_order", op.Defaults);
        Assert.Contains("orders.mark_test", op.Defaults);
        Assert.Empty(Permissions.OpsRoles.Single(r => r.StaffRole == "Rider").Defaults);
        Assert.Empty(Permissions.OpsRoles.Single(r => r.StaffRole == "FacilityStaff").Defaults);
        Assert.DoesNotContain("alarms.stop_order", Permissions.TelecallerDefaults);
    }
}

[Collection("pg")]
public class OrderAlarmDbTests
{
    private readonly PostgresFixture _pg;
    public OrderAlarmDbTests(PostgresFixture pg) => _pg = pg;

    private static readonly IReadOnlySet<string> None = new HashSet<string>();
    private static IReadOnlySet<string> P(params string[] keys) => keys.ToHashSet();

    private OrderControlService Svc() => new(_pg.NewContext(), NullLogger<OrderControlService>.Instance);

    private async Task<Order> GetAsync(Guid id)
    {
        await using var db = _pg.NewContext();
        return await db.Orders.AsNoTracking().Include(o => o.User).FirstAsync(o => o.Id == id);
    }

    private async Task UpdateAsync(Guid id, Action<Order> change)
    {
        await using var db = _pg.NewContext();
        var o = await db.Orders.Include(x => x.User).FirstAsync(x => x.Id == id);
        change(o);
        await db.SaveChangesAsync();
    }

    // ── Effective alarm from the DB ──────────────────────────────────────

    [Fact]
    public async Task Resolver_reads_order_mode_and_test_setting()
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await using (var db = _pg.NewContext())
            Assert.Equal("ring", (await new OrderAlarmResolver(db).ForOrderAsync(o.OrderId)).Effective);

        await UpdateAsync(o.OrderId, x => x.IsTest = true);
        await _pg.SetConfigAsync(OrderAlarmPolicy.TestModeKey, "off");
        await using (var db = _pg.NewContext())
            Assert.Equal("off", (await new OrderAlarmResolver(db).ForOrderAsync(o.OrderId)).Effective);

        await UpdateAsync(o.OrderId, x => x.AlarmMode = OrderAlarmMode.Silent);
        await using (var db = _pg.NewContext())
        {
            var info = await new OrderAlarmResolver(db).ForOrderAsync(o.OrderId);
            Assert.Equal("silent", info.Effective);
            Assert.True(info.IsTest);
        }
        await _pg.SetConfigAsync(OrderAlarmPolicy.TestModeKey, "silent");
    }

    // ── Permissions (server-enforced) ────────────────────────────────────

    [Fact]
    public async Task Stopping_an_alarm_needs_the_permission_and_records_who_and_why()
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed);

        var denied = await Svc().SetAlarmAsync(o.OrderId, o.StaffId, P("orders.edit", "orders.mark_test"), new("Off", "testing"));
        Assert.Equal(403, denied.StatusCode);
        Assert.Equal(OrderAlarmMode.Normal, (await GetAsync(o.OrderId)).AlarmMode);

        var ok = await Svc().SetAlarmAsync(o.OrderId, o.StaffId, P(Permissions.AlarmsStopOrder), new("off", "  testing app  "));
        Assert.True(ok.IsSuccess);
        Assert.Equal("Off", ok.Value!.AlarmMode);
        Assert.Equal("off", ok.Value.EffectiveAlarm);
        var saved = await GetAsync(o.OrderId);
        Assert.Equal(OrderAlarmMode.Off, saved.AlarmMode);
        Assert.Equal("Test Staff", saved.AlarmChangedBy);
        Assert.Equal("testing app", saved.AlarmReason);
        Assert.NotNull(saved.AlarmChangedAt);

        Assert.True((await Svc().SetAlarmAsync(o.OrderId, o.StaffId, P("*"), new("Normal"))).IsSuccess);
        Assert.Null((await GetAsync(o.OrderId)).AlarmReason);
        Assert.False((await Svc().SetAlarmAsync(o.OrderId, o.StaffId, P("*"), new("loud"))).IsSuccess);
    }

    [Fact]
    public async Task Marking_test_needs_the_permission_and_refuses_online_paid_orders()
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        Assert.Equal(403, (await Svc().SetTestAsync(o.OrderId, o.StaffId, P(Permissions.AlarmsStopOrder), new(true))).StatusCode);

        Assert.True((await Svc().SetTestAsync(o.OrderId, o.StaffId, P(Permissions.OrdersMarkTest), new(true))).IsSuccess);
        Assert.True((await GetAsync(o.OrderId)).IsTest);

        var paid = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(paid.OrderId, x => { x.PaymentStatus = PaymentStatus.Captured; x.PaymentMethod = PaymentMethod.Razorpay; });
        var refused = await Svc().SetTestAsync(paid.OrderId, paid.StaffId, P("*"), new(true));
        Assert.False(refused.IsSuccess);
        Assert.Equal(400, refused.StatusCode);
        Assert.Contains("paid online", refused.Error);
        Assert.False((await GetAsync(paid.OrderId)).IsTest);
    }

    [Fact]
    public async Task Test_customer_marks_open_orders_and_needs_the_permission()
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        var customerId = (await GetAsync(o.OrderId)).UserId;
        Assert.Equal(403, (await Svc().SetCustomerTestAsync(customerId, o.StaffId, None, new(true))).StatusCode);

        var r = await Svc().SetCustomerTestAsync(customerId, o.StaffId, P(Permissions.OrdersMarkTest), new(true));
        Assert.True(r.IsSuccess);
        Assert.Equal(1, r.Value!.OpenOrdersMarked);
        var saved = await GetAsync(o.OrderId);
        Assert.True(saved.IsTest);
        Assert.True(saved.User.IsTestCustomer);
    }

    [Fact]
    public async Task Bulk_cancel_needs_mark_test_and_update_status()
    {
        var (orders, rec) = Recorder.Create<IOrderService>();
        var denied = await Svc().CancelAllTestOrdersAsync(Guid.NewGuid(), P(Permissions.OrdersMarkTest), orders);
        Assert.Equal(403, denied.StatusCode);
        Assert.Empty(rec.Calls);

        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(o.OrderId, x => x.IsTest = true);
        rec.Reply = (m, _) => m == nameof(IOrderService.UpdateOrderStatusAsync)
            ? Task.FromResult(Result<Application.DTOs.Order.OrderDetailDto>.Failure("nope")) : null;
        var r = await Svc().CancelAllTestOrdersAsync(Guid.NewGuid(), P(Permissions.OrdersMarkTest, "orders.edit"), orders);
        Assert.True(r.IsSuccess);
        Assert.Contains(rec.Calls, c => c.Method == nameof(IOrderService.UpdateOrderStatusAsync)
            && (Guid)c.Args[0]! == o.OrderId && (string)c.Args[1]! == "Cancelled");
    }

    [Fact]
    public async Task Ops_logins_get_their_staff_role_permissions()
    {
        await using var db = _pg.NewContext();
        var rbac = new RbacService(db, new ConfigurationBuilder().Build(), NullLogger<RbacService>.Instance);
        var resolver = new PermissionResolver(rbac);
        ClaimsPrincipal Who(params Claim[] claims) => new(new ClaimsIdentity(claims, "test"));

        var op = await resolver.ForAsync(Who(new Claim(ClaimTypes.Role, "Operator"), new Claim(ClaimTypes.Role, "Rider"),
            new Claim(ClaimTypes.Role, "FacilityStaff")));
        Assert.Contains(Permissions.AlarmsStopOrder, op);
        Assert.Contains(Permissions.OrdersMarkTest, op);

        var rider = Who(new Claim(ClaimTypes.Role, "Rider"));
        Assert.False(await resolver.HasAsync(rider, Permissions.AlarmsStopOrder));
        Assert.False(await resolver.HasAsync(Who(new Claim(ClaimTypes.Role, "Customer")), Permissions.AlarmsStopOrder));
        Assert.True(await resolver.HasAsync(Who(new Claim("perm", "*")), Permissions.AlarmsSettings));

        // The owner ticks it for riders on the Roles page → riders get it.
        var roles = await rbac.GetRolesAsync();
        roles.Single(r => r.OpsRole == "Rider").Permissions.Add(Permissions.AlarmsStopOrder);
        await rbac.SaveRolesAsync(roles);
        Assert.True(await new PermissionResolver(rbac).HasAsync(rider, Permissions.AlarmsStopOrder));
        // Ops roles never let anyone into the admin panel.
        Assert.All((await rbac.GetRolesAsync()).Where(r => r.OpsRole != null), r => Assert.Empty(r.Emails));

        roles = await rbac.GetRolesAsync();
        roles.Single(r => r.OpsRole == "Rider").Permissions.Clear();
        await rbac.SaveRolesAsync(roles);
    }

    // ── Exclusions ───────────────────────────────────────────────────────

    private AdminService Admin(Pezvo.API.Infrastructure.Data.AppDbContext db) => new(db, new OrderRepository(db),
        new Repository<User>(db), new Repository<Rider>(db), new Repository<OrderAssignment>(db), new Repository<PickupSlot>(db),
        new Repository<StudentVerification>(db), new Repository<Expense>(db), new Repository<RiderPayout>(db),
        Recorder.Create<INotificationService>().Proxy, null!, new ConfigurationBuilder().Build());

    [Fact]
    public async Task Test_orders_are_left_out_of_revenue()
    {
        decimal before, beforeDash;
        await using (var db = _pg.NewContext())
        {
            before = (await Admin(db).GetPnlAsync(7)).Value!.TotalRevenue;
            beforeDash = (await Admin(db).GetDashboardAsync()).Value!.TotalRevenue;
        }

        var test = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(test.OrderId, x => { x.IsTest = true; x.PaymentStatus = PaymentStatus.Captured; x.TotalAmount = 777m; });
        var real = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(real.OrderId, x => { x.PaymentStatus = PaymentStatus.Captured; x.TotalAmount = 100m; });

        await using (var db = _pg.NewContext())
        {
            Assert.Equal(before + 100m, (await Admin(db).GetPnlAsync(7)).Value!.TotalRevenue);
            Assert.Equal(beforeDash + 100m, (await Admin(db).GetDashboardAsync()).Value!.TotalRevenue);
            var list = (await Admin(db).GetOrdersAsync(1, 100, test.OrderNumber, null, null, "all", null, null, test: true)).Value!;
            Assert.Single(list.Orders.Items);
            Assert.True(list.Orders.Items[0].IsTest);
            Assert.Empty((await Admin(db).GetOrdersAsync(1, 100, test.OrderNumber, null, null, "all", null, null, test: false)).Value!.Orders.Items);
        }
    }

    [Fact]
    public async Task Test_orders_are_left_out_of_the_morning_summary()
    {
        var clock = new FakeClock(Ist.ToUtc(new DateOnly(2036, 4, 10), new TimeOnly(8, 30)));
        var today = new DateOnly(2036, 4, 10);
        var test = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(test.OrderId, x => { x.IsTest = true; x.PickupDate = today; });
        var real = await _pg.SeedOrderAsync(OrderStatus.Confirmed);
        await UpdateAsync(real.OrderId, x => x.PickupDate = today);

        await using (var db = _pg.NewContext())
        {
            await db.AppConfigs.Where(c => c.Key == DailySummarySender.LastSentKey || c.Key == DailySummarySender.EmailKey)
                .ExecuteDeleteAsync();
            var attention = await new AttentionService(db, clock).GetAsync();
            var ids = attention.Sections.SelectMany(s => s.Items).Select(i => i.OrderId).ToList();
            Assert.Contains(real.OrderId, ids);
            Assert.DoesNotContain(test.OrderId, ids);
        }

        var (email, rec) = Recorder.Create<IEmailSender>();
        rec.Reply = (m, _) => m == nameof(IEmailSender.SendAsync) ? Task.FromResult(true) : null;
        await using (var db = _pg.NewContext())
        {
            var cfg = new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Business:SupportEmail"] = "owner@example.com" }).Build();
            Assert.True(await new DailySummarySender(db, new AttentionService(db, clock), email, cfg, clock).RunOnceAsync());
        }
        var html = rec.Calls.Where(c => c.Method == nameof(IEmailSender.SendAsync)).Select(c => (string)c.Args[2]!).Single();
        // The email lists the first few rows per section (the shared test DB
        // has many), so only the absence of the test order is checked here;
        // the full list it's built from is checked above.
        Assert.DoesNotContain(test.OrderNumber, html);
    }

    [Fact]
    public async Task Test_orders_and_customers_are_left_out_of_marketing_sources()
    {
        var at = new DateTime(2037, 3, 3, 6, 0, 0, DateTimeKind.Utc);
        async Task<Guid> Customer(bool isTest)
        {
            await using var db = _pg.NewContext();
            var tag = Guid.NewGuid().ToString("N");
            var u = new User { Id = Guid.NewGuid(), FirebaseUid = "al-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
                ReferralCode = tag[..8].ToUpperInvariant(), CreatedAt = at, IsTestCustomer = isTest };
            db.Users.Add(u);
            await db.SaveChangesAsync();
            return u.Id;
        }
        async Task OrderFor(Guid userId, decimal total, bool isTest)
        {
            await using var db = _pg.NewContext();
            var addr = new Address { Id = Guid.NewGuid(), UserId = userId, Label = "Home", AddressLine1 = "1 Rd", City = "Kalyan", Pincode = "421204" };
            db.Addresses.Add(addr);
            db.Orders.Add(new Order { Id = Guid.NewGuid(), OrderNumber = "PZA-" + Guid.NewGuid().ToString("N")[..12].ToUpperInvariant(),
                UserId = userId, AddressId = addr.Id, Status = OrderStatus.Delivered, TotalAmount = total, SubTotal = total,
                CreatedAt = at.AddDays(1), IsTest = isTest });
            await db.SaveChangesAsync();
        }
        var real = await Customer(false);
        await OrderFor(real, 500m, false);
        await OrderFor(real, 200m, true);              // a test order of a real customer
        var tester = await Customer(true);
        await OrderFor(tester, 300m, false);           // test customer: left out entirely

        var r = await new MarketingService(_pg.NewContext(), "s").GetSourcesReportAsync(
            new DateOnly(2037, 3, 1), new DateOnly(2037, 3, 7), new DateTime(2037, 4, 1, 0, 0, 0, DateTimeKind.Utc));
        Assert.Equal(1, r.Totals.Signups);
        Assert.Equal(1, r.Totals.FirstOrders);
        Assert.Equal(0, r.Totals.RepeatCustomers);
        Assert.Equal(500m, r.Totals.Revenue);
    }

    [Fact]
    public async Task No_rider_accepted_escalation_skips_test_orders_unless_they_ring()
    {
        await _pg.SetConfigAsync(PickupNoAcceptWorker.MinutesKey, "5");
        var now = DateTime.UtcNow;
        async Task<SeededOrder> Stuck(Action<Order> tweak)
        {
            var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed, ("Wash + Iron", "clothes", "Shirt", 1));
            await UpdateAsync(o.OrderId, x => { x.CreatedAt = now.AddMinutes(-10); x.IsUrgent = true; tweak(x); });
            return o;
        }
        var test = await Stuck(x => x.IsTest = true);
        var off = await Stuck(x => x.AlarmMode = OrderAlarmMode.Off);
        var real = await Stuck(_ => { });

        await _pg.SetConfigAsync(OrderAlarmPolicy.TestModeKey, "silent");
        List<string> alerted;
        await using (var db = _pg.NewContext())
            alerted = await PickupNoAcceptWorker.RunOnceAsync(db, new StaffAlerts(), null, now);
        Assert.Contains(real.OrderNumber, alerted);
        Assert.DoesNotContain(test.OrderNumber, alerted);
        Assert.DoesNotContain(off.OrderNumber, alerted);

        await _pg.SetConfigAsync(OrderAlarmPolicy.TestModeKey, "ring");
        await using (var db = _pg.NewContext())
            alerted = await PickupNoAcceptWorker.RunOnceAsync(db, new StaffAlerts(), null, now);
        Assert.Contains(test.OrderNumber, alerted);
        Assert.DoesNotContain(off.OrderNumber, alerted);
        await _pg.SetConfigAsync(OrderAlarmPolicy.TestModeKey, "silent");
    }
}
