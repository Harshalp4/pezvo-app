namespace Pezvo.API.Application.Services;

using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Pezvo.API.Application.DTOs.Analytics;
using Pezvo.API.Domain.Entities;

/// Turns a client event batch into rows that are safe to store: valid names,
/// no personal data in properties, sane timestamps, bounded size. Pure, so the
/// rules are easy to test and the endpoint stays thin.
public static class AnalyticsEventPolicy
{
    public const int MaxEventsPerBatch = 100;
    public const int MaxPropertiesBytes = 4096;

    private static readonly Regex NamePattern = new("^[a-z][a-z0-9_]{1,63}$", RegexOptions.Compiled);

    /// Property keys that could carry personal data; removed at any depth (case-insensitive).
    private static readonly HashSet<string> PiiKeys = new(StringComparer.OrdinalIgnoreCase)
    {
        "phone", "email", "address", "name", "otp",
    };

    private static readonly HashSet<string> Platforms = ["ios", "android", "web"];

    public static List<AppEvent> ToRows(AnalyticsEventBatch? batch, Guid? userId, DateTime nowUtc)
    {
        var rows = new List<AppEvent>();
        if (batch?.Events == null) return rows;

        foreach (var e in batch.Events.Take(MaxEventsPerBatch))
        {
            if (e?.Name == null || !NamePattern.IsMatch(e.Name)) continue;

            var anonymousId = Trim(e.AnonymousId, 64);
            if (anonymousId == null) continue; // nobody to attribute to

            var platform = e.Platform?.Trim().ToLowerInvariant();
            if (platform == null || !Platforms.Contains(platform)) continue;

            var props = SanitizeProperties(e.Properties);
            if (props == null) continue; // properties over 4 KB → event dropped

            rows.Add(new AppEvent
            {
                Id = Guid.NewGuid(),
                Name = e.Name,
                UserId = userId,
                AnonymousId = anonymousId,
                SessionId = Trim(e.SessionId, 64),
                Platform = platform,
                AppVersion = Trim(e.AppVersion, 32),
                Screen = Trim(e.Screen, 64),
                PropertiesJson = props,
                OccurredAt = ClampTime(e.OccurredAt, nowUtc),
                ReceivedAt = nowUtc,
            });
        }
        return rows;
    }

    /// Parses the ISO-8601 time. Device clocks drift and offline queues replay
    /// late: missing/unparseable or future times become "now", anything older
    /// than 30 days is pinned to 30 days ago.
    public static DateTime ClampTime(string? occurredAt, DateTime nowUtc)
    {
        if (string.IsNullOrWhiteSpace(occurredAt) ||
            !DateTimeOffset.TryParse(occurredAt, CultureInfo.InvariantCulture,
                DateTimeStyles.AssumeUniversal, out var parsed))
            return nowUtc;
        var t = parsed.UtcDateTime;
        if (t > nowUtc) return nowUtc;
        var floor = nowUtc.AddDays(-30);
        return t < floor ? floor : t;
    }

    /// Returns the JSON to store ("{}" when absent or not an object), with PII
    /// keys removed at any depth; null when the result exceeds 4 KB.
    public static string? SanitizeProperties(JsonElement? props)
    {
        if (props == null || props.Value.ValueKind != JsonValueKind.Object) return "{}";
        var node = JsonNode.Parse(props.Value.GetRawText());
        Strip(node);
        var json = node?.ToJsonString() ?? "{}";
        return Encoding.UTF8.GetByteCount(json) > MaxPropertiesBytes ? null : json;
    }

    public static bool IsPiiKey(string key) => PiiKeys.Contains(key.Trim());

    private static void Strip(JsonNode? node)
    {
        switch (node)
        {
            case JsonObject obj:
                foreach (var key in obj.Select(p => p.Key).Where(IsPiiKey).ToList())
                    obj.Remove(key);
                foreach (var child in obj.Select(p => p.Value).ToList()) Strip(child);
                break;
            case JsonArray arr:
                foreach (var child in arr) Strip(child);
                break;
        }
    }

    private static string? Trim(string? value, int max)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var v = value.Trim();
        return v.Length > max ? v[..max] : v;
    }
}
