namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.DeliverySlots;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Delivery date + slot for an order.
///   Customer: GET /api/slots/delivery (while booking), GET /api/orders/{id}/delivery-slots,
///             PUT /api/orders/{id}/delivery-slot (until out for delivery).
///   Staff:    GET|PUT /api/facility/orders/{id}/delivery-slot(s) (ops app),
///             GET|PUT /api/admin/orders/{id}/delivery-slot(s) (admin) — may override
///             the earliest-time and capacity rules, e.g. after calling the customer.
/// </summary>
public static class DeliverySlotEndpoints
{
    public static void MapDeliverySlotEndpoints(this IEndpointRouteBuilder routes)
    {
        // ── Booking (anonymous, like /api/slots) ─────────────────────────────
        routes.MapGet("/api/slots/delivery", async (DateOnly? pickupDate, Guid? pickupSlotId, string? careLevel,
            bool? express, bool? urgent, DeliverySlotService svc) =>
        {
            var options = await svc.OptionsForBookingAsync(pickupDate, pickupSlotId, careLevel,
                express ?? false, urgent ?? false);
            return Result<DeliverySlotOptionsDto>.Success(options).ToResult();
        }).WithTags("Slots").AllowAnonymous();

        // ── Customer ─────────────────────────────────────────────────────────
        var customer = routes.MapGroup("/api/orders").WithTags("Orders").RequireAuthorization();

        customer.MapGet("/{id:guid}/delivery-slots", async (Guid id, ClaimsPrincipal user, AppDbContext db,
            DeliverySlotService svc) =>
        {
            var order = await db.Orders.AsNoTracking().Include(o => o.PickupSlot)
                .FirstOrDefaultAsync(o => o.Id == id && o.UserId == user.GetUserId());
            if (order == null) return Result<DeliverySlotOptionsDto>.NotFound("Order not found").ToResult();
            return Result<DeliverySlotOptionsDto>.Success(await svc.OptionsForOrderAsync(order, staff: false)).ToResult();
        });

        customer.MapPut("/{id:guid}/delivery-slot", async (Guid id, SetDeliverySlotRequest request,
            ClaimsPrincipal user, DeliverySlotService svc, IOrderService orders, CustomerOrderExtras extras,
            IRealtimePusher pusher) =>
        {
            var userId = user.GetUserId();
            var r = await svc.SetAsync(id, userId, request);
            if (!r.IsSuccess) return Result<OrderDetailDto>.Failure(r.Error!, r.StatusCode).ToResult();
            _ = pusher.PushToRoleAsync("FacilityStaff", "OrderUpdated", new { orderId = id });
            var detail = await orders.GetOrderDetailAsync(id, userId);
            if (!detail.IsSuccess) return detail.ToResult();
            return Result<OrderDetailDto>.Success(await extras.EnrichAsync(detail.Value!)).ToResult();
        });

        // ── Ops app (FacilityStaff / Operator / Admin) ───────────────────────
        var facility = routes.MapGroup("/api/facility").WithTags("Facility")
            .RequireAuthorization("FacilityStaffOnly").RequireFacilityDesk();

        facility.MapGet("/orders/{id:guid}/delivery-slots", async (Guid id, AppDbContext db, DeliverySlotService svc) =>
            await StaffOptionsAsync(id, db, svc));

        facility.MapPut("/orders/{id:guid}/delivery-slot", async (Guid id, SetDeliverySlotRequest request,
            AppDbContext db, DeliverySlotService svc, INotificationService notify, IAzureBlobService blob,
            IRealtimePusher pusher) =>
        {
            var r = await StaffSetAsync(id, request, svc, notify, pusher);
            if (r != null) return r;
            var order = await db.Orders.AsNoTracking()
                .Include(o => o.User).Include(o => o.Items).Include(o => o.PickupSlot).Include(o => o.DeliverySlot)
                .FirstAsync(o => o.Id == id);
            return Result<object>.Success(FacilityEndpoints.BuildDetail(order, blob)).ToResult();
        });

        // ── Admin web ────────────────────────────────────────────────────────
        var admin = routes.MapGroup("/api/admin").WithTags("Admin").RequireAuthorization("AdminOnly");
        admin.AddEndpointFilter(AdminPermission);

        admin.MapGet("/orders/{id:guid}/delivery-slots", async (Guid id, AppDbContext db, DeliverySlotService svc) =>
            await StaffOptionsAsync(id, db, svc));

        admin.MapPut("/orders/{id:guid}/delivery-slot", async (Guid id, SetDeliverySlotRequest request,
            DeliverySlotService svc, INotificationService notify, IRealtimePusher pusher, IAdminService adminService,
            CustomerOrderExtras extras) =>
        {
            var r = await StaffSetAsync(id, request, svc, notify, pusher);
            if (r != null) return r;
            var detail = await adminService.GetOrderDetailForAdminAsync(id);
            if (!detail.IsSuccess) return detail.ToResult();
            return Result<OrderDetailDto>.Success(await extras.EnrichAsync(detail.Value!)).ToResult();
        });
    }

    /// <summary>Same per-permission check the main admin group applies.</summary>
    internal static async ValueTask<object?> AdminPermission(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next)
    {
        var http = ctx.HttpContext;
        var perms = http.User.FindAll("perm").Select(c => c.Value).ToHashSet();
        if (perms.Contains(Permissions.Wildcard)) return await next(ctx);
        var required = Permissions.RequiredFor(http.Request.Method, http.Request.Path.Value ?? string.Empty);
        if (required == null || perms.Contains(required)) return await next(ctx);
        return Results.Json(
            new { success = false, message = "You don't have permission for this action.", data = (object?)null },
            statusCode: StatusCodes.Status403Forbidden);
    }

    private static async Task<IResult> StaffOptionsAsync(Guid id, AppDbContext db, DeliverySlotService svc)
    {
        var order = await db.Orders.AsNoTracking().Include(o => o.PickupSlot).FirstOrDefaultAsync(o => o.Id == id);
        if (order == null) return Result<DeliverySlotOptionsDto>.NotFound("Order not found").ToResult();
        return Result<DeliverySlotOptionsDto>.Success(await svc.OptionsForOrderAsync(order, staff: true)).ToResult();
    }

    /// <summary>Staff change: saves, then tells the customer. Null = success.</summary>
    private static async Task<IResult?> StaffSetAsync(Guid id, SetDeliverySlotRequest request, DeliverySlotService svc,
        INotificationService notify, IRealtimePusher pusher)
    {
        var r = await svc.SetAsync(id, null, request);
        if (!r.IsSuccess) return Result<object>.Failure(r.Error!, r.StatusCode).ToResult();
        var (order, slot) = r.Value;
        if (slot != null && order.DeliveryDate is DateOnly d)
        {
            await notify.SendNotificationAsync(order.UserId, "Delivery time set",
                $"We'll deliver order #{order.OrderNumber} on {DeliverySlotService.Display(d, slot)}.",
                NotificationType.OrderUpdate, order.Id);
        }
        _ = pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
        {
            orderId = order.Id, orderNumber = order.OrderNumber, status = order.Status.ToString(),
        });
        return null;
    }
}
