namespace Pezvo.API.Tests;

using System.Reflection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.DeliverySlots;
using Pezvo.API.Application.Services.OwnerSummary;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

/// <summary>Fixed clock for the time-based rules.</summary>
public sealed class FakeClock : TimeProvider
{
    public DateTime UtcNow { get; set; }
    public FakeClock(DateTime utc) => UtcNow = DateTime.SpecifyKind(utc, DateTimeKind.Utc);
    public override DateTimeOffset GetUtcNow() => new(UtcNow);
}

/// <summary>Records every call on any interface (survives new interface members).</summary>
public class Recorder : DispatchProxy
{
    public List<(string Method, object?[] Args)> Calls { get; } = new();
    public Func<string, object?[], object?>? Reply { get; set; }

    protected override object? Invoke(MethodInfo? m, object?[]? args)
    {
        args ??= Array.Empty<object?>();
        Calls.Add((m!.Name, args));
        var custom = Reply?.Invoke(m.Name, args);
        if (custom != null) return custom;
        var rt = m.ReturnType;
        if (rt == typeof(Task)) return Task.CompletedTask;
        if (rt.IsGenericType && rt.GetGenericTypeDefinition() == typeof(Task<>))
        {
            var inner = rt.GetGenericArguments()[0];
            var value = inner.IsValueType ? Activator.CreateInstance(inner) : null;
            return typeof(Task).GetMethod(nameof(Task.FromResult))!.MakeGenericMethod(inner).Invoke(null, new[] { value });
        }
        return rt.IsValueType ? Activator.CreateInstance(rt) : null;
    }

    public static (T Proxy, Recorder Rec) Create<T>() where T : class
    {
        var p = DispatchProxy.Create<T, Recorder>();
        return (p, (Recorder)(object)p);
    }
}

public class DeliveryRuleTests
{
    private static readonly PickupSlot Morning = new() { Id = Guid.NewGuid(), StartTime = new(8, 0), EndTime = new(10, 0), MaxOrders = 5 };

    [Fact]
    public void Earliest_is_pickup_slot_end_plus_standard_hours()
    {
        var now = Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(7, 0));
        var o = new Order { Status = OrderStatus.Confirmed, PickupDate = new DateOnly(2026, 12, 21) };
        var e = DeliverySlotService.EarliestReadyUtc(o, Morning, 48, 24, now);
        Assert.Equal(Ist.ToUtc(new DateOnly(2026, 12, 23), new TimeOnly(10, 0)), e);
    }

    [Fact]
    public void Express_and_care_level_hours_shorten_or_override()
    {
        var now = Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(7, 0));
        var express = new Order { Status = OrderStatus.Confirmed, PickupDate = new DateOnly(2026, 12, 21), IsExpressDelivery = true };
        Assert.Equal(Ist.ToUtc(new DateOnly(2026, 12, 22), new TimeOnly(10, 0)),
            DeliverySlotService.EarliestReadyUtc(express, Morning, 48, 24, now));
        var premium = new Order { Status = OrderStatus.Confirmed, PickupDate = new DateOnly(2026, 12, 21), CareTurnaroundHours = 72 };
        Assert.Equal(Ist.ToUtc(new DateOnly(2026, 12, 24), new TimeOnly(10, 0)),
            DeliverySlotService.EarliestReadyUtc(premium, Morning, 48, 24, now));
    }

    [Fact]
    public void Real_pickup_time_wins_and_ready_orders_can_go_now()
    {
        var now = new DateTime(2026, 12, 20, 6, 0, 0, DateTimeKind.Utc);
        var picked = new Order { Status = OrderStatus.InProcess, PickupDate = new DateOnly(2026, 12, 18), PickupCompletedAt = now.AddHours(-10) };
        Assert.Equal(now.AddHours(38), DeliverySlotService.EarliestReadyUtc(picked, Morning, 48, 24, now));
        var ready = new Order { Status = OrderStatus.ReadyForDelivery, PickupCompletedAt = now.AddHours(-10) };
        Assert.Equal(now, DeliverySlotService.EarliestReadyUtc(ready, Morning, 48, 24, now));
        var late = new Order { Status = OrderStatus.InProcess, PickupCompletedAt = now.AddDays(-5) };
        Assert.Equal(now, DeliverySlotService.EarliestReadyUtc(late, Morning, 48, 24, now));
    }

    [Fact]
    public void Ready_push_asks_for_a_time_unless_a_future_slot_is_chosen()
    {
        var now = Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(9, 0));
        var none = new Order { OrderNumber = "PZ1" };
        Assert.Contains("pick a delivery time", DeliverySlotService.ReadyMessage(none, null, now).Title);

        var chosen = new Order { OrderNumber = "PZ1", DeliveryDate = new DateOnly(2026, 12, 21), DeliverySlotId = Morning.Id };
        var (title, body) = DeliverySlotService.ReadyMessage(chosen, Morning, now);
        Assert.Equal("Your clothes are ready", title);
        Assert.Contains("Mon 21 Dec, 8:00 AM – 10:00 AM", body);

        var past = new Order { OrderNumber = "PZ1", DeliveryDate = new DateOnly(2026, 12, 19), DeliverySlotId = Morning.Id };
        Assert.Contains("pick a delivery time", DeliverySlotService.ReadyMessage(past, Morning, now).Title);
    }

    [Fact]
    public void Customer_can_change_until_out_for_delivery_staff_until_done()
    {
        Assert.True(DeliverySlotService.CustomerCanChange(OrderStatus.ReadyForDelivery));
        Assert.False(DeliverySlotService.CustomerCanChange(OrderStatus.OutForDelivery));
        Assert.True(DeliverySlotService.StaffCanChange(OrderStatus.OutForDelivery));
        Assert.False(DeliverySlotService.StaffCanChange(OrderStatus.Delivered));
    }

    [Fact]
    public void Care_promises_use_admin_text_then_defaults_and_express_time()
    {
        Assert.Equal(CarePromises.Premium, CarePromises.For("premium", null, null, null));
        Assert.Equal("Steam press and hangers", CarePromises.For("Premium", "• Steam press and hangers\nmore", null, null));
        Assert.Equal(CarePromises.Regular, CarePromises.For("regular", "  ", null, null));
        Assert.Null(CarePromises.For(null, "x", null, null));
        var by = Ist.ToUtc(new DateOnly(2026, 12, 22), new TimeOnly(18, 0));
        Assert.Equal("Ready by 6:00 PM, 22 Dec", CarePromises.For("express", null, by, 24));
        Assert.Equal("Ready in 24 hrs", CarePromises.For("express", null, null, 24));
    }

    [Fact]
    public void Garments_received_message_counts_and_mentions_photos()
    {
        Assert.Equal("We received your 7 garments at the Pezvo shop. See photos in the app.",
            GarmentsReceivedNotifier.Message(7, true).Body);
        Assert.Equal("We received your 1 garment at the Pezvo shop. Track them in the app.",
            GarmentsReceivedNotifier.Message(1, false).Body);
    }
}

[Collection("pg")]
public class DeliverySlotDbTests
{
    private readonly PostgresFixture _pg;
    public DeliverySlotDbTests(PostgresFixture pg) => _pg = pg;

    // 20 Dec 2026, 09:00 IST.
    private static readonly DateTime Now = Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(9, 0));
    private static readonly DateOnly Today = new(2026, 12, 20);

    private static int _slotSeq = Random.Shared.Next(0, 3000);

    private async Task<PickupSlot> NewSlotAsync(int max = 5, int startHour = 10)
    {
        await using var db = _pg.NewContext();
        var s = new PickupSlot
        {
            // Slot times are unique in the database; a random minute alone clashed now and then.
            Id = Guid.NewGuid(), StartTime = new(startHour, (_slotSeq / 60) % 59, _slotSeq++ % 60),
            EndTime = new(startHour + 2, 0), MaxOrders = max, IsActive = true,
        };
        db.PickupSlots.Add(s);
        await db.SaveChangesAsync();
        return s;
    }

    /// <summary>Picked-up order (by default 1h ago): standard 48h means ready on the 22nd ~08:00 IST.</summary>
    private async Task<SeededOrder> OrderAsync(OrderStatus status = OrderStatus.InProcess, DateTime? pickedUpAt = null)
    {
        var o = await _pg.SeedOrderAsync(status, ("Wash + Iron", "clothes", "Shirt", 3));
        await using var db = _pg.NewContext();
        var row = await db.Orders.FirstAsync(x => x.Id == o.OrderId);
        row.PickupCompletedAt = pickedUpAt ?? Now.AddHours(-1);
        await db.SaveChangesAsync();
        return o;
    }

    private async Task<Guid> OwnerAsync(Guid orderId)
    {
        await using var db = _pg.NewContext();
        return await db.Orders.Where(o => o.Id == orderId).Select(o => o.UserId).FirstAsync();
    }

    private DeliverySlotService Svc() => new(_pg.NewContext(), new FakeClock(Now));

    [Fact]
    public async Task Customer_too_early_is_rejected_and_a_later_slot_is_saved()
    {
        var slot = await NewSlotAsync();
        var o = await OrderAsync();
        var user = await OwnerAsync(o.OrderId);

        var early = await Svc().SetAsync(o.OrderId, user, new SetDeliverySlotRequest(Today.AddDays(1), slot.Id));
        Assert.False(early.IsSuccess);
        Assert.Contains("won't be ready", early.Error);

        var ok = await Svc().SetAsync(o.OrderId, user, new SetDeliverySlotRequest(Today.AddDays(2), slot.Id));
        Assert.True(ok.IsSuccess, ok.Error);
        await using var db = _pg.NewContext();
        var saved = await db.Orders.FirstAsync(x => x.Id == o.OrderId);
        Assert.Equal(Today.AddDays(2), saved.DeliveryDate);
        Assert.Equal(slot.Id, saved.DeliverySlotId);
    }

    [Fact]
    public async Task Customer_cannot_change_once_out_for_delivery_or_someone_elses_order()
    {
        var slot = await NewSlotAsync();
        var o = await OrderAsync(OrderStatus.OutForDelivery);
        var user = await OwnerAsync(o.OrderId);
        var r = await Svc().SetAsync(o.OrderId, user, new SetDeliverySlotRequest(Today.AddDays(3), slot.Id));
        Assert.False(r.IsSuccess);
        Assert.Contains("out for delivery", r.Error);

        var other = await Svc().SetAsync(o.OrderId, Guid.NewGuid(), new SetDeliverySlotRequest(Today.AddDays(3), slot.Id));
        Assert.Equal(404, other.StatusCode);
    }

    [Fact]
    public async Task Full_slot_rejected_for_customer_but_staff_can_override_early_full_and_out_for_delivery()
    {
        var slot = await NewSlotAsync(max: 1);
        var first = await OrderAsync();
        var second = await OrderAsync();
        var day = Today.AddDays(3);
        Assert.True((await Svc().SetAsync(first.OrderId, await OwnerAsync(first.OrderId), new(day, slot.Id))).IsSuccess);

        var full = await Svc().SetAsync(second.OrderId, await OwnerAsync(second.OrderId), new(day, slot.Id));
        Assert.False(full.IsSuccess);
        Assert.Contains("full", full.Error);

        // Staff: full slot, too-early day, and an order already out for delivery.
        Assert.True((await Svc().SetAsync(second.OrderId, null, new(day, slot.Id))).IsSuccess);
        Assert.True((await Svc().SetAsync(second.OrderId, null, new(Today, slot.Id))).IsSuccess);
        var out1 = await OrderAsync(OrderStatus.OutForDelivery);
        Assert.True((await Svc().SetAsync(out1.OrderId, null, new(Today.AddDays(1), slot.Id))).IsSuccess);

        // Staff can clear; customers can't send an empty choice.
        Assert.True((await Svc().SetAsync(second.OrderId, null, new(null, null))).IsSuccess);
        await using var db = _pg.NewContext();
        Assert.Null((await db.Orders.FirstAsync(x => x.Id == second.OrderId)).DeliverySlotId);
        Assert.False((await Svc().SetAsync(first.OrderId, await OwnerAsync(first.OrderId), new(null, null))).IsSuccess);
    }

    [Fact]
    public async Task Customer_options_hide_early_and_full_slots_and_suggest_the_earliest()
    {
        var slot = await NewSlotAsync(startHour: 14);
        var o = await OrderAsync();
        await using var db = _pg.NewContext();
        var order = await db.Orders.Include(x => x.PickupSlot).FirstAsync(x => x.Id == o.OrderId);

        var customer = await Svc().OptionsForOrderAsync(order, staff: false);
        Assert.Equal(Today.AddDays(2), customer.EarliestDate);
        Assert.All(customer.Days.SelectMany(d => d.Slots), s => Assert.False(s.IsFull || s.IsTooEarly));
        Assert.DoesNotContain(customer.Days, d => d.Date < customer.EarliestDate);
        Assert.NotNull(customer.Suggested);
        Assert.True(customer.CanChange);

        var staff = await Svc().OptionsForOrderAsync(order, staff: true);
        Assert.Equal(Today, staff.Days[0].Date);
        Assert.Contains(staff.Days.SelectMany(d => d.Slots), s => s.Id == slot.Id && s.IsTooEarly);
    }

    [Fact]
    public async Task Booking_with_a_delivery_slot_is_checked_against_the_chosen_pickup()
    {
        // What POST /api/orders does with an optional delivery time: probe from
        // the pickup + care level, then the customer rules.
        var slot = await NewSlotAsync(startHour: 16);
        var pickup = await NewSlotAsync(startHour: 8);
        var svc = Svc();
        var probe = await svc.BookingProbeAsync(Today.AddDays(1), pickup.Id, null, express: false, urgent: false);
        var earliest = await svc.EarliestReadyUtcAsync(probe);
        Assert.Equal(Ist.ToUtc(Today.AddDays(3), pickup.EndTime), earliest);

        var (_, tooEarly) = await svc.ValidateAsync(earliest, Today.AddDays(2), slot.Id, null, staff: false);
        Assert.NotNull(tooEarly);
        var (ok, error) = await svc.ValidateAsync(earliest, Today.AddDays(3), slot.Id, null, staff: false);
        Assert.Null(error);
        Assert.Equal(slot.Id, ok!.Id);

        // Without a delivery slot nothing is validated; the options still offer a suggestion.
        var options = await svc.OptionsForBookingAsync(Today.AddDays(1), pickup.Id, null, false, false);
        Assert.NotNull(options.Suggested);
        Assert.True(options.Suggested!.Date >= Today.AddDays(3));
    }

    [Fact]
    public async Task Garments_received_push_goes_once_with_the_count()
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.InProcess,
            ("Wash + Iron", "clothes", "Shirt", 4), ("Dry clean", "clothes", "Saree", 3));
        var (notify, rec) = Recorder.Create<INotificationService>();

        Assert.True(await new GarmentsReceivedNotifier(_pg.NewContext(), notify).NotifyOnceAsync(o.OrderId));
        Assert.False(await new GarmentsReceivedNotifier(_pg.NewContext(), notify).NotifyOnceAsync(o.OrderId));

        var sent = Assert.Single(rec.Calls, c => c.Method == nameof(INotificationService.SendNotificationAsync));
        Assert.Contains("7 garments", (string)sent.Args[2]!);
        Assert.Equal(o.OrderId, sent.Args[4]);
        await using var db = _pg.NewContext();
        Assert.NotNull((await db.Orders.FirstAsync(x => x.Id == o.OrderId)).GarmentsReceivedNotifiedAt);
    }
}

public class AttentionRuleTests
{
    private static readonly DateOnly Today = new(2026, 12, 20);
    private static readonly DateTime Now = Ist.ToUtc(Today, new TimeOnly(8, 0));
    private static readonly PickupSlot Slot = new() { Id = Guid.NewGuid(), StartTime = new(10, 0), EndTime = new(12, 0), MaxOrders = 5 };

    private static Order NewOrder(OrderStatus status, Action<Order>? edit = null, params (int Qty, string? Level)[] lines)
    {
        var o = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZ-" + Guid.NewGuid().ToString("N")[..6], Status = status,
            CreatedAt = Now.AddDays(-3), UpdatedAt = Now.AddHours(-1),
        };
        foreach (var (q, l) in lines.Length == 0 ? new[] { (2, (string?)null) } : lines)
            o.Items.Add(new OrderItem { Id = Guid.NewGuid(), Quantity = q, CareLevelCode = l });
        edit?.Invoke(o);
        return o;
    }

    private static AttentionService.OrderFacts F(Order o, int tags = 0, bool rider = false, PickupSlot? pickup = null,
        PickupSlot? delivery = null) => new(o, "Asha", tags, rider, pickup, delivery);

    private static List<AttentionItemDto> Section(AttentionDto a, string key) => a.Sections.Single(s => s.Key == key).Items;

    [Fact]
    public void Late_and_due_today_not_ready()
    {
        var late = NewOrder(OrderStatus.InProcess, o => o.PickupCompletedAt = Now.AddHours(-50));
        var dueToday = NewOrder(OrderStatus.InProcess, o => o.PickupCompletedAt = Now.AddHours(-40));
        var tomorrow = NewOrder(OrderStatus.InProcess, o => o.PickupCompletedAt = Now.AddHours(-10));
        var readyLate = NewOrder(OrderStatus.ReadyForDelivery, o => o.PickupCompletedAt = Now.AddHours(-50));

        var a = AttentionService.Build(new[] { F(late), F(dueToday), F(tomorrow), F(readyLate) }, 48, 24, Now);
        var items = Section(a, AttentionService.Late);
        Assert.Equal(new[] { late.Id, dueToday.Id }, items.Select(i => i.OrderId));
        Assert.StartsWith("Late by 2h", items[0].Detail);
        Assert.StartsWith("Due ", items[1].Detail);
    }

    [Fact]
    public void Stuck_over_24h_but_not_ready_orders_waiting_for_their_chosen_day()
    {
        var stuck = NewOrder(OrderStatus.InProcess, o => { o.ProcessingStartedAt = Now.AddHours(-30); o.PickupCompletedAt = Now.AddHours(-31); });
        var fresh = NewOrder(OrderStatus.InProcess, o => o.ProcessingStartedAt = Now.AddHours(-5));
        var waiting = NewOrder(OrderStatus.ReadyForDelivery, o => { o.ReadyAt = Now.AddHours(-30); o.DeliveryDate = Today.AddDays(1); o.DeliverySlotId = Slot.Id; });
        var readyStuck = NewOrder(OrderStatus.ReadyForDelivery, o => o.ReadyAt = Now.AddHours(-30));
        var pending = NewOrder(OrderStatus.Pending, o => o.UpdatedAt = Now.AddDays(-3));

        var a = AttentionService.Build(new[] { F(stuck), F(fresh), F(waiting, delivery: Slot), F(readyStuck), F(pending) }, 48, 24, Now);
        Assert.Equal(new[] { stuck.Id, readyStuck.Id }.OrderBy(x => x), Section(a, AttentionService.Stuck).Select(i => i.OrderId).OrderBy(x => x));
    }

    [Fact]
    public void Tag_count_mismatch_only_for_tagged_orders()
    {
        var wrong = NewOrder(OrderStatus.InProcess, o => o.GarmentTrackingEnabled = true, (3, null));
        var right = NewOrder(OrderStatus.InProcess, o => o.GarmentTrackingEnabled = true, (3, null));
        var untagged = NewOrder(OrderStatus.InProcess, null, (3, null));
        var a = AttentionService.Build(new[] { F(wrong, tags: 2), F(right, tags: 3), F(untagged) }, 48, 24, Now);
        var item = Assert.Single(Section(a, AttentionService.TagMismatch));
        Assert.Equal(wrong.Id, item.OrderId);
        Assert.Equal("2 tags for 3 billed", item.Detail);
    }

    [Fact]
    public void Premium_and_express_due_today()
    {
        var premium = NewOrder(OrderStatus.ReadyForDelivery, o => o.PickupCompletedAt = Now.AddHours(-40), (2, "premium"));
        var express = NewOrder(OrderStatus.InProcess, o => { o.PickupCompletedAt = Now.AddHours(-10); o.IsExpressDelivery = true; });
        var regular = NewOrder(OrderStatus.InProcess, o => o.PickupCompletedAt = Now.AddHours(-40));
        var premiumLater = NewOrder(OrderStatus.InProcess, o => o.PickupCompletedAt = Now.AddHours(-1), (2, "premium"));
        var a = AttentionService.Build(new[] { F(premium), F(express), F(regular), F(premiumLater) }, 48, 24, Now);
        Assert.Equal(new[] { premium.Id, express.Id }.OrderBy(x => x),
            Section(a, AttentionService.PremiumToday).Select(i => i.OrderId).OrderBy(x => x));
    }

    [Fact]
    public void Pickups_today_without_a_rider()
    {
        var noRider = NewOrder(OrderStatus.Confirmed, o => { o.PickupDate = Today; o.PickupSlotId = Slot.Id; });
        var withRider = NewOrder(OrderStatus.Confirmed, o => o.PickupDate = Today);
        var tomorrow = NewOrder(OrderStatus.Pending, o => o.PickupDate = Today.AddDays(1));
        var a = AttentionService.Build(new[] { F(noRider, pickup: Slot), F(withRider, rider: true), F(tomorrow) }, 48, 24, Now);
        var item = Assert.Single(Section(a, AttentionService.PickupNoRider));
        Assert.Equal(noRider.Id, item.OrderId);
        Assert.Equal("Pickup 10:00 AM · no rider", item.Detail);
    }

    [Fact]
    public void Ready_with_no_or_a_past_delivery_time()
    {
        var none = NewOrder(OrderStatus.ReadyForDelivery, o => o.ReadyAt = Now.AddHours(-3));
        var future = NewOrder(OrderStatus.ReadyForDelivery, o => { o.ReadyAt = Now; o.DeliveryDate = Today; o.DeliverySlotId = Slot.Id; });
        var past = NewOrder(OrderStatus.ReadyForDelivery, o => { o.ReadyAt = Now; o.DeliveryDate = Today.AddDays(-1); o.DeliverySlotId = Slot.Id; });
        var a = AttentionService.Build(new[] { F(none), F(future, delivery: Slot), F(past, delivery: Slot) }, 48, 24, Now);
        Assert.Equal(new[] { none.Id, past.Id }.OrderBy(x => x),
            Section(a, AttentionService.ReadyNoSlot).Select(i => i.OrderId).OrderBy(x => x));
        Assert.Equal(a.Sections.Sum(s => s.Count), a.Total);
    }

    [Fact]
    public void Email_lists_counts_and_order_numbers()
    {
        var none = NewOrder(OrderStatus.ReadyForDelivery, o => o.ReadyAt = Now.AddHours(-3));
        var a = AttentionService.Build(new[] { F(none) }, 48, 24, Now);
        var (subject, text, html) = DailySummaryEmail.Compose(a, "https://admin.example");
        Assert.Contains("1 needs attention", subject);
        Assert.Contains("#" + none.OrderNumber, text);
        Assert.Contains($"https://admin.example/orders/{none.Id}", html);
        Assert.Contains("all clear", DailySummaryEmail.Compose(AttentionService.Build(Array.Empty<AttentionService.OrderFacts>(), 48, 24, Now), null).Subject);
    }
}

[Collection("pg")]
public class DailySummarySenderTests
{
    private readonly PostgresFixture _pg;
    public DailySummarySenderTests(PostgresFixture pg) => _pg = pg;

    private static IConfiguration Config() => new ConfigurationBuilder()
        .AddInMemoryCollection(new Dictionary<string, string?> { ["Business:SupportEmail"] = "owner@example.com" }).Build();

    private async Task ResetAsync()
    {
        await using var db = _pg.NewContext();
        await db.AppConfigs.Where(c => c.Key == DailySummarySender.EmailKey || c.Key == DailySummarySender.LastSentKey)
            .ExecuteDeleteAsync();
    }

    private DailySummarySender Sender(FakeClock clock, IEmailSender email)
    {
        var db = _pg.NewContext();
        return new DailySummarySender(db, new AttentionService(db, clock), email, Config(), clock);
    }

    private static (IEmailSender Email, Recorder Rec) Email(bool succeeds = true)
    {
        var (email, rec) = Recorder.Create<IEmailSender>();
        rec.Reply = (m, _) => m == nameof(IEmailSender.SendAsync) ? Task.FromResult(succeeds) : null;
        return (email, rec);
    }

    [Fact]
    public async Task Sends_once_per_day_after_8_IST_even_across_restarts()
    {
        await ResetAsync();
        var (email, rec) = Email();
        var clock = new FakeClock(Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(7, 55)));

        Assert.False(await Sender(clock, email).RunOnceAsync()); // before 8
        clock.UtcNow = Ist.ToUtc(new DateOnly(2026, 12, 20), new TimeOnly(8, 5));
        Assert.True(await Sender(clock, email).RunOnceAsync());
        clock.UtcNow = clock.UtcNow.AddHours(3);
        Assert.False(await Sender(clock, email).RunOnceAsync()); // new instance = "restart", same day
        clock.UtcNow = Ist.ToUtc(new DateOnly(2026, 12, 21), new TimeOnly(8, 0));
        Assert.True(await Sender(clock, email).RunOnceAsync()); // next day

        var sends = rec.Calls.Where(c => c.Method == nameof(IEmailSender.SendAsync)).ToList();
        Assert.Equal(2, sends.Count);
        Assert.Equal(new[] { "owner@example.com" }, ((IEnumerable<string>)sends[0].Args[0]!).ToArray());
        Assert.NotNull(sends[0].Args[3]); // plain-text part
    }

    [Fact]
    public async Task Failed_send_retries_and_blank_setting_turns_it_off()
    {
        await ResetAsync();
        var clock = new FakeClock(Ist.ToUtc(new DateOnly(2026, 12, 22), new TimeOnly(9, 0)));
        var (bad, _) = Email(succeeds: false);
        Assert.False(await Sender(clock, bad).RunOnceAsync());
        var (good, rec) = Email();
        Assert.True(await Sender(clock, good).RunOnceAsync()); // the failed day was given back

        await ResetAsync();
        await _pg.SetConfigAsync(DailySummarySender.EmailKey, "");
        var (off, offRec) = Email();
        Assert.False(await Sender(clock, off).RunOnceAsync());
        Assert.Empty(offRec.Calls);

        await _pg.SetConfigAsync(DailySummarySender.EmailKey, "a@x.com, b@x.com");
        var recipients = await Sender(clock, good).RecipientsAsync();
        Assert.Equal(new[] { "a@x.com", "b@x.com" }, recipients);
    }
}
