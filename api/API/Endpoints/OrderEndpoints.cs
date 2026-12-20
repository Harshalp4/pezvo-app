namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;

public static class OrderEndpoints
{
    public static RouteGroupBuilder MapOrderEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/orders").WithTags("Orders").RequireAuthorization();

        group.MapPost("/", async (ClaimsPrincipal user, CreateOrderRequest request, IOrderService orderService) =>
        {
            var result = await orderService.CreateOrderAsync(user.GetUserId(), request);
            return result.ToResult();
        }).WithValidation<CreateOrderRequest>().RequireRateLimiting("orders");

        // POST /api/orders/preview — same body as POST /api/orders. Returns the
        // bill exactly as placing the order would compute it (minimum-order
        // top-up, discounts, wallet, care levels) without saving anything.
        group.MapPost("/preview", async (ClaimsPrincipal user, CreateOrderRequest request, IOrderService orderService) =>
        {
            var result = await orderService.PreviewOrderAsync(user.GetUserId(), request);
            return result.ToResult();
        }).WithValidation<CreateOrderRequest>();

        group.MapGet("/", async (ClaimsPrincipal user, int page, int pageSize, IOrderService orderService) =>
        {
            var result = await orderService.GetUserOrdersAsync(user.GetUserId(), page > 0 ? page : 1, pageSize > 0 ? Math.Min(pageSize, 50) : 10);
            return result.ToResult();
        });

        group.MapGet("/{id:guid}", async (Guid id, ClaimsPrincipal user, IOrderService orderService,
            IAzureBlobService blob, Pezvo.API.Application.Services.DeliverySlots.CustomerOrderExtras extras) =>
        {
            var result = await orderService.GetOrderDetailAsync(id, user.GetUserId());
            // Promised time, earliest delivery day, garments with signed photos,
            // care promises per line.
            if (result.IsSuccess)
                result = Result<OrderDetailDto>.Success(await extras.EnrichAsync(result.Value!));
            // Pickup photos live in private storage: hand the customer
            // short-lived signed links, or the app can't load them.
            if (result.IsSuccess && result.Value!.PickupPhotoUrls.Count > 0)
            {
                var signed = result.Value.PickupPhotoUrls
                    .Select(u => { try { return blob.GenerateSasUrl(u, 60); } catch { return u; } })
                    .ToList();
                result = Result<OrderDetailDto>.Success(result.Value with { PickupPhotoUrls = signed });
            }
            return result.ToResult();
        });

        group.MapPatch("/{id:guid}/status", async (Guid id, UpdateOrderStatusRequest request, IOrderService orderService) =>
        {
            var result = await orderService.UpdateOrderStatusAsync(id, request.Status);
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        // Customer-facing pickup/delivery OTP confirmation endpoints were
        // removed: pickup OTP is now handled directly inside the rider flow
        // (rider's "confirm pickup" call skips the OTP step entirely) and
        // delivery no longer requires a customer OTP at all. The old
        // endpoints had an IDOR bug — they took no user context — so they
        // are intentionally not just guarded, they're gone.

        // POST /api/orders/{id}/repeat — the original order id comes from the
        // route (matches the shipped app, which posts to /{id}/repeat with only
        // addressId/pickupSlotId in the body).
        group.MapPost("/{id:guid}/repeat", async (Guid id, ClaimsPrincipal user, RepeatOrderRequest request, IOrderService orderService) =>
        {
            var result = await orderService.RepeatOrderAsync(user.GetUserId(), request with { OriginalOrderId = id });
            return result.ToResult();
        });

        // POST /api/orders/{id}/rating — customer submits a star rating
        // (1–5) and optional comment after delivery.
        group.MapPost("/{id:guid}/rating", async (Guid id, ClaimsPrincipal user, OrderRatingRequest request, IOrderService orderService) =>
        {
            var result = await orderService.SubmitRatingAsync(user.GetUserId(), id, request.Rating, request.Comment);
            return result.ToResult();
        });

        // POST /api/orders/{id}/cancel — customer-initiated cancellation.
        // Allowed only while the order is pre-pickup (Pending / Confirmed /
        // RiderAssigned). Server enforces the policy; the client UI only
        // hides the button for additional clarity.
        group.MapPost("/{id:guid}/cancel", async (Guid id, ClaimsPrincipal user, CancelOrderRequest? request, IOrderService orderService) =>
        {
            var result = await orderService.CancelOrderAsync(id, user.GetUserId(), request?.Reason);
            return result.ToResult();
        });

        // POST /api/orders/{id}/reschedule — customer moves the pickup to a
        // different slot/date. Allowed only before the bag is picked up.
        group.MapPost("/{id:guid}/reschedule", async (Guid id, ClaimsPrincipal user, RescheduleOrderRequest request, IOrderService orderService) =>
        {
            var result = await orderService.RescheduleOrderAsync(
                id, user.GetUserId(), request.PickupSlotId, request.PickupDate);
            return result.ToResult();
        });

        // PATCH /api/orders/{id}/address — customer moves the pickup (and
        // return delivery) to another saved address. Same window as reschedule:
        // only before the bag is picked up.
        group.MapPatch("/{id:guid}/address", async (Guid id, ClaimsPrincipal user, ChangeOrderAddressRequest request, IOrderService orderService) =>
        {
            var result = await orderService.ChangeOrderAddressAsync(
                id, user.GetUserId(), request.AddressId);
            return result.ToResult();
        });

        // PATCH /api/orders/{id}/items — customer adds/edits items on a
        // pre-pickup order. Tighter status window than the rider endpoint
        // (rider can still edit while at the customer's door; customer
        // cannot once a rider is dispatched-and-physically-on-site).
        group.MapPatch("/{id:guid}/items", async (Guid id, ClaimsPrincipal user, UpdateOrderItemsRequest request, IOrderService orderService) =>
        {
            var userId = user.GetUserId();
            // GetOrderDetailAsync does the ownership + existence check
            // and returns NotFound for foreign orders (no ID leak).
            var detail = await orderService.GetOrderDetailAsync(id, userId);
            if (!detail.IsSuccess)
                return detail.ToResult();

            // Tighter customer-side window: customer can add items only
            // while the order has not entered active pickup. Once the
            // rider is at the door or has the bag, items belong to ops.
            var status = detail.Value!.Status;
            var customerEditable =
                status == "Pending" ||
                status == "Confirmed" ||
                status == "RiderAssigned";
            if (!customerEditable)
            {
                return Result<OrderDetailDto>.Failure(
                    "Items can't be changed once the rider is on the way. Please tell the rider at pickup.")
                    .ToResult();
            }

            var result = await orderService.UpdateOrderItemsAsync(id, request.Items, request.CareLevel);
            return result.ToResult();
        });

        return group;
    }
}
