using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Endpoints;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public class AgentHqTests
{
    [Fact]
    public void Counts_only_paid_deliveries_in_the_seven_IST_dates()
    {
        var now = new DateTime(2026,12,31,18,30,0,DateTimeKind.Utc);
        var start = AgentHqEndpoints.WindowStart(now);
        Assert.Equal(new DateTime(2026,12,25,18,30,0,DateTimeKind.Utc), start);
        Order Paid() => new() { CreatedAt = start.AddDays(-1), User = new User(),
            DeliveredAt = start, PaymentStatus = PaymentStatus.Captured, Status = OrderStatus.Delivered, TotalAmount = 500 };
        var rows = Enumerable.Range(0,8).Select(_ => Paid()).ToList();
        rows[1].PaymentStatus = PaymentStatus.Refunded;
        rows[2].DeliveredAt = start.AddSeconds(-1);
        rows[3].IsTest = true;
        rows[4].User.IsTestCustomer = true;
        rows[5].Status = OrderStatus.Cancelled;
        rows[6].Status = OrderStatus.InProcess;
        rows[7].DeliveredAt = null;
        Assert.Equal(new AgentHqEndpoints.Totals(1,500,1,PreviousPlaced:6),AgentHqEndpoints.Summary(rows.AsQueryable(),now).Single());
        Assert.False(IntegrationEndpoints.ValidKey(null,null));
    }

    [Fact]
    public void Compares_equal_windows_and_separates_orders_from_revenue()
    {
        var now = new DateTime(2026,12,31,8,0,0,DateTimeKind.Utc);
        var start = AgentHqEndpoints.WindowStart(now);
        Order Row(DateTime time, OrderStatus status) => new() { CreatedAt = time, User = new User(),
            DeliveredAt = time, PaymentStatus = PaymentStatus.Captured, Status = status, TotalAmount = 250.25m };
        var rows = new[] {
            Row(start, OrderStatus.Delivered), Row(now, OrderStatus.Delivered),
            Row(now, OrderStatus.Cancelled), Row(now, OrderStatus.Pending),
            Row(now.AddDays(-7), OrderStatus.Delivered), Row(start.AddDays(-7), OrderStatus.Delivered),
            Row(now.AddDays(-7).AddSeconds(1), OrderStatus.Delivered),
            Row(now.AddSeconds(1), OrderStatus.Delivered), Row(start.AddDays(-20), OrderStatus.InProcess)
        };
        rows[1].PaymentStatus = PaymentStatus.Pending;
        Assert.Equal(new AgentHqEndpoints.Totals(1,250.25m,2,4,1,2,2,500.50m),
            AgentHqEndpoints.Summary(rows.AsQueryable(),now).Single());
        Assert.Empty(AgentHqEndpoints.Summary(Array.Empty<Order>().AsQueryable(),now));
    }

    [Fact]
    public void Rejects_missing_malformed_and_wrong_credentials()
    {
        var key = new string('a', 48);
        var hash = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(key)));
        Assert.False(IntegrationEndpoints.ValidKey(key, null));
        Assert.False(IntegrationEndpoints.ValidKey(key, new string('z',64)));
        Assert.False(IntegrationEndpoints.ValidKey(null, hash));
        Assert.False(IntegrationEndpoints.ValidKey(key+"x", hash));
        Assert.True(IntegrationEndpoints.ValidKey(key, hash));
    }

    [Fact]
    public void Summary_translates_to_a_single_database_query()
    {
        using var db = new AppDbContext(new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql("Host=localhost;Database=never_opened").Options);
        var sql = AgentHqEndpoints.Summary(db.Orders,DateTime.UtcNow).ToQueryString();
        Assert.Contains("SUM(",sql.ToUpperInvariant());
        Assert.DoesNotContain("Phone",sql);
    }
}
