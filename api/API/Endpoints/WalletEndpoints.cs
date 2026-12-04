namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Interfaces;

public static class WalletEndpoints
{
    public static RouteGroupBuilder MapWalletEndpoints(this IEndpointRouteBuilder routes)
    {
        // Rewards-only wallet: credited by scratch wins, coin conversion and
        // order refunds; spent at checkout (useWallet). No top-ups.
        var group = routes.MapGroup("/api/wallet")
            .WithTags("Wallet")
            .RequireAuthorization();

        group.MapGet("/", async (ClaimsPrincipal user, IWalletService svc) =>
        {
            var result = await svc.GetWalletAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/convert-coins", async (ConvertCoinsRequest req, ClaimsPrincipal user, IWalletService svc) =>
        {
            var result = await svc.ConvertCoinsAsync(user.GetUserId(), req.Coins);
            return result.ToResult();
        });

        group.MapPost("/gift-cards/redeem", async (RedeemGiftCardRequest req, ClaimsPrincipal user, IWalletService svc) =>
        {
            var result = await svc.RedeemGiftCardAsync(user.GetUserId(), req?.Code);
            return result.ToResult();
        });

        return group;
    }
}
