namespace Pezvo.API.Application.Services.DeliverySlots;

using System.Globalization;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

// ── DTOs ────────────────────────────────────────────────────────────────────

/// <summary>One slot on one day. Times are plain local "HH:mm" (IST).</summary>
public record DeliverySlotOptionDto(Guid Id, string StartTime, string EndTime, int Available,
    bool IsFull, bool IsTooEarly, bool IsEarliest);

public record DeliveryDayDto(DateOnly Date, string Label, List<DeliverySlotOptionDto> Slots);

public record DeliverySuggestionDto(DateOnly Date, Guid SlotId);

/// <summary>
/// Delivery times for an order (or for a booking that doesn't exist yet).
/// Customers are offered only slots that are neither full nor too early;
/// staff see every slot with the flags and may override them.
/// </summary>
public record DeliverySlotOptionsDto(
    DateOnly EarliestDate,
    DateTime? EarliestAt,
    bool CanChange,
    string? Reason,
    DateOnly? SelectedDate,
    Guid? SelectedSlotId,
    DeliverySuggestionDto? Suggested,
    List<DeliveryDayDto> Days);

/// <summary>Body for PUT …/delivery-slot. Both null (staff only) clears the choice.</summary>
public record SetDeliverySlotRequest(DateOnly? DeliveryDate, Guid? DeliverySlotId);

/// <summary>
/// Delivery date + slot for an order: the earliest possible time, the options
/// to show, validation and the customer / staff change rules. The slot
/// templates are the same ones pickups use; each template's MaxOrders caps
/// deliveries per day separately from pickups.
/// </summary>
public class DeliverySlotService
{
    public const int DaysShown = 7;

    private readonly AppDbContext _db;
    private readonly TimeProvider _clock;

    public DeliverySlotService(AppDbContext db, TimeProvider? clock = null)
    {
        _db = db;
        _clock = clock ?? TimeProvider.System;
    }

    private DateTime NowUtc => _clock.GetUtcNow().UtcDateTime;

    // ── Rules (pure) ───────────────────────────────────────────────────────

    /// <summary>Customers may pick or change the delivery time until it leaves the shop.</summary>
    public static bool CustomerCanChange(OrderStatus s) =>
        s is not (OrderStatus.OutForDelivery or OrderStatus.Delivered or OrderStatus.Cancelled);

    /// <summary>Staff may change it on any order that isn't finished.</summary>
    public static bool StaffCanChange(OrderStatus s) =>
        s is not (OrderStatus.Delivered or OrderStatus.Cancelled);

    /// <summary>
    /// When the clothes can be back with the customer at the earliest (UTC):
    /// pickup time + turnaround (care level hours, else express / standard
    /// hours). The pickup time is the real one once picked up, otherwise the
    /// end of the booked pickup slot; urgent / unscheduled pickups count from
    /// now. Ready orders can go out now. Never in the past.
    /// </summary>
    public static DateTime EarliestReadyUtc(Order o, PickupSlot? pickupSlot, int standardHours, int expressHours,
        DateTime nowUtc)
    {
        if (o.Status == OrderStatus.ReadyForDelivery || o.Status == OrderStatus.OutForDelivery)
            return nowUtc;

        DateTime pickupUtc;
        if ((o.PickupCompletedAt ?? o.PickedUpAt) is DateTime picked) pickupUtc = picked;
        else if (o.PickupDate is DateOnly d)
            pickupUtc = Ist.ToUtc(d, pickupSlot?.EndTime ?? new TimeOnly(20, 0));
        else pickupUtc = nowUtc;

        var hours = CareLevelPricing.TurnaroundHours(o.CareTurnaroundHours, o.IsExpressDelivery, standardHours, expressHours);
        var ready = pickupUtc.AddHours(hours);
        return ready < nowUtc ? nowUtc : ready;
    }

    /// <summary>A slot is too early when it starts before the clothes can be ready.</summary>
    public static bool IsTooEarly(DateOnly date, PickupSlot slot, DateTime earliestUtc) =>
        Ist.ToUtc(date, slot.StartTime) < earliestUtc;

    /// <summary>"Mon 22 Dec, 10:00 AM – 12:00 PM".</summary>
    public static string Display(DateOnly date, PickupSlot slot) =>
        $"{date.ToString("ddd d MMM", CultureInfo.InvariantCulture)}, {SlotTimes(slot)}";

    public static string SlotTimes(PickupSlot slot) =>
        $"{slot.StartTime.ToString("h:mm tt", CultureInfo.InvariantCulture)} – {slot.EndTime.ToString("h:mm tt", CultureInfo.InvariantCulture)}";

    /// <summary>
    /// The customer push when an order becomes Ready: with a (still future)
    /// delivery time say when we're coming, else ask them to pick one.
    /// </summary>
    public static (string Title, string Body) ReadyMessage(Order o, PickupSlot? deliverySlot, DateTime nowUtc)
    {
        if (o.DeliveryDate is DateOnly d && deliverySlot != null && Ist.ToUtc(d, deliverySlot.EndTime) > nowUtc)
            return ("Your clothes are ready",
                $"Order #{o.OrderNumber} is ready — we're delivering {Display(d, deliverySlot)}.");
        return ("Your clothes are ready — pick a delivery time",
            $"Order #{o.OrderNumber} is cleaned and ready. Choose when we should bring it to you.");
    }

    private static string DayLabel(DateOnly date, DateOnly today) =>
        date == today ? "Today"
        : date == today.AddDays(1) ? "Tomorrow"
        : date.ToString("ddd d MMM", CultureInfo.InvariantCulture);

    // ── Data ───────────────────────────────────────────────────────────────

    public async Task<(int Standard, int Express)> TurnaroundSettingsAsync()
    {
        var cfg = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.IsActive && (c.Key == "delivery_hours_standard" || c.Key == "delivery_hours_express"))
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        int Read(string k, int fallback) =>
            cfg.TryGetValue(k, out var v) && int.TryParse(v, out var n) && n > 0 ? n : fallback;
        return (Read("delivery_hours_standard", 48), Read("delivery_hours_express", 24));
    }

    public async Task<DateTime> EarliestReadyUtcAsync(Order o)
    {
        var (std, exp) = await TurnaroundSettingsAsync();
        var pickupSlot = o.PickupSlot ?? (o.PickupSlotId is Guid id ? await _db.PickupSlots.FindAsync(id) : null);
        return EarliestReadyUtc(o, pickupSlot, std, exp, NowUtc);
    }

    private async Task<Dictionary<(DateOnly, Guid), int>> DeliveryBookingsAsync(DateOnly from, DateOnly to, Guid? excludeOrderId)
    {
        var rows = await _db.Orders.AsNoTracking()
            .Where(o => o.DeliveryDate >= from && o.DeliveryDate <= to && o.DeliverySlotId != null
                && o.Status != OrderStatus.Cancelled
                && (excludeOrderId == null || o.Id != excludeOrderId))
            .GroupBy(o => new { o.DeliveryDate, o.DeliverySlotId })
            .Select(g => new { g.Key.DeliveryDate, g.Key.DeliverySlotId, Count = g.Count() })
            .ToListAsync();
        return rows.ToDictionary(r => (r.DeliveryDate!.Value, r.DeliverySlotId!.Value), r => r.Count);
    }

    private async Task<DeliverySlotOptionsDto> BuildOptionsAsync(DateTime earliestUtc, bool staff, bool canChange,
        string? reason, DateOnly? selectedDate, Guid? selectedSlotId, Guid? excludeOrderId)
    {
        var now = NowUtc;
        var today = Ist.Today(now);
        var earliestDate = Ist.DateOf(earliestUtc);
        var first = staff ? today : earliestDate;
        var last = first.AddDays(DaysShown - 1);

        var templates = await _db.PickupSlots.AsNoTracking().Where(s => s.IsActive)
            .OrderBy(s => s.StartTime).ThenBy(s => s.SortOrder).ToListAsync();
        var booked = await DeliveryBookingsAsync(first, last, excludeOrderId);

        DeliverySuggestionDto? suggested = null;
        var days = new List<DeliveryDayDto>();
        for (var date = first; date <= last; date = date.AddDays(1))
        {
            var slots = new List<DeliverySlotOptionDto>();
            foreach (var s in templates)
            {
                // Slots that already started are gone for everyone.
                if (Ist.ToUtc(date, s.StartTime) <= now && !(staff && date == selectedDate && s.Id == selectedSlotId))
                    continue;
                var used = booked.GetValueOrDefault((date, s.Id));
                var available = Math.Max(0, s.MaxOrders - used);
                var full = available == 0;
                var early = IsTooEarly(date, s, earliestUtc);
                var isEarliest = false;
                if (suggested == null && !full && !early)
                {
                    suggested = new DeliverySuggestionDto(date, s.Id);
                    isEarliest = true;
                }
                if (!staff && (full || early)) continue;
                slots.Add(new DeliverySlotOptionDto(s.Id, s.StartTime.ToString("HH:mm"), s.EndTime.ToString("HH:mm"),
                    available, full, early, isEarliest));
            }
            if (slots.Count > 0 || staff) days.Add(new DeliveryDayDto(date, DayLabel(date, today), slots));
        }

        return new DeliverySlotOptionsDto(earliestDate, earliestUtc, canChange, reason, selectedDate, selectedSlotId,
            suggested, days);
    }

    /// <summary>Options for an existing order (customer or staff view).</summary>
    public async Task<DeliverySlotOptionsDto> OptionsForOrderAsync(Order o, bool staff)
    {
        var earliest = await EarliestReadyUtcAsync(o);
        var canChange = staff ? StaffCanChange(o.Status) : CustomerCanChange(o.Status);
        var reason = canChange ? null : ChangeBlockedReason(o.Status);
        return await BuildOptionsAsync(earliest, staff, canChange, reason, o.DeliveryDate, o.DeliverySlotId, o.Id);
    }

    /// <summary>
    /// Options while booking: the order doesn't exist yet, so the earliest
    /// time comes from the chosen pickup and care level.
    /// </summary>
    public async Task<DeliverySlotOptionsDto> OptionsForBookingAsync(DateOnly? pickupDate, Guid? pickupSlotId,
        string? careLevel, bool express, bool urgent)
    {
        var probe = await BookingProbeAsync(pickupDate, pickupSlotId, careLevel, express, urgent);
        var earliest = await EarliestReadyUtcAsync(probe);
        return await BuildOptionsAsync(earliest, staff: false, canChange: true, reason: null, null, null, null);
    }

    /// <summary>A not-saved order carrying just what the earliest-time rule needs.</summary>
    public async Task<Order> BookingProbeAsync(DateOnly? pickupDate, Guid? pickupSlotId, string? careLevel,
        bool express, bool urgent)
    {
        var code = CareLevelCodes.Normalize(careLevel);
        int? hours = null;
        if (code != null)
        {
            // Levels are per service; take the slowest promise for this level
            // so the suggestion is never earlier than any service can manage.
            hours = await _db.ServiceTreatments.AsNoTracking()
                .Where(t => t.IsActive && t.Code == code && t.TurnaroundHours != null)
                .MaxAsync(t => (int?)t.TurnaroundHours);
        }
        return new Order
        {
            Status = OrderStatus.Pending,
            PickupDate = urgent ? null : pickupDate,
            PickupSlotId = urgent ? null : pickupSlotId,
            CareTurnaroundHours = hours,
            IsExpressDelivery = express || code == CareLevelCodes.Express,
        };
    }

    public static string ChangeBlockedReason(OrderStatus s) => s switch
    {
        OrderStatus.OutForDelivery => "Your order is already out for delivery.",
        OrderStatus.Delivered => "This order has been delivered.",
        OrderStatus.Cancelled => "This order was cancelled.",
        _ => "The delivery time can't be changed now.",
    };

    /// <summary>
    /// Checks a delivery date + slot for an order. Customers: slot must be
    /// active, not started, not before the clothes can be ready, and not full.
    /// Staff: only that the slot exists — they may override the rest (after
    /// calling the customer). Returns the slot or an error message.
    /// </summary>
    public async Task<(PickupSlot? Slot, string? Error)> ValidateAsync(DateTime earliestUtc, DateOnly date, Guid slotId,
        Guid? excludeOrderId, bool staff)
    {
        var slot = await _db.PickupSlots.AsNoTracking().FirstOrDefaultAsync(s => s.Id == slotId);
        if (slot == null) return (null, "That delivery time doesn't exist any more. Please pick another.");
        if (staff) return (slot, null);

        if (!slot.IsActive) return (null, "That delivery time isn't available. Please pick another.");
        if (Ist.ToUtc(date, slot.StartTime) <= NowUtc)
            return (null, "That delivery time has already passed. Please pick another.");
        if (IsTooEarly(date, slot, earliestUtc))
        {
            var e = TimeZoneInfo.ConvertTimeFromUtc(earliestUtc, Ist.Zone);
            return (null, $"Your clothes won't be ready by then. The earliest delivery is after " +
                $"{e.ToString("h:mm tt, ddd d MMM", CultureInfo.InvariantCulture)}.");
        }
        var used = await _db.Orders.CountAsync(o => o.DeliverySlotId == slot.Id && o.DeliveryDate == date
            && o.Status != OrderStatus.Cancelled && (excludeOrderId == null || o.Id != excludeOrderId));
        if (used >= slot.MaxOrders) return (null, "That delivery time is full. Please pick another.");
        return (slot, null);
    }

    /// <summary>
    /// Sets (or, staff only, clears) the delivery time. <paramref name="customerId"/>
    /// null means a staff member is changing it.
    /// </summary>
    public async Task<Result<(Order Order, PickupSlot? Slot)>> SetAsync(Guid orderId, Guid? customerId,
        SetDeliverySlotRequest req)
    {
        var staff = customerId == null;
        var order = await _db.Orders.Include(o => o.PickupSlot).FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null || (!staff && order.UserId != customerId))
            return Result<(Order, PickupSlot?)>.NotFound("Order not found");

        var allowed = staff ? StaffCanChange(order.Status) : CustomerCanChange(order.Status);
        if (!allowed) return Result<(Order, PickupSlot?)>.Failure(ChangeBlockedReason(order.Status));

        if (req.DeliverySlotId == null && req.DeliveryDate == null)
        {
            if (!staff) return Result<(Order, PickupSlot?)>.Failure("Please pick a delivery day and time.");
            order.DeliveryDate = null;
            order.DeliverySlotId = null;
            order.UpdatedAt = NowUtc;
            await _db.SaveChangesAsync();
            return Result<(Order, PickupSlot?)>.Success((order, null));
        }
        if (req.DeliverySlotId == null || req.DeliveryDate == null)
            return Result<(Order, PickupSlot?)>.Failure("Please pick a delivery day and time.");

        var earliest = await EarliestReadyUtcAsync(order);
        var (slot, error) = await ValidateAsync(earliest, req.DeliveryDate.Value, req.DeliverySlotId.Value, order.Id, staff);
        if (error != null) return Result<(Order, PickupSlot?)>.Failure(error);

        order.DeliveryDate = req.DeliveryDate;
        order.DeliverySlotId = req.DeliverySlotId;
        order.UpdatedAt = NowUtc;
        await _db.SaveChangesAsync();
        return Result<(Order, PickupSlot?)>.Success((order, slot));
    }
}

/// <summary>Asia/Kolkata helpers (the business runs on IST; the server on UTC).</summary>
public static class Ist
{
    public static readonly TimeZoneInfo Zone = Resolve();

    private static TimeZoneInfo Resolve()
    {
        try { return TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata"); }
        catch
        {
            try { return TimeZoneInfo.FindSystemTimeZoneById("India Standard Time"); }
            catch { return TimeZoneInfo.CreateCustomTimeZone("IST", TimeSpan.FromMinutes(330), "IST", "IST"); }
        }
    }

    public static DateTime ToUtc(DateOnly date, TimeOnly time) =>
        TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(date.ToDateTime(time), DateTimeKind.Unspecified), Zone);

    public static DateTime Local(DateTime utc) =>
        TimeZoneInfo.ConvertTimeFromUtc(DateTime.SpecifyKind(utc, DateTimeKind.Utc), Zone);

    public static DateOnly DateOf(DateTime utc) => DateOnly.FromDateTime(Local(utc));

    public static DateOnly Today(DateTime nowUtc) => DateOf(nowUtc);
}
