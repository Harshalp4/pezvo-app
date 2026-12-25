namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.Interfaces;

public static class ReferralEndpoints
{
    public static RouteGroupBuilder MapReferralEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/referrals").WithTags("Referrals").RequireAuthorization();

        group.MapGet("/my-code", async (ClaimsPrincipal user, IReferralService referralService) =>
        {
            var result = await referralService.GetReferralStatsAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/apply", async (ClaimsPrincipal user, ApplyReferralRequest request, IReferralService referralService,
            Application.Services.Marketing.MarketingService marketing) =>
        {
            var result = await referralService.ApplyReferralCodeAsync(user.GetUserId(), request.ReferralCode);
            // Refer & Earn now outranks install / self-reported signals.
            if (result.IsSuccess) await marketing.RecomputeAsync(user.GetUserId());
            return result.ToResult();
        }).WithValidation<ApplyReferralRequest>();

        // Friends with the status of the ₹ reward (Pezvo Cash), totals earned / on hold.
        group.MapGet("/friends", async (ClaimsPrincipal user, IReferralService referralService) =>
        {
            var result = await referralService.GetFriendsAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapGet("/history", async (ClaimsPrincipal user, IReferralService referralService) =>
        {
            var result = await referralService.GetReferralHistoryAsync(user.GetUserId());
            return result.ToResult();
        });

        return group;
    }
}
