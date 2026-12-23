namespace Pezvo.API.Infrastructure.BackgroundServices;

using System.Net;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// "Nobody took the pickup" alarm. Every minute: a new pickup that is still
/// waiting for a rider (Pending / Confirmed, no rider assigned or accepted)
/// N minutes after it was booked (setting <c>pickup_escalation_minutes</c>,
/// default 5, 0 = off) gets ONE loud push to every Operator + Admin device
/// ("No rider accepted PZV-… for N min — assign someone") and, when
/// configured, an email to <c>ops_alert_emails</c> (falls back to
/// <c>lead_alert_emails</c>). Order.PickupNoAcceptAlertedAt stops repeats.
///
/// Only pickups due today (or ASAP / unscheduled) count — a pickup booked for
/// a later day isn't late yet — and only orders booked in the last 12 hours,
/// so switching this on never floods old orders.
/// </summary>
public class PickupNoAcceptWorker : BackgroundService
{
    public const string MinutesKey = "pickup_escalation_minutes";
    public const int DefaultMinutes = 5;
    private static readonly TimeSpan Interval = TimeSpan.FromSeconds(60);
    private static readonly TimeSpan Lookback = TimeSpan.FromHours(12);

    // A rider has it (or is being asked by the system directly) → not stuck.
    private static readonly AssignmentStatus[] Taken =
    {
        AssignmentStatus.Assigned, AssignmentStatus.Accepted, AssignmentStatus.InProgress,
        AssignmentStatus.InTransitToFacility, AssignmentStatus.Completed, AssignmentStatus.ReceivedAtFacility,
    };

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<PickupNoAcceptWorker> _logger;

    public PickupNoAcceptWorker(IServiceScopeFactory scopeFactory, ILogger<PickupNoAcceptWorker> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        try { await Task.Delay(TimeSpan.FromSeconds(35), stoppingToken); } catch { return; }
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                using var scope = _scopeFactory.CreateScope();
                var sp = scope.ServiceProvider;
                await RunOnceAsync(sp.GetRequiredService<AppDbContext>(), sp.GetRequiredService<INotificationService>(),
                    sp.GetService<IEmailSender>(), DateTime.UtcNow, stoppingToken);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Pickup no-accept tick failed");
            }
            try { await Task.Delay(Interval, stoppingToken); } catch { break; }
        }
    }

    /// <summary>One pass. Returns the orders alerted (for tests).</summary>
    public static async Task<List<string>> RunOnceAsync(AppDbContext db, INotificationService notify,
        IEmailSender? email, DateTime nowUtc, CancellationToken ct = default)
    {
        var cfg = await db.AppConfigs.AsNoTracking()
            .Where(c => c.IsActive && (c.Key == MinutesKey || c.Key == "ops_alert_emails"
                || c.Key == "lead_alert_emails" || c.Key == "pickup_reminder_tz_offset_min"
                || c.Key == OrderAlarmPolicy.TestModeKey))
            .ToDictionaryAsync(c => c.Key, c => c.Value, ct);
        var minutes = cfg.TryGetValue(MinutesKey, out var m) && int.TryParse(m?.Trim(), out var n) ? n : DefaultMinutes;
        if (minutes <= 0) return new();
        var tz = cfg.TryGetValue("pickup_reminder_tz_offset_min", out var t) && int.TryParse(t, out var tzn) ? tzn : 330;
        var todayLocal = DateOnly.FromDateTime(nowUtc.AddMinutes(tz));

        // Test orders only escalate when the shop wants them to ring; an order
        // whose alarm was turned off never escalates.
        var testRings = OrderAlarmPolicy.NormalizeTestMode(cfg.GetValueOrDefault(OrderAlarmPolicy.TestModeKey))
            == OrderAlarmPolicy.Ring;
        var dueBefore = nowUtc.AddMinutes(-minutes);
        var notBefore = nowUtc - Lookback;
        var stuck = await db.Orders
            .Where(o => (o.Status == OrderStatus.Pending || o.Status == OrderStatus.Confirmed)
                && o.PickupNoAcceptAlertedAt == null
                && o.AlarmMode != OrderAlarmMode.Off
                && (!o.IsTest || testRings)
                && o.CreatedAt <= dueBefore && o.CreatedAt >= notBefore
                && (o.IsUrgent || o.PickupDate == null || o.PickupDate <= todayLocal)
                && !o.Assignments.Any(a => a.Type == AssignmentType.Pickup && Taken.Contains(a.Status)))
            .OrderBy(o => o.CreatedAt)
            .Take(50)
            .ToListAsync(ct);
        if (stuck.Count == 0) return new();

        var recipients = Emails(cfg.GetValueOrDefault("ops_alert_emails"));
        if (recipients.Count == 0) recipients = Emails(cfg.GetValueOrDefault("lead_alert_emails"));

        var alerted = new List<string>();
        foreach (var o in stuck)
        {
            // Claim first so a crash or a second instance can't send twice.
            o.PickupNoAcceptAlertedAt = nowUtc;
            await db.SaveChangesAsync(ct);
            alerted.Add(o.OrderNumber);

            var waited = (int)Math.Round((nowUtc - o.CreatedAt).TotalMinutes);
            var (area, slotLabel, customer) = await AlertFactsAsync(db, o, todayLocal, ct);
            var (title, body) = JobAlertText.NoRiderAccepted(o.OrderNumber, waited, slotLabel, area, customer);
            await notify.NotifyStaffAlertAsync(o.Id, o.OrderNumber, "pickup_no_accept", title, body,
                new Dictionary<string, string>
                {
                    ["area"] = area ?? "",
                    ["slotLabel"] = slotLabel ?? "",
                    ["customerFirstName"] = JobAlertText.FirstName(customer) ?? "",
                    ["waitedMin"] = waited.ToString(),
                    ["urgentJob"] = o.IsUrgent ? "true" : "false",
                });

            if (email != null && recipients.Count > 0)
            {
                try
                {
                    var html = $"<p><b>{WebUtility.HtmlEncode(title)}</b></p>" +
                               $"<p>{WebUtility.HtmlEncode(body).Replace("\n", "<br>")}</p>" +
                               $"<p>Booked {o.CreatedAt.AddMinutes(tz):dd MMM, h:mm tt}{(o.IsUrgent ? " · URGENT" : "")}." +
                               " Open the admin panel or the ops app to assign a rider.</p>";
                    await email.SendAsync(recipients, $"⚠️ {title}", html, ct);
                }
                catch
                {
                    // Email is best-effort; the push already went out.
                }
            }
        }
        return alerted;
    }

    /// Area, pickup slot ("Today 2–4 PM") and customer name for the alarm text. Best-effort.
    private static async Task<(string? Area, string? Slot, string? Customer)> AlertFactsAsync(
        AppDbContext db, Order o, DateOnly todayLocal, CancellationToken ct)
    {
        try
        {
            var addr = await db.Addresses.AsNoTracking().FirstOrDefaultAsync(a => a.Id == o.AddressId, ct);
            string? area = null;
            if (addr != null)
            {
                var pin = addr.Pincode?.Trim() ?? "";
                var zones = pin.Length == 0
                    ? new List<ServiceZone>()
                    : await db.ServiceZones.AsNoTracking().Where(z => z.Pincode == pin).ToListAsync(ct);
                area = OrderArea.For(addr, OrderArea.ZoneFor(zones, pin));
            }
            var slot = o.PickupSlotId == null ? null
                : await db.PickupSlots.AsNoTracking().FirstOrDefaultAsync(x => x.Id == o.PickupSlotId, ct);
            var name = await db.Users.AsNoTracking().Where(u => u.Id == o.UserId).Select(u => u.Name).FirstOrDefaultAsync(ct);
            return (area, JobAlertText.SlotLabel(o.PickupDate, slot?.StartTime, slot?.EndTime, todayLocal, o.IsUrgent), name);
        }
        catch
        {
            return (null, null, null);
        }
    }

    private static List<string> Emails(string? raw) =>
        string.IsNullOrWhiteSpace(raw) ? new()
            : raw.Split(new[] { ',', ';', '\n', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .Where(e => e.Contains('@')).Distinct().ToList();
}
