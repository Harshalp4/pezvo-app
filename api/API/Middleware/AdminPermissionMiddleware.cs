namespace Pezvo.API.API.Middleware;

using Pezvo.API.Application.Authorization;

/// <summary>
/// Applies the role permission map (<see cref="Permissions.RequiredFor"/>) to
/// every signed-in admin request under <c>/api/admin</c>. Admin route groups
/// used to opt in one by one; a group that forgot left it open to every admin
/// role. Roles with "*" pass; unknown admin paths need settings.manage.
/// Requests without an admin role fall through to the endpoint's own
/// authorization (401/403), so nothing here replaces it.
/// </summary>
public sealed class AdminPermissionMiddleware(RequestDelegate next)
{
    public async Task InvokeAsync(HttpContext http)
    {
        var path = http.Request.Path.Value ?? string.Empty;
        if (path.StartsWith("/api/admin", StringComparison.OrdinalIgnoreCase)
            && http.User.Identity?.IsAuthenticated == true
            && http.User.IsInRole("Admin")
            && !HttpMethods.IsOptions(http.Request.Method))
        {
            var perms = http.User.FindAll("perm").Select(c => c.Value).ToHashSet();
            // Own profile / nav ("/api/admin/me/...") needs only a session,
            // same as the admin group filter.
            if (!perms.Contains(Permissions.Wildcard)
                && !path.Contains("/admin/me/", StringComparison.OrdinalIgnoreCase))
            {
                var required = Permissions.RequiredFor(http.Request.Method, path);
                if (required != null && !perms.Contains(required))
                {
                    http.Response.StatusCode = StatusCodes.Status403Forbidden;
                    await http.Response.WriteAsJsonAsync(new
                    {
                        success = false,
                        message = "You don't have permission for this action.",
                        data = (object?)null,
                    });
                    return;
                }
            }
        }
        await next(http);
    }
}
