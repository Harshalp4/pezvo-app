namespace Pezvo.API.Application.Authorization;

using System.Security.Claims;
using Pezvo.API.Application.Services;

/// <summary>
/// Permissions of the signed-in person, for endpoints shared by the admin
/// panel and the ops app. Admin panel logins carry "perm" claims in the JWT;
/// ops app logins (Operator / Rider / FacilityStaff) get the permissions of
/// their staff type's ops role, read live from the Roles &amp; Access settings
/// (so a change applies without signing in again). Both are combined.
/// </summary>
public interface IPermissionResolver
{
    Task<IReadOnlySet<string>> ForAsync(ClaimsPrincipal user);
    Task<bool> HasAsync(ClaimsPrincipal user, string key);
}

public class PermissionResolver : IPermissionResolver
{
    private readonly IRbacService _rbac;
    public PermissionResolver(IRbacService rbac) => _rbac = rbac;

    /// <summary>Staff type of an ops app token, or null. Operator tokens also carry Rider + FacilityStaff.</summary>
    public static string? StaffRoleOf(ClaimsPrincipal user) =>
        user.IsInRole("Operator") ? "Operator"
        : user.IsInRole("Rider") ? "Rider"
        : user.IsInRole("FacilityStaff") ? "FacilityStaff"
        : null;

    public async Task<IReadOnlySet<string>> ForAsync(ClaimsPrincipal user)
    {
        var perms = user.FindAll("perm").Select(c => c.Value).ToHashSet();
        if (perms.Contains(Permissions.Wildcard)) return perms;
        var staff = StaffRoleOf(user);
        if (staff != null)
            foreach (var p in await _rbac.PermissionsForStaffRoleAsync(staff))
                perms.Add(p);
        return perms;
    }

    public async Task<bool> HasAsync(ClaimsPrincipal user, string key)
    {
        var perms = await ForAsync(user);
        return perms.Contains(Permissions.Wildcard) || perms.Contains(key);
    }
}
