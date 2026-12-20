namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services.OwnerSummary;

/// <summary>GET /api/admin/attention — "Needs attention today" on the admin dashboard.</summary>
public static class AttentionEndpoints
{
    public static void MapAttentionEndpoints(this IEndpointRouteBuilder routes)
    {
        var admin = routes.MapGroup("/api/admin").WithTags("Admin").RequireAuthorization("AdminOnly");
        admin.AddEndpointFilter(DeliverySlotEndpoints.AdminPermission);
        admin.MapGet("/attention", async (AttentionService svc, CancellationToken ct) =>
            Result<AttentionDto>.Success(await svc.GetAsync(ct)).ToResult());
    }
}
