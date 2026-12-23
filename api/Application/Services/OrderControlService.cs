namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public record SetOrderAlarmRequest(string Mode, string? Reason = null);
public record SetOrderTestRequest(bool IsTest);
public record SetCustomerTestRequest(bool IsTestCustomer);
public record CustomerTestResult(Guid CustomerId, bool IsTestCustomer, int OpenOrdersMarked);
public record CancelTestOrdersResult(int Cancelled, int Skipped, List<string> SkippedOrders);

/// <summary>
/// Per-order alarm control and test flags, shared by the admin panel and the
/// ops app. Every action checks its permission here (the caller passes the
/// signed-in person's permission set) and is logged with who did it.
/// </summary>
public class OrderControlService
{
    public const int MaxReason = 200;

    private readonly AppDbContext _db;
    private readonly ILogger<OrderControlService> _logger;
    private readonly IRealtimePusher? _pusher;

    public OrderControlService(AppDbContext db, ILogger<OrderControlService> logger, IRealtimePusher? pusher = null)
    {
        _db = db;
        _logger = logger;
        _pusher = pusher;
    }

    private static bool Has(IReadOnlySet<string> perms, string key) =>
        perms.Contains(Permissions.Wildcard) || perms.Contains(key);

    private async Task<string> ActorNameAsync(Guid actorId) =>
        await _db.Users.AsNoTracking().Where(u => u.Id == actorId)
            .Select(u => u.Name ?? u.Email ?? u.Phone).FirstOrDefaultAsync() ?? "Staff";

    private async Task<OrderAlarmDto?> AlarmDtoAsync(Guid orderId)
    {
        var o = await _db.Orders.AsNoTracking().Include(x => x.User).FirstOrDefaultAsync(x => x.Id == orderId);
        if (o == null) return null;
        var testMode = o.IsTest && o.AlarmMode == OrderAlarmMode.Normal
            ? await new OrderAlarmResolver(_db).TestModeAsync() : null;
        return new OrderAlarmDto(o.AlarmMode.ToString(), o.IsTest,
            OrderAlarmPolicy.Effective(o.AlarmMode, o.IsTest, testMode),
            o.AlarmChangedBy, o.AlarmChangedAt, o.AlarmReason,
            o.User?.IsTestCustomer ?? false, OrderAlarmPolicy.IsPaidOnline(o), o.UserId);
    }

    /// <summary>Ops job lists refresh on any Rider-group push.</summary>
    private async Task RefreshListsAsync(Guid orderId, string orderNumber)
    {
        if (_pusher == null) return;
        try
        {
            await _pusher.PushToRoleAsync("Rider", "OrderUpdated", new { orderId, orderNumber, status = "AlarmChanged" });
        }
        catch { /* best-effort */ }
    }

    public async Task<Result<OrderAlarmDto>> SetAlarmAsync(Guid orderId, Guid actorId, IReadOnlySet<string> perms,
        SetOrderAlarmRequest request)
    {
        if (!Has(perms, Permissions.AlarmsStopOrder))
            return Result<OrderAlarmDto>.Forbidden("You don't have permission to stop alarms for orders.");
        var mode = OrderAlarmPolicy.ParseMode(request?.Mode);
        if (mode == null) return Result<OrderAlarmDto>.Failure("Mode must be Normal, Silent or Off.");
        var reason = request!.Reason?.Trim();
        if (reason?.Length > MaxReason) reason = reason[..MaxReason];
        if (string.IsNullOrEmpty(reason)) reason = null;

        var order = await _db.Orders.FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<OrderAlarmDto>.NotFound("Order not found");

        var before = order.AlarmMode;
        var who = await ActorNameAsync(actorId);
        order.AlarmMode = mode.Value;
        order.AlarmChangedBy = who.Length > 100 ? who[..100] : who;
        order.AlarmChangedAt = DateTime.UtcNow;
        order.AlarmReason = reason;
        order.UpdatedAt = DateTime.UtcNow;
        await _db.SaveChangesAsync();

        _logger.LogInformation("Order {OrderNumber} alarm {Before} → {After} by {ActorId} ({Who}); reason: {Reason}",
            order.OrderNumber, before, mode.Value, actorId, who, reason ?? "-");
        await RefreshListsAsync(order.Id, order.OrderNumber);
        return Result<OrderAlarmDto>.Success((await AlarmDtoAsync(order.Id))!);
    }

    public async Task<Result<OrderAlarmDto>> SetTestAsync(Guid orderId, Guid actorId, IReadOnlySet<string> perms,
        SetOrderTestRequest request)
    {
        if (!Has(perms, Permissions.OrdersMarkTest))
            return Result<OrderAlarmDto>.Forbidden("You don't have permission to mark test orders.");
        var order = await _db.Orders.FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<OrderAlarmDto>.NotFound("Order not found");
        if (request.IsTest && OrderAlarmPolicy.IsPaidOnline(order))
            return Result<OrderAlarmDto>.Failure("This order was paid online, so it can't be a test order. Refund it first.");

        if (order.IsTest != request.IsTest)
        {
            order.IsTest = request.IsTest;
            order.UpdatedAt = DateTime.UtcNow;
            await _db.SaveChangesAsync();
            _logger.LogInformation("Order {OrderNumber} marked {Kind} by {ActorId}",
                order.OrderNumber, request.IsTest ? "TEST" : "real", actorId);
            await RefreshListsAsync(order.Id, order.OrderNumber);
        }
        return Result<OrderAlarmDto>.Success((await AlarmDtoAsync(order.Id))!);
    }

    /// <summary>
    /// Marks a customer as a test customer (or not). Marking also flags their
    /// open orders (not delivered / cancelled, not paid online) as test.
    /// </summary>
    public async Task<Result<CustomerTestResult>> SetCustomerTestAsync(Guid customerId, Guid actorId,
        IReadOnlySet<string> perms, SetCustomerTestRequest request)
    {
        if (!Has(perms, Permissions.OrdersMarkTest))
            return Result<CustomerTestResult>.Forbidden("You don't have permission to mark test customers.");
        var user = await _db.Users.FirstOrDefaultAsync(u => u.Id == customerId && u.Role == UserRole.Customer);
        if (user == null) return Result<CustomerTestResult>.NotFound("Customer not found");

        user.IsTestCustomer = request.IsTestCustomer;
        var marked = 0;
        if (request.IsTestCustomer)
        {
            var open = await _db.Orders
                .Where(o => o.UserId == customerId && !o.IsTest
                    && o.Status != OrderStatus.Delivered && o.Status != OrderStatus.Cancelled)
                .ToListAsync();
            foreach (var o in open.Where(o => !OrderAlarmPolicy.IsPaidOnline(o)))
            {
                o.IsTest = true;
                o.UpdatedAt = DateTime.UtcNow;
                marked++;
            }
        }
        await _db.SaveChangesAsync();
        _logger.LogInformation("Customer {CustomerId} test customer = {IsTest} by {ActorId} ({Marked} open orders marked test)",
            customerId, request.IsTestCustomer, actorId, marked);
        return Result<CustomerTestResult>.Success(new CustomerTestResult(customerId, user.IsTestCustomer, marked));
    }

    /// <summary>
    /// Cancels every open test order that can still be cancelled (Pending /
    /// Confirmed / Rider assigned), through the normal cancel logic (gives
    /// back coins, wallet and codes; tells the customer). Needs
    /// orders.mark_test and orders.edit.
    /// </summary>
    public async Task<Result<CancelTestOrdersResult>> CancelAllTestOrdersAsync(Guid actorId, IReadOnlySet<string> perms,
        IOrderService orders)
    {
        if (!Has(perms, Permissions.OrdersMarkTest) || !Has(perms, "orders.edit"))
            return Result<CancelTestOrdersResult>.Forbidden("You need 'Mark test orders' and 'Update status' to cancel test orders.");
        var open = await _db.Orders.AsNoTracking()
            .Where(o => o.IsTest && o.Status != OrderStatus.Delivered && o.Status != OrderStatus.Cancelled)
            .OrderBy(o => o.CreatedAt)
            .Select(o => new { o.Id, o.OrderNumber })
            .ToListAsync();
        var cancelled = 0;
        var skipped = new List<string>();
        foreach (var o in open)
        {
            var r = await orders.UpdateOrderStatusAsync(o.Id, nameof(OrderStatus.Cancelled));
            if (r.IsSuccess) cancelled++;
            else skipped.Add($"{o.OrderNumber}: {r.Error}");
        }
        _logger.LogInformation("Bulk cancel of test orders by {ActorId}: {Cancelled} cancelled, {Skipped} skipped",
            actorId, cancelled, skipped.Count);
        return Result<CancelTestOrdersResult>.Success(new CancelTestOrdersResult(cancelled, skipped.Count, skipped));
    }
}
