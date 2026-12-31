namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>Dedicated aggregate feed. The key cannot access order or customer exports.</summary>
public static class AgentHqEndpoints
{
    public sealed record Totals(int Paid = 0, decimal Value = 0, int Active = 0,
        int Placed = 0, int Cancelled = 0, int PreviousPlaced = 0, int PreviousPaid = 0,
        decimal PreviousValue = 0);

    public static DateTime WindowStart(DateTime nowUtc) =>
        nowUtc.AddMinutes(330).Date.AddDays(-6).AddMinutes(-330);

    public static IQueryable<Totals> Summary(IQueryable<Order> orders, DateTime nowUtc)
    {
        var start = WindowStart(nowUtc);
        // Match the elapsed portion of today with the same time last week.
        var previousStart = start.AddDays(-7);
        var previousEnd = nowUtc.AddDays(-7);
        return orders.Where(o => !o.IsTest && !o.User.IsTestCustomer && o.CreatedAt <= nowUtc)
            .Where(o => o.CreatedAt >= previousStart || o.DeliveredAt >= previousStart
                        || (o.Status != OrderStatus.Cancelled && o.Status != OrderStatus.Delivered))
            .Select(o => new
            {
                o.CreatedAt, o.Status, o.TotalAmount,
                Paid = o.Status == OrderStatus.Delivered && o.PaymentStatus == PaymentStatus.Captured
                       && o.DeliveredAt >= start && o.DeliveredAt <= nowUtc,
                PreviousPaid = o.Status == OrderStatus.Delivered && o.PaymentStatus == PaymentStatus.Captured
                       && o.DeliveredAt >= previousStart && o.DeliveredAt <= previousEnd
            })
            .GroupBy(o => 1)
            .Select(g => new Totals(
                g.Count(o => o.Paid),
                g.Sum(o => o.Paid ? o.TotalAmount : 0m),
                g.Count(o => o.Status != OrderStatus.Delivered && o.Status != OrderStatus.Cancelled),
                g.Count(o => o.CreatedAt >= start),
                g.Count(o => o.CreatedAt >= start && o.Status == OrderStatus.Cancelled),
                g.Count(o => o.CreatedAt >= previousStart && o.CreatedAt <= previousEnd),
                g.Count(o => o.PreviousPaid),
                g.Sum(o => o.PreviousPaid ? o.TotalAmount : 0m)));
    }

    public static void MapAgentHqEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/integration/agent-hq/summary", async (HttpContext ctx, IConfiguration config,
            AppDbContext db, CancellationToken ct) =>
        {
            ctx.Response.Headers.CacheControl = "no-store";
            if (!IntegrationEndpoints.ValidKey(ctx.Request.Headers["X-Agent-HQ-Key"].ToString(),
                config["Integrations:AgentHq:KeySha256"])) return Results.Unauthorized();

            var now = DateTime.UtcNow;
            var totals = await Summary(db.Orders.AsNoTracking(), now).SingleOrDefaultAsync(ct)
                         ?? new Totals();
            return Results.Ok(new { since = WindowStart(now), asOf = now, totals.Paid, totals.Value, totals.Active,
                totals.Placed, totals.Cancelled, totals.PreviousPlaced, totals.PreviousPaid, totals.PreviousValue });
        }).WithTags("Agent HQ");
    }
}
