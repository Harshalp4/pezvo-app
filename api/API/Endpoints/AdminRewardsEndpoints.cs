namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services.Rewards;

/// <summary>
/// Admin: convert every customer's remaining coins to Pezvo Cash. Preview needs
/// settings.manage; the conversion itself needs rewards.convert_coins
/// (Permissions.RequiredFor). Never runs automatically.
/// </summary>
public static class AdminRewardsEndpoints
{
    public static RouteGroupBuilder MapAdminRewardsEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/rewards")
            .WithTags("Admin Rewards")
            .RequireAuthorization("AdminOnly");

        group.MapGet("/convert-coins/preview", async (bool? skipTestCustomers, CoinConversionService svc) =>
            Results.Ok(ApiResponse<CoinConversionPreviewDto>.Ok(await svc.PreviewAsync(skipTestCustomers ?? true))));

        group.MapPost("/convert-coins", async (ConvertCoinsAdminRequest? req, ClaimsPrincipal user,
            IPermissionResolver permissions, CoinConversionService svc) =>
        {
            var perms = await permissions.ForAsync(user);
            if (!perms.Contains(Permissions.Wildcard) && !perms.Contains(Permissions.RewardsConvertCoins))
                return Results.Json(new { success = false, message = "You don't have permission to convert coins.", data = (object?)null },
                    statusCode: StatusCodes.Status403Forbidden);
            return Results.Ok(ApiResponse<CoinConversionResultDto>.Ok(
                await svc.ConvertAllAsync(req?.SkipTestCustomers ?? true, user.GetUserId())));
        });

        return group;
    }
}
