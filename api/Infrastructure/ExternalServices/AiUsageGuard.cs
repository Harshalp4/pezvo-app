namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Runtime.CompilerServices;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Cost/abuse guard for the AI endpoints. Before we spend an Anthropic call we
/// check: is the message a sane length, is this user within their per-minute /
/// hour / day quota, and is the whole app under its global daily cap. Anything
/// that fails is short-circuited BEFORE the model is called, so a bot hammering
/// the endpoint costs nothing.
///
/// A configurable allowlist (default: the founder's own email) bypasses the
/// per-user + global limits so internal testing is never throttled. Every knob
/// lives in AppConfig under the <c>ai_rate_</c> / <c>ai_global_</c> /
/// <c>ai_max_</c> / <c>ai_allowlist_</c> keys and is cached for 60s.
///
/// Counters live in the shared IMemoryCache (singleton), so they survive across
/// requests. This is a single-instance guard — good enough for one Render web
/// service; a multi-instance deploy would move the counters to Redis.
/// </summary>
public interface IAiUsageGuard
{
    Task<AiGuardResult> CheckAsync(Guid userId, int inputLength, CancellationToken ct);
}

public enum AiGuardDecision { Allow, TooLong, RateLimited, GloballyCapped }

public sealed record AiGuardResult(AiGuardDecision Decision, int RetryAfterSeconds = 0);

public sealed class AiUsageGuard : IAiUsageGuard
{
    private readonly IMemoryCache _cache;
    private readonly AppDbContext _db;

    public AiUsageGuard(IMemoryCache cache, AppDbContext db)
    {
        _cache = cache;
        _db = db;
    }

    public async Task<AiGuardResult> CheckAsync(Guid userId, int inputLength, CancellationToken ct)
    {
        var cfg = await LoadConfigAsync(ct);

        // Length cap applies to everyone (a token-bloat guard, not a quota).
        if (inputLength > cfg.MaxInputChars)
            return new(AiGuardDecision.TooLong);

        if (!cfg.Enabled) return new(AiGuardDecision.Allow);

        // Allowlisted users (internal testing) skip the quotas + global cap.
        if (cfg.AllowlistUserIds.Contains(userId)) return new(AiGuardDecision.Allow);

        var now = DateTime.UtcNow;

        // Per-user sliding windows — the tightest tripped wins.
        if (Bump($"ai:u:{userId}:min:{now:yyyyMMddHHmm}", now.AddMinutes(1)) > cfg.PerMin)
            return new(AiGuardDecision.RateLimited, 60);
        if (Bump($"ai:u:{userId}:hr:{now:yyyyMMddHH}", now.AddHours(1)) > cfg.PerHour)
            return new(AiGuardDecision.RateLimited, 300);
        if (Bump($"ai:u:{userId}:day:{now:yyyyMMdd}", now.Date.AddDays(1)) > cfg.PerDay)
            return new(AiGuardDecision.RateLimited, 1800);

        // Global daily cap — the absolute wallet ceiling for the whole app.
        if (Bump($"ai:g:day:{now:yyyyMMdd}", now.Date.AddDays(1)) > cfg.GlobalDailyCap)
            return new(AiGuardDecision.GloballyCapped);

        return new(AiGuardDecision.Allow);
    }

    /// Atomically increment the counter behind [key] and return the new value.
    private int Bump(string key, DateTime absoluteExpiryUtc)
    {
        var box = _cache.GetOrCreate(key, e =>
        {
            e.AbsoluteExpiration = new DateTimeOffset(absoluteExpiryUtc, TimeSpan.Zero);
            return new StrongBox<int>(0);
        })!;
        return Interlocked.Increment(ref box.Value);
    }

    private sealed record GuardConfig(
        bool Enabled, int MaxInputChars, int PerMin, int PerHour, int PerDay,
        int GlobalDailyCap, HashSet<Guid> AllowlistUserIds);

    private Task<GuardConfig> LoadConfigAsync(CancellationToken ct) =>
        _cache.GetOrCreateAsync("ai_guard_cfg", async e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromSeconds(60);

            var wanted = new[]
            {
                "ai_rate_enabled", "ai_max_input_chars", "ai_rate_per_min",
                "ai_rate_per_hour", "ai_rate_per_day", "ai_global_daily_cap",
                "ai_allowlist_emails",
            };
            var map = await _db.AppConfigs
                .Where(c => c.IsActive && wanted.Contains(c.Key))
                .Select(c => new { c.Key, c.Value })
                .ToDictionaryAsync(x => x.Key, x => x.Value, ct);

            bool Bool(string k, bool d) => map.TryGetValue(k, out var v)
                ? v.Trim().ToLowerInvariant() is "true" or "1" or "yes" : d;
            int Int(string k, int d) => map.TryGetValue(k, out var v) && int.TryParse(v, out var n) ? n : d;
            string Str(string k, string d) => map.TryGetValue(k, out var v) && !string.IsNullOrWhiteSpace(v) ? v : d;

            // Resolve allowlisted emails → user ids once (cached with the config),
            // so the per-request check is a cheap in-memory set lookup.
            var emails = Str("ai_allowlist_emails", "harshal.rpatil5@gmail.com")
                .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .Select(s => s.ToLowerInvariant())
                .ToList();
            var ids = emails.Count == 0
                ? new HashSet<Guid>()
                : (await _db.Users
                    .Where(u => u.Email != null && emails.Contains(u.Email.ToLower()))
                    .Select(u => u.Id)
                    .ToListAsync(ct)).ToHashSet();

            return new GuardConfig(
                Enabled: Bool("ai_rate_enabled", true),
                MaxInputChars: Int("ai_max_input_chars", 300),
                PerMin: Int("ai_rate_per_min", 15),
                PerHour: Int("ai_rate_per_hour", 60),
                PerDay: Int("ai_rate_per_day", 150),
                GlobalDailyCap: Int("ai_global_daily_cap", 5000),
                AllowlistUserIds: ids);
        })!;
}
