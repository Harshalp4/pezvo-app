namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Npgsql;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Creates a throwaway Postgres database with every migration applied, so the
/// tests exercise the real unique indexes, xmin concurrency and transactions
/// (an in-memory provider would silently skip all three). Dropped at the end.
/// Server: PEZVO_TEST_PG, default the local dev server.
/// </summary>
public sealed class PostgresFixture : IAsyncLifetime
{
    private readonly string _server =
        Environment.GetEnvironmentVariable("PEZVO_TEST_PG")
        ?? $"Host=localhost;Port=5432;Username={Environment.UserName}";
    private readonly string _dbName = "pezvo_test_" + Guid.NewGuid().ToString("N")[..10];
    public string ConnectionString => $"{_server};Database={_dbName};Include Error Detail=true";

    public AppDbContext NewContext() =>
        new(new DbContextOptionsBuilder<AppDbContext>().UseNpgsql(ConnectionString).Options);

    public async Task InitializeAsync()
    {
        await using var ctx = NewContext();
        await ctx.Database.MigrateAsync();
    }

    public async Task DisposeAsync()
    {
        NpgsqlConnection.ClearAllPools();
        await using var conn = new NpgsqlConnection($"{_server};Database=postgres");
        await conn.OpenAsync();
        await using var cmd = new NpgsqlCommand($"DROP DATABASE IF EXISTS \"{_dbName}\" WITH (FORCE)", conn);
        await cmd.ExecuteNonQueryAsync();
    }

    public async Task SetModeAsync(string mode)
    {
        await using var db = NewContext();
        var row = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == "garment_tracking_mode");
        if (row == null)
            db.AppConfigs.Add(new AppConfig { Id = Guid.NewGuid(), Key = "garment_tracking_mode", Value = mode, IsActive = true });
        else row.Value = mode;
        await db.SaveChangesAsync();
    }

    public async Task SetConfigAsync(string key, string value)
    {
        await using var db = NewContext();
        var row = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == key);
        if (row == null)
            db.AppConfigs.Add(new AppConfig { Id = Guid.NewGuid(), Key = key, Value = value, IsActive = true });
        else row.Value = value;
        await db.SaveChangesAsync();
    }

    /// <summary>
    /// One customer order with the given lines, e.g. ("Wash + Iron", "clothes", "Shirt", 3).
    /// Status PickedUp with the rider drop already verified (ready for intake).
    /// </summary>
    public async Task<SeededOrder> SeedOrderAsync(OrderStatus status = OrderStatus.PickedUp,
        params (string Service, string Category, string? Garment, int Qty)[] lines)
    {
        await using var db = NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        var user = new User
        {
            Id = u, FirebaseUid = "test-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Test Customer", ReferralCode = tag[..8].ToUpperInvariant(),
        };
        var staff = new User
        {
            Id = Guid.NewGuid(), FirebaseUid = "staff-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Test Staff", ReferralCode = tag[8..16].ToUpperInvariant(), Role = UserRole.FacilityStaff,
        };
        var addr = new Address { Id = Guid.NewGuid(), UserId = u, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        var order = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZT-" + tag[..12].ToUpperInvariant(), UserId = u, AddressId = addr.Id,
            Status = status, FacilityStage = status == OrderStatus.InProcess ? "AtFacility" : null,
        };
        db.Users.AddRange(user, staff);
        db.Addresses.Add(addr);
        db.Orders.Add(order);
        foreach (var (svcName, cat, garment, qty) in lines)
        {
            var svc = await db.Services.FirstOrDefaultAsync(s => s.Name == svcName && s.Category == cat);
            if (svc == null)
            {
                svc = new Service { Id = Guid.NewGuid(), Name = svcName, Category = cat, PricePerPiece = 50 };
                db.Services.Add(svc);
                await db.SaveChangesAsync();
            }
            db.OrderItems.Add(new OrderItem
            {
                Id = Guid.NewGuid(), OrderId = order.Id, ServiceId = svc.Id, ServiceName = svcName,
                GarmentTypeName = garment, Quantity = qty, PricePerPiece = 50, Subtotal = 50 * qty,
                CreatedAt = DateTime.UtcNow.AddSeconds(db.ChangeTracker.Entries<OrderItem>().Count()),
            });
        }
        if (status == OrderStatus.PickedUp)
        {
            var rider = new Rider { Id = Guid.NewGuid(), UserId = staff.Id };
            db.Riders.Add(rider);
            db.OrderAssignments.Add(new OrderAssignment
            {
                Id = Guid.NewGuid(), OrderId = order.Id, RiderId = rider.Id, Type = AssignmentType.Pickup,
                Status = AssignmentStatus.ReceivedAtFacility,
            });
        }
        await db.SaveChangesAsync();
        return new SeededOrder(order.Id, staff.Id, order.OrderNumber);
    }
}

public record SeededOrder(Guid OrderId, Guid StaffId, string OrderNumber);

[CollectionDefinition("pg")]
public class PgCollection : ICollectionFixture<PostgresFixture> { }
