namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.Authorization;

/// <summary>
/// The facility API is used by staff app logins (Operator / FacilityStaff,
/// which carry no admin role) and by the admin web "Facility desk". Every
/// admin-panel login also carries the Admin role claim, so without this
/// filter any admin-panel role (e.g. Telecaller) could drive the facility.
/// Admin-panel users therefore need the facility.desk permission (or the
/// Admin wildcard); staff app logins are unchanged.
/// </summary>
public static class FacilityDeskAccess
{
    public static RouteGroupBuilder RequireFacilityDesk(this RouteGroupBuilder group)
    {
        group.AddEndpointFilter(async (ctx, next) =>
        {
            var user = ctx.HttpContext.User;
            if (user.HasClaim(c => c.Type == "admin_role"))
            {
                var perms = user.FindAll("perm").Select(c => c.Value).ToHashSet();
                if (!perms.Contains(Permissions.Wildcard) && !perms.Contains("facility.desk"))
                    return Results.Json(
                        new { success = false, message = "You don't have permission for the facility desk.", data = (object?)null },
                        statusCode: 403);
            }
            return await next(ctx);
        });
        return group;
    }
}
