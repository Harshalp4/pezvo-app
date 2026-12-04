namespace Pezvo.API.API.Extensions;

using Pezvo.API.Application.Authorization;

/// <summary>
/// Reusable per-permission check for admin route groups that live outside the
/// main "/api/admin" group. Mirrors the inline filter in AdminEndpoints so a
/// role without the mapped permission gets a 403, while "*" passes everything.
/// </summary>
public static class RbacEndpointFilter
{
    public static async ValueTask<object?> Enforce(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next)
    {
        var http = ctx.HttpContext;
        var perms = http.User.FindAll("perm").Select(c => c.Value).ToHashSet();
        if (perms.Contains(Permissions.Wildcard))
            return await next(ctx);

        var required = Permissions.RequiredFor(http.Request.Method, http.Request.Path.Value ?? string.Empty);
        if (required == null || perms.Contains(required))
            return await next(ctx);

        return Results.Json(
            new { success = false, message = "You don't have permission for this action.", data = (object?)null },
            statusCode: StatusCodes.Status403Forbidden);
    }
}
