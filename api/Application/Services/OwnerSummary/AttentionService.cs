namespace Pezvo.API.Application.Services.OwnerSummary;

using System.Globalization;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Services.DeliverySlots;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public record AttentionItemDto(Guid OrderId, string OrderNumber, string CustomerName, string Status,
    string Detail, DateTime? At);

public record AttentionSectionDto(string Key, string Title, string Hint, int Count, List<AttentionItemDto> Items);

public record AttentionDto(DateTime GeneratedAt, DateOnly Date, int Total, List<AttentionSectionDto> Sections);

/// <summary>
/// "Needs attention today" for the owner: the admin dashboard panel and the
/// 08:00 summary email. Every rule is in <see cref="Build"/> (pure, tested).
/// </summary>
public class AttentionService
{
    public const string Late = "late_or_due";
    public const string Stuck = "stuck";
    public const string TagMismatch = "tag_mismatch";
    public const string PremiumToday = "premium_today";
    public const string PickupNoRider = "pickup_no_rider";
    public const string ReadyNoSlot = "ready_no_slot";

    public static readonly TimeSpan StuckAfter = TimeSpan.FromHours(24);

    private readonly AppDbContext _db;
    private readonly TimeProvider _clock;

    public AttentionService(AppDbContext db, TimeProvider? clock = null)
    {
        _db = db;
        _clock = clock ?? TimeProvider.System;
    }

    /// <summary>Everything the rules need about one open order.</summary>
    public record OrderFacts(Order Order, string CustomerName, int TagCount, bool HasActivePickupRider,
        PickupSlot? PickupSlot, PickupSlot? DeliverySlot);

    public async Task<AttentionDto> GetAsync(CancellationToken ct = default)
    {
        var now = _clock.GetUtcNow().UtcDateTime;
        var orders = await _db.Orders.AsNoTracking()
            .Where(o => o.Status != OrderStatus.Delivered && o.Status != OrderStatus.Cancelled && !o.IsTest)
            .Include(o => o.Items).Include(o => o.User).Include(o => o.PickupSlot).Include(o => o.DeliverySlot)
            .Include(o => o.Assignments)
            .AsSplitQuery()
            .ToListAsync(ct);

        var trackedIds = orders.Where(o => o.GarmentTrackingEnabled).Select(o => o.Id).ToList();
        var tagCounts = trackedIds.Count == 0
            ? new Dictionary<Guid, int>()
            : await _db.GarmentPieces.AsNoTracking()
                .Where(p => trackedIds.Contains(p.OrderId) && p.ParentPieceId == null && p.Stage != PieceStage.Voided)
                .GroupBy(p => p.OrderId)
                .Select(g => new { g.Key, Count = g.Count() })
                .ToDictionaryAsync(x => x.Key, x => x.Count, ct);

        var (std, exp) = await new DeliverySlotService(_db, _clock).TurnaroundSettingsAsync();
        var facts = orders.Select(o => new OrderFacts(o, o.User?.Name ?? "Customer",
            tagCounts.GetValueOrDefault(o.Id),
            o.Assignments.Any(a => a.Type == AssignmentType.Pickup && a.Status is AssignmentStatus.Assigned
                or AssignmentStatus.Accepted or AssignmentStatus.InProgress or AssignmentStatus.InTransitToFacility),
            o.PickupSlot, o.DeliverySlot)).ToList();
        return Build(facts, std, exp, now);
    }

    /// <summary>When the order entered its current stage (UTC), for "stuck".</summary>
    public static DateTime? StageSince(Order o) => o.Status switch
    {
        OrderStatus.RiderAssigned => o.UpdatedAt,
        OrderStatus.PickupInProgress => o.UpdatedAt,
        OrderStatus.PickedUp => o.PickupCompletedAt ?? o.PickedUpAt ?? o.UpdatedAt,
        OrderStatus.InProcess => o.ProcessingStartedAt ?? o.FacilityReceivedAt ?? o.UpdatedAt,
        OrderStatus.ReadyForDelivery => o.ReadyAt ?? o.UpdatedAt,
        OrderStatus.OutForDelivery => o.OutForDeliveryAt ?? o.UpdatedAt,
        _ => null, // Pending / Confirmed wait for their pickup day; covered by the pickup rule.
    };

    public static AttentionDto Build(IReadOnlyList<OrderFacts> facts, int standardHours, int expressHours, DateTime nowUtc)
    {
        var today = Ist.Today(nowUtc);
        var endOfToday = Ist.ToUtc(today.AddDays(1), TimeOnly.MinValue);
        var late = new List<(AttentionItemDto Item, DateTime Sort)>();
        var stuck = new List<(AttentionItemDto, DateTime)>();
        var tags = new List<(AttentionItemDto, DateTime)>();
        var premium = new List<(AttentionItemDto, DateTime)>();
        var pickups = new List<(AttentionItemDto, DateTime)>();
        var readyNoSlot = new List<(AttentionItemDto, DateTime)>();

        foreach (var f in facts)
        {
            var o = f.Order;
            if (o.Status is OrderStatus.Delivered or OrderStatus.Cancelled) continue;
            if (o.IsTest) continue; // test orders never need attention
            AttentionItemDto Item(string detail, DateTime? at) =>
                new(o.Id, o.OrderNumber, f.CustomerName, o.Status.ToString(), detail, at);

            var promised = CustomerOrderExtras.PromisedBy(o, f.PickupSlot, standardHours, expressHours);
            var atShop = o.Status is OrderStatus.PickedUp or OrderStatus.InProcess;
            var notOut = o.Status is not OrderStatus.OutForDelivery;

            // 1. Past the promised time, or due today, and not Ready yet.
            if (atShop && promised is DateTime p && p < endOfToday)
            {
                var detail = p < nowUtc
                    ? $"Late by {Short(nowUtc - p)} (was due {When(p, today)})"
                    : $"Due {When(p, today)}, not ready";
                late.Add((Item(detail, p), p));
            }

            // 2. Stuck in one stage for more than 24h. A Ready order waiting
            // for the customer's chosen (future) delivery day isn't stuck.
            var since = StageSince(o);
            var waitingForSlot = o.Status == OrderStatus.ReadyForDelivery && o.DeliveryDate is DateOnly dd && dd >= today;
            if (since is DateTime s && nowUtc - s > StuckAfter && !waitingForSlot)
                stuck.Add((Item($"{StageName(o)} for {Short(nowUtc - s)}", s), s));

            // 3. Tagged order whose garment tags don't match the bill.
            if (o.GarmentTrackingEnabled)
            {
                var billed = o.Items.Sum(i => i.Quantity);
                if (f.TagCount != billed)
                    tags.Add((Item($"{f.TagCount} tag{(f.TagCount == 1 ? "" : "s")} for {billed} billed", o.UpdatedAt),
                        o.UpdatedAt));
            }

            // 4. Premium / express orders due today (still with us).
            var kind = OrderCareKind.Compute(o.IsExpressDelivery, o.CareLevelCode, o.Items.Select(i => i.CareLevelCode));
            if (kind != OrderCareKind.Regular && notOut && promised is DateTime pp && pp < endOfToday
                && o.Status is not (OrderStatus.Pending or OrderStatus.Confirmed))
                premium.Add((Item($"{(kind == OrderCareKind.Express ? "Express" : "Premium")} · due {When(pp, today)}", pp), pp));

            // 5. Pickups today with no rider yet.
            var pickupToday = o.PickupDate == today || (o.IsUrgent && o.PickupDate == null);
            if (pickupToday && o.Status is OrderStatus.Pending or OrderStatus.Confirmed && !f.HasActivePickupRider)
            {
                var start = f.PickupSlot != null && o.PickupDate is DateOnly pd ? Ist.ToUtc(pd, f.PickupSlot.StartTime) : o.CreatedAt;
                var slotText = f.PickupSlot == null ? (o.IsUrgent ? "Urgent pickup" : "Pickup today")
                    : $"Pickup {f.PickupSlot.StartTime.ToString("h:mm tt", CultureInfo.InvariantCulture)}";
                pickups.Add((Item($"{slotText} · no rider", start), start));
            }

            // 6. Ready but no (future) delivery time.
            if (o.Status == OrderStatus.ReadyForDelivery)
            {
                var hasSlot = o.DeliveryDate is DateOnly d2 && o.DeliverySlotId != null && f.DeliverySlot != null
                    && Ist.ToUtc(d2, f.DeliverySlot.EndTime) > nowUtc;
                if (!hasSlot)
                {
                    var readyAt = o.ReadyAt ?? o.UpdatedAt;
                    readyNoSlot.Add((Item(o.DeliveryDate == null ? $"Ready {Short(nowUtc - readyAt)} ago · no delivery time"
                        : "Delivery time passed · rebook", readyAt), readyAt));
                }
            }
        }

        AttentionSectionDto Section(string key, string title, string hint, List<(AttentionItemDto Item, DateTime Sort)> rows) =>
            new(key, title, hint, rows.Count, rows.OrderBy(r => r.Sort).Select(r => r.Item).ToList());

        var sections = new List<AttentionSectionDto>
        {
            Section(Late, "Late or due today, not ready", "Push these through the shop first.", late),
            Section(PremiumToday, "Premium / express due today", "Check finish and packing.", premium),
            Section(PickupNoRider, "Pickups today with no rider", "Assign a rider.", pickups),
            Section(ReadyNoSlot, "Ready, no delivery time", "Call the customer and set a time.", readyNoSlot),
            Section(Stuck, "Stuck in one stage over 24h", "Find out what's holding them.", stuck),
            Section(TagMismatch, "Tag count ≠ billed quantity", "Recount and fix tags or bill.", tags),
        };
        return new AttentionDto(nowUtc, today, sections.Sum(s => s.Count), sections);
    }

    private static string StageName(Order o) => o.Status switch
    {
        OrderStatus.InProcess => o.FacilityStage switch
        {
            "AtFacility" => "At shop",
            null or "" => "In process",
            var s => s,
        },
        OrderStatus.ReadyForDelivery => "Ready",
        OrderStatus.OutForDelivery => "Out for delivery",
        OrderStatus.PickedUp => "Picked up",
        OrderStatus.PickupInProgress => "Rider at door",
        OrderStatus.RiderAssigned => "Rider assigned",
        var s => s.ToString(),
    };

    /// <summary>"6:00 PM" today, else "6:00 PM, 21 Dec" (IST).</summary>
    public static string When(DateTime utc, DateOnly today)
    {
        var l = Ist.Local(utc);
        return DateOnly.FromDateTime(l) == today
            ? l.ToString("h:mm tt", CultureInfo.InvariantCulture)
            : l.ToString("h:mm tt, d MMM", CultureInfo.InvariantCulture);
    }

    public static string Short(TimeSpan d)
    {
        var m = (int)Math.Abs(d.TotalMinutes);
        if (m < 60) return $"{m}m";
        var h = m / 60;
        if (h < 24) return m % 60 == 0 ? $"{h}h" : $"{h}h {m % 60}m";
        return h % 24 == 0 ? $"{h / 24}d" : $"{h / 24}d {h % 24}h";
    }
}
