namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Lookup;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;

/// <summary>
/// Scan lookup: scan or type any Pezvo code (garment tag, printed G-code,
/// order number, order id) and get the parent order with everything linked.
/// Read-only; same result shape on every route, always 200 with an outcome.
///   POST /api/admin/lookup       admin panel (needs orders.view)
///   POST /api/facility/lookup    shop staff, operators, facility-desk admins
///   POST /api/riders/me/lookup   riders: only orders they have a job on
/// </summary>
public static class LookupEndpoints
{
    public static void MapLookupEndpoints(this IEndpointRouteBuilder routes)
    {
        routes.MapPost("/api/admin/lookup", async (LookupRequest req, ClaimsPrincipal user, ILookupService svc, IAzureBlobService blob) =>
                Ok(await svc.LookupAsync(req.Code, user.GetUserId()), blob))
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce) // /admin/lookup → orders.view
            .WithTags("Lookup");

        routes.MapGroup("/api/facility").WithTags("Lookup")
            .RequireAuthorization("FacilityStaffOnly").RequireFacilityDesk()
            .MapPost("/lookup", async (LookupRequest req, ClaimsPrincipal user, ILookupService svc, IAzureBlobService blob) =>
                Ok(await svc.LookupAsync(req.Code, user.GetUserId()), blob));

        routes.MapPost("/api/riders/me/lookup", async (LookupRequest req, ClaimsPrincipal user,
                ILookupService svc, IAzureBlobService blob) =>
                Ok(await svc.LookupForRiderAsync(req.Code, user.GetUserId()), blob))
            .RequireAuthorization("RiderOnly")
            .WithTags("Lookup");
    }

    private static IResult Ok(LookupResultDto r, IAzureBlobService blob) =>
        Result<LookupResultDto>.Success(LookupService.SignPhotos(r, u => blob.GenerateSasUrl(u))).ToResult();
}
