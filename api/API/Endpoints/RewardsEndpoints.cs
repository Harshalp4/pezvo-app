namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Interfaces;

public static class RewardsEndpoints
{
    public static RouteGroupBuilder MapRewardsEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/rewards")
            .WithTags("Rewards")
            .RequireAuthorization();

        // ── Spin Wheel ───────────────────────────────────────────────────

        group.MapGet("/spin/status", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetSpinStatusAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/spin", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.SpinAsync(user.GetUserId());
            return result.ToResult();
        });

        // ── Scratch Cards ────────────────────────────────────────────────

        group.MapGet("/scratch-cards", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetScratchCardsAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/scratch-cards/{id}/reveal", async (Guid id, ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.RevealScratchCardAsync(user.GetUserId(), id);
            return result.ToResult();
        });

        // ── Streak ───────────────────────────────────────────────────────

        group.MapGet("/loyalty-card", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetLoyaltyCardAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapGet("/streak", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetStreakAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/streak/check-in", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.CheckInAsync(user.GetUserId());
            return result.ToResult();
        });

        // ── Games ────────────────────────────────────────────────────────

        group.MapGet("/games/{gameType}/status", async (string gameType, ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetGameStatusAsync(user.GetUserId(), gameType);
            return result.ToResult();
        });

        group.MapPost("/games/{gameType}/play", async (string gameType, GameScoreRequest req, ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.SubmitGameScoreAsync(user.GetUserId(), gameType, req.Score);
            return result.ToResult();
        });

        // ── Coupons ──────────────────────────────────────────────────────

        group.MapGet("/coupons", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetActiveCouponsAsync(user.GetUserId());
            return result.ToResult();
        });

        // ── Wardrobe passport ────────────────────────────────────────────

        group.MapGet("/passport", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetPassportAsync(user.GetUserId());
            return result.ToResult();
        });

        // ── Home-screen summary ──────────────────────────────────────────

        group.MapGet("/summary", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetSummaryAsync(user.GetUserId());
            return result.ToResult();
        });

        // ── Hub (aggregated) ─────────────────────────────────────────────

        group.MapGet("/hub", async (ClaimsPrincipal user, IRewardsService svc) =>
        {
            var result = await svc.GetRewardsHubAsync(user.GetUserId());
            return result.ToResult();
        });

        return group;
    }
}
