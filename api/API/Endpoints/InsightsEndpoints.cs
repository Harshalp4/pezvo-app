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
                    .Where(o => o.CreatedAt >= from && o.CreatedAt < to && o.Status != OrderStatus.Cancelled && !o.IsTest)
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
                .Where(o => o.CreatedAt >= since && o.Status != OrderStatus.Cancelled && !o.IsTest)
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
                .Where(o => o.Status != OrderStatus.Cancelled && !o.IsTest)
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
                .Where(o => visitorIds.Contains(o.UserId) && o.Status != OrderStatus.Cancelled && !o.IsTest)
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

        // GET /api/admin/insights/visitors?from=2026-12-01&to=2026-12-09&filter=noorder&q=&page=1
        // Every signed-in customer who used the app in the date range (IST days).
        group.MapGet("/visitors", async (string? from, string? to, string? filter, string? q, int? page, AppDbContext db) =>
        {
            var todayIst = DateTime.UtcNow.Add(Ist).Date;
            var fromDay = DateTime.TryParse(from, CultureInfo.InvariantCulture, DateTimeStyles.None, out var f) ? f.Date : todayIst.AddDays(-29);
            var toDay = DateTime.TryParse(to, CultureInfo.InvariantCulture, DateTimeStyles.None, out var t) ? t.Date : todayIst;
            if (toDay < fromDay) (fromDay, toDay) = (toDay, fromDay);
            var fromUtc = DateTime.SpecifyKind(fromDay - Ist, DateTimeKind.Utc);
            var toUtc = DateTime.SpecifyKind(toDay.AddDays(1) - Ist, DateTimeKind.Utc);
            var term = (q ?? "").Trim();
            var like = "%" + term.Replace("%", "").Replace("_", "") + "%";
            var mode = filter is "noorder" or "ordered" or "new" ? filter : "all";
            var size = 50;
            var pg = Math.Max(1, page ?? 1);
            var offset = (pg - 1) * size;

            var rows = await db.Database.SqlQuery<VisitorListRow>($"""
                SELECT * FROM (
                  SELECT e."UserId", u."Name", u."Phone", u."CreatedAt" AS "JoinedAt",
                         MIN(e."OccurredAt") AS "FirstSeen", MAX(e."OccurredAt") AS "LastSeen",
                         (array_agg(e."Platform" ORDER BY e."OccurredAt" DESC))[1] AS "Platform",
                         COUNT(DISTINCT COALESCE(e."SessionId", e."Id"::text))::int AS "Visits",
                         COUNT(*)::int AS "Actions",
                         MAX(CASE e."Name" WHEN 'order_placed' THEN 5 WHEN 'checkout_started' THEN 4
                                           WHEN 'item_added' THEN 3 WHEN 'service_viewed' THEN 2 ELSE 1 END)::int AS "Step",
                         (SELECT COUNT(*) FROM "Orders" o WHERE o."UserId" = e."UserId" AND o."Status" <> 9 AND NOT o."IsTest"
                            AND o."CreatedAt" >= {fromUtc} AND o."CreatedAt" < {toUtc})::int AS "OrdersInRange",
                         (SELECT COUNT(*) FROM "Orders" o WHERE o."UserId" = e."UserId" AND o."Status" <> 9 AND NOT o."IsTest")::int AS "TotalOrders",
                         COUNT(*) OVER ()::int AS "Total"
                  FROM "AppEvents" e
                  JOIN "Users" u ON u."Id" = e."UserId"
                  WHERE e."OccurredAt" >= {fromUtc} AND e."OccurredAt" < {toUtc}
                    AND u."IsDeleted" = false AND u."Role" = 0
                    AND ({term} = '' OR u."Name" ILIKE {like} OR u."Phone" LIKE {like})
                  GROUP BY e."UserId", u."Name", u."Phone", u."CreatedAt"
                ) v
                WHERE {mode} = 'all'
                   OR ({mode} = 'noorder' AND v."OrdersInRange" = 0)
                   OR ({mode} = 'ordered' AND v."OrdersInRange" > 0)
                   OR ({mode} = 'new' AND v."JoinedAt" >= {fromUtc})
                ORDER BY v."LastSeen" DESC
                LIMIT {size} OFFSET {offset}
                """).ToListAsync();

            // COUNT(*) OVER () runs before the outer filter, so count filtered rows separately.
            var total = (await db.Database.SqlQuery<int>($"""
                SELECT COUNT(*)::int AS "Value" FROM (
                  SELECT e."UserId", u."CreatedAt",
                         (SELECT COUNT(*) FROM "Orders" o WHERE o."UserId" = e."UserId" AND o."Status" <> 9 AND NOT o."IsTest"
                            AND o."CreatedAt" >= {fromUtc} AND o."CreatedAt" < {toUtc}) AS oc
                  FROM "AppEvents" e JOIN "Users" u ON u."Id" = e."UserId"
                  WHERE e."OccurredAt" >= {fromUtc} AND e."OccurredAt" < {toUtc}
                    AND u."IsDeleted" = false AND u."Role" = 0
                    AND ({term} = '' OR u."Name" ILIKE {like} OR u."Phone" LIKE {like})
                  GROUP BY e."UserId", u."CreatedAt"
                ) v
                WHERE {mode} = 'all' OR ({mode} = 'noorder' AND v.oc = 0)
                   OR ({mode} = 'ordered' AND v.oc > 0) OR ({mode} = 'new' AND v."CreatedAt" >= {fromUtc})
                """).ToListAsync()).FirstOrDefault();

            string[] stepNames = ["", "Opened the app", "Looked at a service", "Added an item", "Reached checkout", "Placed an order"];
            return Results.Ok(ApiResponse<object>.Ok(new
            {
                from = fromDay.ToString("yyyy-MM-dd"),
                to = toDay.ToString("yyyy-MM-dd"),
                page = pg,
                pageSize = size,
                total,
                items = rows.Select(r => new
                {
                    userId = r.UserId,
                    name = r.Name,
                    phone = r.Phone,
                    joinedAt = r.JoinedAt,
                    firstSeen = r.FirstSeen,
                    lastSeen = r.LastSeen,
                    platform = r.Platform,
                    visits = r.Visits,
                    actions = r.Actions,
                    furthest = stepNames[Math.Clamp(r.Step, 1, 5)],
                    ordersInRange = r.OrdersInRange,
                    totalOrders = r.TotalOrders,
                    isNew = r.JoinedAt >= fromUtc,
                }),
            }));
        });

        // GET /api/admin/insights/visitors/{userId}: one customer's app history.
        group.MapGet("/visitors/{userId:guid}", async (Guid userId, AppDbContext db) =>
        {
            var user = await db.Users.AsNoTracking()
                .Where(u => u.Id == userId)
                .Select(u => new { u.Id, u.Name, u.Phone, u.CreatedAt })
                .FirstOrDefaultAsync();
            if (user == null) return Results.NotFound(ApiResponse.Fail("Customer not found"));

            var events = await db.AppEvents.AsNoTracking()
                .Where(e => e.UserId == userId)
                .OrderByDescending(e => e.OccurredAt)
                .Take(500)
                .Select(e => new { e.Name, e.Screen, e.Platform, e.SessionId, e.OccurredAt, e.PropertiesJson })
                .ToListAsync();
            var orders = await db.Orders.AsNoTracking()
                .Where(o => o.UserId == userId)
                .OrderByDescending(o => o.CreatedAt)
                .Take(50)
                .Select(o => new { o.Id, o.OrderNumber, o.CreatedAt, status = o.Status.ToString(), o.TotalAmount })
                .ToListAsync();

            // All-time figures (the event list itself is capped at 500).
            var sum = (await db.Database.SqlQuery<ActivitySummaryRow>($"""
                SELECT MIN("OccurredAt") AS "FirstSeen", MAX("OccurredAt") AS "LastSeen",
                       COUNT(DISTINCT COALESCE("SessionId", "Id"::text))::int AS "Visits",
                       COUNT(DISTINCT COALESCE("SessionId", "Id"::text)) FILTER (WHERE "OccurredAt" >= now() - interval '30 days')::int AS "Visits30",
                       COUNT(*) FILTER (WHERE "Name" = 'checkout_started')::int AS "Checkouts",
                       COUNT(*) FILTER (WHERE "Name" = 'search')::int AS "Searches",
                       string_agg(DISTINCT "Platform", ',') AS "Platforms"
                FROM "AppEvents" WHERE "UserId" = {userId}
                """).ToListAsync()).FirstOrDefault();

            return Results.Ok(ApiResponse<object>.Ok(new
            {
                summary = sum == null || sum.Visits == 0 ? null : new
                {
                    firstSeen = sum.FirstSeen,
                    lastSeen = sum.LastSeen,
                    visits = sum.Visits,
                    visits30 = sum.Visits30,
                    checkouts = sum.Checkouts,
                    searches = sum.Searches,
                    platforms = (sum.Platforms ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries),
                },
                user = new { userId = user.Id, user.Name, user.Phone, joinedAt = user.CreatedAt },
                events = events.Select(e => new
                {
                    name = e.Name,
                    screen = e.Screen,
                    platform = e.Platform,
                    session = e.SessionId,
                    at = e.OccurredAt,
                    detail = e.Name == "screen_viewed" ? e.Screen : Detail(e.Name, e.PropertiesJson),
                }),
                orders,
            }));
        });

        return group;
    }

    private static async Task<int> CountPeople(AppDbContext db, string name, DateTime from, DateTime to) =>
        (await db.Database.SqlQuery<int>($"""
            SELECT COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Value"
            FROM "AppEvents" WHERE "Name" = {name} AND "OccurredAt" >= {from} AND "OccurredAt" < {to}
            """).ToListAsync()).FirstOrDefault();

    /// One short human line from an event's properties (no personal data is stored there).
    private static string? Detail(string name, string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            var p = doc.RootElement;
            string? S(string k) => p.TryGetProperty(k, out var v) ? (v.ValueKind == JsonValueKind.String ? v.GetString() : v.ToString()) : null;
            return name switch
            {
                "search" => S("term") is { } term ? $"“{term}”" + (S("found") == "False" || S("found") == "false" ? " · no result" : "") : null,
                "service_viewed" or "home_service_tapped" => S("service_name"),
                "item_added" or "item_removed" => S("item_name") is { } item ? $"{item} · {S("service_name")}" : S("service_name"),
                "checkout_started" => S("subtotal") is { } st ? $"{S("items") ?? "?"} items · ₹{(decimal.TryParse(st, NumberStyles.Any, CultureInfo.InvariantCulture, out var sv) ? sv.ToString("0.##", CultureInfo.InvariantCulture) : st)}" : null,
                "order_placed" => S("order_number"),
                "coupon_applied" => S("code"),
                _ => null,
            };
        }
        catch (JsonException) { return null; }
    }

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
    private sealed class ActivitySummaryRow
    {
        public DateTime? FirstSeen { get; set; }
        public DateTime? LastSeen { get; set; }
        public int Visits { get; set; }
        public int Visits30 { get; set; }
        public int Checkouts { get; set; }
        public int Searches { get; set; }
        public string? Platforms { get; set; }
    }
    private sealed class VisitorListRow
    {
        public Guid UserId { get; set; }
        public string? Name { get; set; }
        public string Phone { get; set; } = "";
        public DateTime JoinedAt { get; set; }
        public DateTime FirstSeen { get; set; }
        public DateTime LastSeen { get; set; }
        public string Platform { get; set; } = "";
        public int Visits { get; set; }
        public int Actions { get; set; }
        public int Step { get; set; }
        public int OrdersInRange { get; set; }
        public int TotalOrders { get; set; }
        public int Total { get; set; }
    }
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
