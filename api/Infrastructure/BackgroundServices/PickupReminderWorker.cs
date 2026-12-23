namespace Pezvo.API.Infrastructure.BackgroundServices;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Never-miss-a-pickup scheduler. Every ~60s it nudges the operator (or the
/// assigned rider) as a scheduled pickup slot approaches — T-30 / T-15 / T-5 —
/// then, once the slot is due, auto-assigns an available rider if nobody has
/// taken it, keeps ringing (siren) every few minutes until it's collected, and
/// escalates to the telecaller/admin after a few ignored overdue rounds.
///
/// State lives on the Order (PickupReminderStage / OverdueCount / etc.) so it
/// survives restarts. Reminders stop automatically the moment the order leaves
/// the "waiting for pickup" statuses (PickupInProgress / PickedUp / …).
/// </summary>
public class PickupReminderWorker : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromSeconds(60);
    private static readonly OrderStatus[] Waiting =
        { OrderStatus.Pending, OrderStatus.Confirmed, OrderStatus.RiderAssigned };

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<PickupReminderWorker> _logger;

    public PickupReminderWorker(IServiceScopeFactory scopeFactory, ILogger<PickupReminderWorker> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        // Let startup + migrations settle first.
        try { await Task.Delay(TimeSpan.FromSeconds(25), stoppingToken); } catch { return; }

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await TickAsync(stoppingToken);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Pickup-reminder tick failed");
            }
            try { await Task.Delay(Interval, stoppingToken); } catch { break; }
        }
    }

    private async Task TickAsync(CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var notify = scope.ServiceProvider.GetRequiredService<INotificationService>();

        var cfg = await LoadConfigAsync(db, ct);
        if (!cfg.Enabled) return;

        var nowUtc = DateTime.UtcNow;
        var nowLocal = nowUtc.AddMinutes(cfg.TzOffsetMin);
        var todayLocal = DateOnly.FromDateTime(nowLocal);

        // Scheduled, not-yet-collected pickups for today or earlier (overdue).
        // Urgent/ASAP orders have their own loud broadcast and no slot, so skip.
        var rows = await (
            from o in db.Orders
            join s in db.Set<PickupSlot>() on o.PickupSlotId equals s.Id
            where Waiting.Contains(o.Status)
                && o.PickupDate != null
                && o.PickupDate <= todayLocal
                && !o.IsUrgent
                // Alarm off for this order: no reminder rings at all.
                && o.AlarmMode != OrderAlarmMode.Off
            select new { Order = o, SlotStart = s.StartTime }
        ).ToListAsync(ct);

        if (rows.Count == 0) return;

        var changed = false;
        foreach (var row in rows)
        {
            if (ct.IsCancellationRequested) break;
            var o = row.Order;
            var slotStartLocal = o.PickupDate!.Value.ToDateTime(row.SlotStart);
            var minutesToSlot = (slotStartLocal - nowLocal).TotalMinutes;
            var slotLabel = row.SlotStart.ToString("h:mm tt");

            // Who to remind + area context.
            var assignment = await db.Set<OrderAssignment>()
                .Where(a => a.OrderId == o.Id && a.Type == AssignmentType.Pickup
                    && (a.Status == AssignmentStatus.Assigned
                        || a.Status == AssignmentStatus.Offered
                        || a.Status == AssignmentStatus.Accepted
                        || a.Status == AssignmentStatus.InProgress))
                .OrderByDescending(a => a.AssignedAt)
                .FirstOrDefaultAsync(ct);

            Guid? assignedUserId = null;
            if (assignment != null)
            {
                assignedUserId = await db.Set<Rider>()
                    .Where(r => r.Id == assignment.RiderId)
                    .Select(r => (Guid?)r.UserId)
                    .FirstOrDefaultAsync(ct);
            }

            var area = await db.Set<Address>()
                .Where(a => a.Id == o.AddressId)
                .Select(a => a.City ?? a.AddressLine2)
                .FirstOrDefaultAsync(ct);
            var where = string.IsNullOrWhiteSpace(area) ? "the customer" : area!;

            if (minutesToSlot > 0)
            {
                // ── Pre-slot reminders: T-30 / T-15 / T-5 (T-5 rings) ──
                if (minutesToSlot <= 5 && o.PickupReminderStage < 3)
                {
                    await notify.NotifyPickupReminderAsync(o.Id, o.OrderNumber, area,
                        "⏰ Pickup in 5 minutes",
                        $"Pickup at {where} at {slotLabel} — head over now.",
                        siren: true, assignedUserId);
                    o.PickupReminderStage = 3;
                    o.PickupLastReminderAt = nowUtc;
                    changed = true;
                }
                else if (minutesToSlot <= 15 && o.PickupReminderStage < 2)
                {
                    await notify.NotifyPickupReminderAsync(o.Id, o.OrderNumber, area,
                        "Pickup in 15 minutes",
                        $"Pickup at {where} at {slotLabel}. 15 minutes to go.",
                        siren: false, assignedUserId);
                    o.PickupReminderStage = 2;
                    o.PickupLastReminderAt = nowUtc;
                    changed = true;
                }
                else if (minutesToSlot <= 30 && o.PickupReminderStage < 1)
                {
                    await notify.NotifyPickupReminderAsync(o.Id, o.OrderNumber, area,
                        "Upcoming pickup in 30 minutes",
                        $"Pickup at {where} at {slotLabel}.",
                        siren: false, assignedUserId);
                    o.PickupReminderStage = 1;
                    o.PickupLastReminderAt = nowUtc;
                    changed = true;
                }
            }
            else
            {
                // ── Overdue: auto-assign, ring every N min, escalate ──
                if (assignment == null && o.PickupAutoAssignedAt == null)
                {
                    var rider = await db.Set<Rider>()
                        .Where(r => r.IsActive && r.IsAvailable && r.Status == RiderStatus.Approved)
                        .OrderBy(r => r.UpdatedAt)
                        .FirstOrDefaultAsync(ct);
                    if (rider != null)
                    {
                        db.Set<OrderAssignment>().Add(new OrderAssignment
                        {
                            Id = Guid.NewGuid(),
                            OrderId = o.Id,
                            RiderId = rider.Id,
                            Type = AssignmentType.Pickup,
                            Status = AssignmentStatus.Assigned,
                        });
                        if (o.Status is OrderStatus.Pending or OrderStatus.Confirmed)
                            o.Status = OrderStatus.RiderAssigned;
                        o.PickupAutoAssignedAt = nowUtc;
                        assignedUserId = rider.UserId;
                        changed = true;
                        _logger.LogInformation(
                            "Auto-assigned overdue pickup {OrderNumber} to rider {RiderId}",
                            o.OrderNumber, rider.Id);
                    }
                }

                var due = o.PickupLastReminderAt == null
                    || (nowUtc - o.PickupLastReminderAt.Value).TotalMinutes >= cfg.OverdueIntervalMin - 0.1;
                if (due)
                {
                    if (o.PickupReminderStage < 3) o.PickupReminderStage = 3;
                    o.PickupOverdueCount += 1;
                    o.PickupLastReminderAt = nowUtc;
                    changed = true;

                    var overdueMin = (int)Math.Round(Math.Abs(minutesToSlot));
                    await notify.NotifyPickupReminderAsync(o.Id, o.OrderNumber, area,
                        "⚠️ Pickup overdue",
                        $"Pickup at {where} is {overdueMin} min overdue — please collect now.",
                        siren: true, assignedUserId);

                    if (o.PickupOverdueCount >= cfg.EscalationThreshold && o.PickupEscalatedAt == null)
                    {
                        await notify.NotifyPickupEscalationAsync(o.Id, o.OrderNumber, area);
                        o.PickupEscalatedAt = nowUtc;
                        _logger.LogInformation(
                            "Escalated overdue pickup {OrderNumber} to telecaller/admin", o.OrderNumber);
                    }
                }
            }

            if (changed) o.UpdatedAt = nowUtc;
        }

        if (changed) await db.SaveChangesAsync(ct);
    }

    private record ReminderConfig(bool Enabled, int OverdueIntervalMin, int EscalationThreshold, int TzOffsetMin);

    private static async Task<ReminderConfig> LoadConfigAsync(AppDbContext db, CancellationToken ct)
    {
        var rows = await db.AppConfigs
            .Where(c => c.IsActive && c.Key.StartsWith("pickup_reminder_"))
            .Select(c => new { c.Key, c.Value })
            .ToListAsync(ct);
        var map = rows.ToDictionary(r => r.Key, r => r.Value);

        bool Bool(string k, bool d) => map.TryGetValue(k, out var v)
            ? v.Trim().ToLowerInvariant() is "true" or "1" or "yes" : d;
        int Int(string k, int d) => map.TryGetValue(k, out var v) && int.TryParse(v, out var n) ? n : d;

        return new ReminderConfig(
            Enabled: Bool("pickup_reminder_enabled", true),
            OverdueIntervalMin: Int("pickup_reminder_overdue_interval_min", 5),
            EscalationThreshold: Int("pickup_reminder_escalation_threshold", 3),
            TzOffsetMin: Int("pickup_reminder_tz_offset_min", 330));
    }
}
