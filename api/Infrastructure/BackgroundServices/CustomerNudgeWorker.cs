namespace Pezvo.API.Infrastructure.BackgroundServices;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Customer-facing proactive nudge scheduler (win-back). Every few hours it
/// looks for customers who placed at least one order but have gone quiet for a
/// while and sends them a gentle "we miss you / book your usual" reminder —
/// reusing the existing FCM + in-app notification plumbing.
///
/// SAFETY: this is DISABLED by default (<c>customer_nudge_enabled=false</c>).
/// Nothing is sent until an admin turns it on. Every send is bounded:
///   • quiet hours — only sends within the configured local hour window;
///   • cooldown — a customer is nudged at most once per cooldown window
///     (deduped against recent Promotion notifications);
///   • per-tick cap — at most N customers are nudged per cycle, so it can never
///     blast the whole base at once.
///
/// All knobs live in AppConfig under the <c>customer_nudge_</c> prefix so they
/// are tunable from the admin portal without a deploy.
/// </summary>
public class CustomerNudgeWorker : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromHours(6);

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<CustomerNudgeWorker> _logger;

    public CustomerNudgeWorker(IServiceScopeFactory scopeFactory, ILogger<CustomerNudgeWorker> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        // Let startup + migrations settle first.
        try { await Task.Delay(TimeSpan.FromSeconds(40), stoppingToken); } catch { return; }

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await TickAsync(stoppingToken);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Customer-nudge tick failed");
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

        // Quiet hours — never nudge outside the configured local window.
        if (nowLocal.Hour < cfg.SendHourStart || nowLocal.Hour >= cfg.SendHourEnd)
            return;

        var inactiveCutoffUtc = nowUtc.AddDays(-cfg.InactiveDays);
        var cooldownSinceUtc = nowUtc.AddDays(-cfg.CooldownDays);

        // Customers whose most-recent order is older than the inactivity window.
        // Grouping by UserId over Orders inherently limits this to people who
        // have actually ordered (no cold-blasting brand-new signups).
        var candidates = await (
            from o in db.Orders
            group o by o.UserId into g
            select new { UserId = g.Key, LastOrderAt = g.Max(x => x.CreatedAt) }
        )
        .Where(x => x.LastOrderAt < inactiveCutoffUtc)
        .OrderBy(x => x.LastOrderAt)
        .Take(cfg.MaxPerTick * 4)
        .ToListAsync(ct);

        if (candidates.Count == 0) return;

        var candidateIds = candidates.Select(c => c.UserId).ToList();

        // Cooldown dedupe — anyone who already got a promo nudge recently is out.
        var recentlyNudged = await db.Notifications
            .Where(n => n.Type == NotificationType.Promotion
                && n.CreatedAt >= cooldownSinceUtc
                && candidateIds.Contains(n.UserId))
            .Select(n => n.UserId)
            .Distinct()
            .ToListAsync(ct);
        var recentSet = recentlyNudged.ToHashSet();

        // Eligible, active, non-deleted customers with a display name to greet.
        var eligibleIds = candidateIds.Where(id => !recentSet.Contains(id)).ToList();
        if (eligibleIds.Count == 0) return;

        var users = await db.Users
            .Where(u => eligibleIds.Contains(u.Id)
                && u.IsActive && !u.IsDeleted
                && u.Role == UserRole.Customer)
            .Select(u => new { u.Id, u.Name })
            .Take(cfg.MaxPerTick)
            .ToListAsync(ct);

        if (users.Count == 0) return;

        var sent = 0;
        foreach (var u in users)
        {
            if (ct.IsCancellationRequested) break;
            var firstName = (u.Name ?? "").Trim().Split(' ').FirstOrDefault();
            var greeting = string.IsNullOrWhiteSpace(firstName) ? "there" : firstName;
            var body = cfg.Body.Replace("{name}", greeting);
            try
            {
                await notify.SendNotificationAsync(u.Id, cfg.Title, body, NotificationType.Promotion);
                sent++;
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Failed to send win-back nudge to {UserId}", u.Id);
            }
        }

        if (sent > 0)
            _logger.LogInformation("Sent {Count} win-back nudge(s) to inactive customers", sent);
    }

    private record NudgeConfig(
        bool Enabled, int InactiveDays, int CooldownDays, int MaxPerTick,
        int TzOffsetMin, int SendHourStart, int SendHourEnd, string Title, string Body);

    private static async Task<NudgeConfig> LoadConfigAsync(AppDbContext db, CancellationToken ct)
    {
        var rows = await db.AppConfigs
            .Where(c => c.IsActive && c.Key.StartsWith("customer_nudge_"))
            .Select(c => new { c.Key, c.Value })
            .ToListAsync(ct);
        var map = rows.ToDictionary(r => r.Key, r => r.Value);

        bool Bool(string k, bool d) => map.TryGetValue(k, out var v)
            ? v.Trim().ToLowerInvariant() is "true" or "1" or "yes" : d;
        int Int(string k, int d) => map.TryGetValue(k, out var v) && int.TryParse(v, out var n) ? n : d;
        string Str(string k, string d) => map.TryGetValue(k, out var v) && !string.IsNullOrWhiteSpace(v) ? v : d;

        return new NudgeConfig(
            Enabled: Bool("customer_nudge_enabled", false),
            InactiveDays: Int("customer_nudge_inactive_days", 21),
            CooldownDays: Int("customer_nudge_cooldown_days", 14),
            MaxPerTick: Math.Max(1, Int("customer_nudge_max_per_tick", 50)),
            TzOffsetMin: Int("customer_nudge_tz_offset_min", 330),
            SendHourStart: Int("customer_nudge_send_hour_start", 10),
            SendHourEnd: Int("customer_nudge_send_hour_end", 20),
            Title: Str("customer_nudge_title", "We miss you at Pezvo 👕"),
            Body: Str("customer_nudge_body",
                "Hi {name}, ready for fresh laundry without the laundry day? Book your usual in a tap."));
    }
}
