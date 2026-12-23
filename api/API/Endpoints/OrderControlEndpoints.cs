namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;

/// <summary>
/// Per-order alarm control + test orders. Used by the admin panel and the ops
/// app, so it lives outside /api/admin; every action checks its own
/// permission (see OrderControlService) through IPermissionResolver.
/// </summary>
public static class OrderControlEndpoints
{
    public static void MapOrderControlEndpoints(this IEndpointRouteBuilder routes)
    {
        // Permission keys of this login (ops app shows / hides buttons with it).
        routes.MapGet("/api/users/me/permissions", async (ClaimsPrincipal user, IPermissionResolver permissions) =>
        {
            var perms = await permissions.ForAsync(user);
            return Results.Ok(ApiResponse<object>.Ok(new
            {
                staffRole = PermissionResolver.StaffRoleOf(user),
                permissions = perms.OrderBy(p => p).ToList(),
            }));
        }).RequireAuthorization().WithTags("Users");

        var group = routes.MapGroup("/api/order-controls")
            .WithTags("Order alarms & test orders")
            .RequireAuthorization();

        group.MapPut("/orders/{id:guid}/alarm", async (Guid id, SetOrderAlarmRequest request, ClaimsPrincipal user,
            IPermissionResolver permissions, OrderControlService svc) =>
            (await svc.SetAlarmAsync(id, user.GetUserId(), await permissions.ForAsync(user), request)).ToResult());

        group.MapPut("/orders/{id:guid}/test", async (Guid id, SetOrderTestRequest request, ClaimsPrincipal user,
            IPermissionResolver permissions, OrderControlService svc) =>
            (await svc.SetTestAsync(id, user.GetUserId(), await permissions.ForAsync(user), request)).ToResult());

        group.MapPut("/customers/{id:guid}/test", async (Guid id, SetCustomerTestRequest request, ClaimsPrincipal user,
            IPermissionResolver permissions, OrderControlService svc) =>
            (await svc.SetCustomerTestAsync(id, user.GetUserId(), await permissions.ForAsync(user), request)).ToResult());

        group.MapPost("/test-orders/cancel", async (ClaimsPrincipal user, IPermissionResolver permissions,
            OrderControlService svc, IOrderService orders) =>
            (await svc.CancelAllTestOrdersAsync(user.GetUserId(), await permissions.ForAsync(user), orders)).ToResult());
    }
}
