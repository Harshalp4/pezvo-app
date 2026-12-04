namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Analytics;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services;
using Pezvo.API.Infrastructure.Data;

public static class AnalyticsEndpoints
{
    // Booking funnel, in order. Users are counted once per step.
    private static readonly string[] Funnel =
        ["app_opened", "service_viewed", "item_added", "checkout_started", "order_placed"];

    public static RouteGroupBuilder MapAnalyticsEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/events").WithTags("Analytics");

        // Apps batch customer actions here. Anonymous on purpose (guests and
        // pre-login steps count too); the user is taken from a valid JWT when
        // present, never from the body. The policy drops PII keys and bad names.
        group.MapPost("/", async (AnalyticsEventBatch batch, HttpContext http, AppDbContext db) =>
        {
            if (batch?.Events is { Count: > AnalyticsEventPolicy.MaxEventsPerBatch })
                return Results.BadRequest(ApiResponse<object>.Fail(
                    $"Too many events: max {AnalyticsEventPolicy.MaxEventsPerBatch} per request"));

            Guid? userId = http.User?.Identity?.IsAuthenticated == true &&
                           Guid.TryParse(http.User.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var uid)
                ? uid
                : null;
            var rows = AnalyticsEventPolicy.ToRows(batch, userId, DateTime.UtcNow);
            if (rows.Count > 0)
            {
                db.AppEvents.AddRange(rows);
                await db.SaveChangesAsync();
            }
            return Results.Ok(ApiResponse<AnalyticsEventsAcceptedDto>.Ok(new AnalyticsEventsAcceptedDto(rows.Count)));
        })
        .AllowAnonymous()
        .RequireRateLimiting("events");

        return group;
    }

    public static RouteGroupBuilder MapAdminAnalyticsEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/analytics")
            .WithTags("Admin Analytics")
            .RequireAuthorization("AdminOnly");

        // GET /api/admin/analytics/summary?days=7
        group.MapGet("/summary", async (int? days, AppDbContext db) =>
        {
            var d = Math.Clamp(days ?? 7, 1, 365);
            var since = DateTime.UtcNow.AddDays(-d);

            // A person = signed-in user if known, else the install id.
            var funnelCounts = await db.Database.SqlQuery<NameCount>($"""
                SELECT "Name" AS "Key", COUNT(DISTINCT COALESCE("UserId"::text, "AnonymousId"))::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = ANY({Funnel})
                GROUP BY "Name"
                """).ToListAsync();
            var funnel = Funnel
                .Select(step => new AnalyticsFunnelStepDto(step,
                    funnelCounts.FirstOrDefault(c => c.Key == step)?.Count ?? 0))
                .ToList();

            var topEvents = await db.AppEvents.AsNoTracking()
                .Where(e => e.OccurredAt >= since)
                .GroupBy(e => e.Name)
                .Select(g => new AnalyticsEventCountDto(g.Key, g.Count()))
                .OrderByDescending(x => x.Count).ThenBy(x => x.Name)
                .Take(20).ToListAsync();

            // Searches that found nothing: services customers want that we don't list.
            var noResults = await db.Database.SqlQuery<NameCount>($"""
                SELECT lower(trim("PropertiesJson"->>'term')) AS "Key", COUNT(*)::int AS "Count"
                FROM "AppEvents"
                WHERE "OccurredAt" >= {since} AND "Name" = 'search'
                  AND jsonb_typeof("PropertiesJson"->'found') = 'boolean'
                  AND ("PropertiesJson"->>'found')::boolean = false
                  AND coalesce(trim("PropertiesJson"->>'term'), '') <> ''
                GROUP BY 1
                ORDER BY 2 DESC, 1
                LIMIT 20
                """).ToListAsync();

            return Results.Ok(ApiResponse<AnalyticsSummaryDto>.Ok(new AnalyticsSummaryDto(
                funnel,
                topEvents,
                noResults.Select(r => new AnalyticsSearchTermDto(r.Key, r.Count)).ToList())));
        });

        return group;
    }

    private sealed class NameCount
    {
        public string Key { get; set; } = string.Empty;
        public int Count { get; set; }
    }
}
