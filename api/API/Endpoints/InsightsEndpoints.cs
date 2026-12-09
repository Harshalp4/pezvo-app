namespace Pezvo.API.API.Endpoints;

using System.Globalization;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// Customer insights for the admin "Customer insights" page: one call returns
/// today vs yesterday, the booking funnel per platform, a daily trend, people
/// to call back (stuck at checkout), people to win back (stopped ordering),
/// demand we miss (empty searches) and which offers get used.
/// "Today" is the IST calendar day. A person = signed-in user, else install id.
public static class InsightsEndpoints
{
    private static readonly TimeSpan Ist = TimeSpan.FromHours(5.5);

    private static readonly string[] Funnel =
        ["app_opened", "service_viewed", "item_added", "checkout_started", "order_placed"];

    public static RouteGroupBuilder MapAdminInsightsEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/insights")
            .WithTags("Admin Insights")
            .RequireAuthorization("AdminOnly");

        // GET /api/admin/insights?days=7
        group.MapGet("/", async (int? days, AppDbContext db) =>
        {
            var d = Math.Clamp(days ?? 7, 1, 90);
            var now = DateTime.UtcNow;
            var todayStart = DateTime.SpecifyKind(now.Add(Ist).Date - Ist, DateTimeKind.Utc);
            var yesterdayStart = todayStart.AddDays(-1);
            var since = todayStart.AddDays(-(d - 1));

            // ── Today vs yesterday ────────────────────────────────────────────
            async Task<object> Day(DateTime from, DateTime to)
            {
                var visitors = await CountPeople(db, "app_opened", from, to);
                var signups = await db.Users.AsNoTracking().CountAsync(u =>
                    u.Role == UserRole.Customer && !u.IsDeleted && u.CreatedAt >= from && u.CreatedAt < to);
                var orders = await db.Orders.AsNoTracking()
                    .Where(o => o.CreatedAt >= from && o.CreatedAt < to && o.Status != OrderStatus.Cancelled)
                    .Select(o => o.TotalAmount).ToListAsync();
                return new
                {
                    visitors,
                    signups,
                    orders = orders.Count,
                    revenue = orders.Sum(),
                    conversion = visitors == 0 ? 0 : Math.Round(100.0 * orders.Count / visitors, 1),
                };
            }
            var today = await Day(todayStart, now.AddMinutes(1));
            var yesterday = await Day(yesterdayStart, todayStart);

            // ── Funnel per platform ───────────────────────────────────────────
            var funnelRows = await db.Database.SqlQuery<StepPlatformCount>($"""
                SELECT "Name" AS "Step", "Platform",
                       COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = ANY({Funnel})
                GROUP BY "Name", "Platform"
                """).ToListAsync();
            var funnelTotals = await db.Database.SqlQuery<KeyCount>($"""
                SELECT "Name" AS "Key", COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = ANY({Funnel})
                GROUP BY "Name"
                """).ToListAsync();
            var funnel = Funnel.Select(step => new
            {
                step,
                total = funnelTotals.FirstOrDefault(r => r.Key == step)?.Count ?? 0,
                web = funnelRows.FirstOrDefault(r => r.Step == step && r.Platform == "web")?.Count ?? 0,
                android = funnelRows.FirstOrDefault(r => r.Step == step && r.Platform == "android")?.Count ?? 0,
                ios = funnelRows.FirstOrDefault(r => r.Step == step && r.Platform == "ios")?.Count ?? 0,
            }).ToList();

            // ── Daily trend (IST days) ────────────────────────────────────────
            var visitsByDay = await db.Database.SqlQuery<KeyCount>($"""
                SELECT to_char(("OccurredAt" AT TIME ZONE 'UTC') + interval '5 hours 30 minutes', 'YYYY-MM-DD') AS "Key",
                       COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = 'app_opened'
                GROUP BY 1
                """).ToListAsync();
            var periodOrders = await db.Orders.AsNoTracking()
                .Where(o => o.CreatedAt >= since && o.Status != OrderStatus.Cancelled)
                .Select(o => new { o.CreatedAt, o.TotalAmount, o.LeadSource, o.CampaignUtm })
                .ToListAsync();
            var periodSignups = await db.Users.AsNoTracking()
                .Where(u => u.Role == UserRole.Customer && !u.IsDeleted && u.CreatedAt >= since)
                .Select(u => u.CreatedAt).ToListAsync();
            static string IstDay(DateTime utc) => utc.Add(Ist).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var trend = Enumerable.Range(0, d).Select(i =>
            {
                var key = IstDay(since.AddDays(i).AddHours(1));
                return new
                {
                    day = key,
                    visitors = visitsByDay.FirstOrDefault(v => v.Key == key)?.Count ?? 0,
                    signups = periodSignups.Count(c => IstDay(c) == key),
                    orders = periodOrders.Count(o => IstDay(o.CreatedAt) == key),
                };
            }).ToList();

            // ── Call back: signed in, started checkout in the last 48 h, no order since ──
            var checkoutCutoff = now.AddHours(-48);
            var stuck = await db.Database.SqlQuery<StuckRow>($"""
                SELECT DISTINCT ON ("UserId") "UserId", "OccurredAt", "Platform",
                       NULLIF("PropertiesJson"->>'subtotal', '') AS "Subtotal",
                       NULLIF("PropertiesJson"->>'items', '') AS "Items"
                FROM "AppEvents"
                WHERE "Name" = 'checkout_started' AND "UserId" IS NOT NULL AND "OccurredAt" >= {checkoutCutoff}
                ORDER BY "UserId", "OccurredAt" DESC
                """).ToListAsync();
            var stuckIds = stuck.Select(s => s.UserId).ToList();
            var lastOrderByUser = await db.Orders.AsNoTracking()
                .Where(o => stuckIds.Contains(o.UserId))
                .GroupBy(o => o.UserId)
                .Select(g => new { UserId = g.Key, Last = g.Max(o => o.CreatedAt) })
                .ToDictionaryAsync(x => x.UserId, x => x.Last);
            var stuckUsers = await db.Users.AsNoTracking()
                .Where(u => stuckIds.Contains(u.Id) && !u.IsDeleted)
                .Select(u => new { u.Id, u.Name, u.Phone })
                .ToDictionaryAsync(u => u.Id);
            var callBack = stuck
                .Where(s => stuckUsers.ContainsKey(s.UserId) &&
                            !(lastOrderByUser.TryGetValue(s.UserId, out var last) && last >= s.OccurredAt.AddMinutes(-2)))
                .OrderByDescending(s => s.OccurredAt)
                .Take(50)
                .Select(s => new
                {
                    userId = s.UserId,
                    name = stuckUsers[s.UserId].Name,
                    phone = stuckUsers[s.UserId].Phone,
                    at = s.OccurredAt,
                    platform = s.Platform,
                    subtotal = decimal.TryParse(s.Subtotal, NumberStyles.Any, CultureInfo.InvariantCulture, out var st) ? st : (decimal?)null,
                    items = int.TryParse(s.Items, out var it) ? it : (int?)null,
                    everOrdered = lastOrderByUser.ContainsKey(s.UserId),
                })
                .ToList();

            // ── Win back: ordered before, nothing in 21+ days ─────────────────
            var winCutoff = now.AddDays(-21);
            var lapsed = await db.Orders.AsNoTracking()
                .Where(o => o.Status != OrderStatus.Cancelled)
                .GroupBy(o => o.UserId)
                .Select(g => new { UserId = g.Key, Last = g.Max(o => o.CreatedAt), Count = g.Count(), Spent = g.Sum(o => o.TotalAmount) })
                .Where(x => x.Last < winCutoff)
                .OrderByDescending(x => x.Spent)
                .Take(50)
                .ToListAsync();
            var lapsedIds = lapsed.Select(l => l.UserId).ToList();
            var lapsedUsers = await db.Users.AsNoTracking()
                .Where(u => lapsedIds.Contains(u.Id) && !u.IsDeleted && u.Role == UserRole.Customer)
                .Select(u => new { u.Id, u.Name, u.Phone })
                .ToDictionaryAsync(u => u.Id);
            var winBack = lapsed.Where(l => lapsedUsers.ContainsKey(l.UserId)).Select(l => new
            {
                userId = l.UserId,
                name = lapsedUsers[l.UserId].Name,
                phone = lapsedUsers[l.UserId].Phone,
                lastOrderAt = l.Last,
                daysSince = (int)(now - l.Last).TotalDays,
                orders = l.Count,
                spent = l.Spent,
            }).ToList();

            // ── Recent visitors: signed-in people active in the period ─────────
            // Furthest booking step they reached, so the team knows what to say.
            var visitorRows = await db.Database.SqlQuery<VisitorRow>($"""
                SELECT "UserId",
                       MAX("OccurredAt") AS "LastSeen",
                       (array_agg("Platform" ORDER BY "OccurredAt" DESC))[1] AS "Platform",
                       COUNT(DISTINCT COALESCE("SessionId", "Id"::text))::int AS "Visits",
                       MAX(CASE "Name" WHEN 'order_placed' THEN 5 WHEN 'checkout_started' THEN 4
                                       WHEN 'item_added' THEN 3 WHEN 'service_viewed' THEN 2 ELSE 1 END)::int AS "Step"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "UserId" IS NOT NULL
                GROUP BY "UserId"
                ORDER BY 2 DESC
                LIMIT 200
                """).ToListAsync();
            var visitorIds = visitorRows.Select(v => v.UserId).ToList();
            var visitorUsers = await db.Users.AsNoTracking()
                .Where(u => visitorIds.Contains(u.Id) && !u.IsDeleted && u.Role == UserRole.Customer)
                .Select(u => new { u.Id, u.Name, u.Phone, u.CreatedAt })
                .ToDictionaryAsync(u => u.Id);
            var visitorOrders = await db.Orders.AsNoTracking()
                .Where(o => visitorIds.Contains(o.UserId) && o.Status != OrderStatus.Cancelled)
                .GroupBy(o => o.UserId)
                .Select(g => new { UserId = g.Key, Count = g.Count(), Last = g.Max(o => o.CreatedAt) })
                .ToDictionaryAsync(x => x.UserId);
            string[] stepNames = ["", "Opened the app", "Looked at a service", "Added an item", "Reached checkout", "Placed an order"];
            var visitors = visitorRows.Where(v => visitorUsers.ContainsKey(v.UserId)).Select(v =>
            {
                var u = visitorUsers[v.UserId];
                visitorOrders.TryGetValue(v.UserId, out var ord);
                return new
                {
                    userId = v.UserId,
                    name = u.Name,
                    phone = u.Phone,
                    lastSeen = v.LastSeen,
                    platform = v.Platform,
                    visits = v.Visits,
                    furthest = stepNames[Math.Clamp(v.Step, 1, 5)],
                    orderedInPeriod = ord != null && ord.Last >= since,
                    totalOrders = ord?.Count ?? 0,
                    newCustomer = u.CreatedAt >= since,
                };
            }).ToList();
            var guestVisitors = (await db.Database.SqlQuery<int>($"""
                SELECT COUNT(DISTINCT "AnonymousId")::int AS "Value" FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "UserId" IS NULL
                  AND "AnonymousId" NOT IN (SELECT DISTINCT "AnonymousId" FROM "AppEvents" WHERE "UserId" IS NOT NULL)
                """).ToListAsync()).FirstOrDefault();

            // ── Demand we miss: searches with no results ──────────────────────
            var missedSearches = await db.Database.SqlQuery<KeyCount>($"""
                SELECT lower(trim("PropertiesJson"->>'term')) AS "Key", COUNT(*)::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = 'search'
                  AND jsonb_typeof("PropertiesJson"->'found') = 'boolean'
                  AND ("PropertiesJson"->>'found')::boolean = false
                  AND coalesce(trim("PropertiesJson"->>'term'), '') <> ''
                GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT 15
                """).ToListAsync();

            // ── Offers: what customers tap and apply ──────────────────────────
            var offerTaps = await db.Database.SqlQuery<KeyCount>($"""
                SELECT CASE "Name"
                         WHEN 'coupon_applied' THEN 'Coupon applied · ' || COALESCE(NULLIF(upper("PropertiesJson"->>'code'), ''), 'typed code')
                         WHEN 'offer_ribbon_tapped' THEN 'Offer ribbon tapped'
                         WHEN 'festive_banner_tapped' THEN 'Festive banner tapped'
                         WHEN 'gift_card_redeemed' THEN 'Gift card redeemed'
                         WHEN 'book_again_tapped' THEN 'Book again tapped'
                       END AS "Key",
                       COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since}
                  AND "Name" IN ('coupon_applied', 'offer_ribbon_tapped', 'festive_banner_tapped', 'gift_card_redeemed', 'book_again_tapped')
                GROUP BY 1 ORDER BY 2 DESC LIMIT 15
                """).ToListAsync();

            // ── Where orders came from ────────────────────────────────────────
            var sources = periodOrders
                .GroupBy(o => SourceLabel(o.LeadSource, o.CampaignUtm))
                .Select(g => new { source = g.Key, orders = g.Count(), revenue = g.Sum(o => o.TotalAmount) })
                .OrderByDescending(x => x.orders)
                .ToList();

            return Results.Ok(ApiResponse<object>.Ok(new
            {
                days = d,
                today,
                yesterday,
                funnel,
                trend,
                callBack,
                winBack,
                visitors,
                guestVisitors,
                missedSearches = missedSearches.Select(m => new { term = m.Key, count = m.Count }),
                offers = offerTaps.Where(o => !string.IsNullOrEmpty(o.Key)).Select(o => new { label = o.Key, people = o.Count }),
                sources,
            }));
        });

        return group;
    }

    private static async Task<int> CountPeople(AppDbContext db, string name, DateTime from, DateTime to) =>
        (await db.Database.SqlQuery<int>($"""
            SELECT COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Value"
            FROM "AppEvents" WHERE "Name" = {name} AND "OccurredAt" >= {from} AND "OccurredAt" < {to}
            """).ToListAsync()).FirstOrDefault();

    private static string SourceLabel(string? leadSource, string? utm)
    {
        if (!string.IsNullOrWhiteSpace(utm))
        {
            try
            {
                using var doc = JsonDocument.Parse(utm);
                if (doc.RootElement.ValueKind == JsonValueKind.Object &&
                    doc.RootElement.TryGetProperty("utm_source", out var s) && s.ValueKind == JsonValueKind.String &&
                    !string.IsNullOrWhiteSpace(s.GetString()))
                    return "Campaign · " + s.GetString()!.Trim().ToLowerInvariant();
            }
            catch (JsonException)
            {
                var src = utm.Split('&').Select(p => p.Split('=')).FirstOrDefault(p => p.Length == 2 && p[0] == "utm_source");
                if (src != null && src[1].Length > 0) return "Campaign · " + src[1].ToLowerInvariant();
            }
            return "Campaign";
        }
        return leadSource switch
        {
            null or "" => "App / website (direct)",
            "app_install_client_reported" => "App install campaign",
            _ => leadSource.Replace('_', ' '),
        };
    }

    private sealed class KeyCount { public string Key { get; set; } = ""; public int Count { get; set; } }
    private sealed class StepPlatformCount { public string Step { get; set; } = ""; public string Platform { get; set; } = ""; public int Count { get; set; } }
    private sealed class VisitorRow
    {
        public Guid UserId { get; set; }
        public DateTime LastSeen { get; set; }
        public string Platform { get; set; } = "";
        public int Visits { get; set; }
        public int Step { get; set; }
    }
    private sealed class StuckRow
    {
        public Guid UserId { get; set; }
        public DateTime OccurredAt { get; set; }
        public string Platform { get; set; } = "";
        public string? Subtotal { get; set; }
        public string? Items { get; set; }
    }
}
