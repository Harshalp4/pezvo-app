namespace Pezvo.API.Application.Services;

using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>A named admin-panel role, the permission keys it grants, and the
/// emails assigned to it (who signs in as this role). All admin-editable and
/// stored in the DB — nothing lives in appsettings except a break-glass admin.</summary>
public class RoleDef
{
    public string Name { get; set; } = string.Empty;
    public bool IsSystem { get; set; }
    public List<string> Permissions { get; set; } = new();
    public List<string> Emails { get; set; } = new();
    /// <summary>
    /// Set on the seeded ops app roles ("Operator" / "Rider" / "FacilityStaff"):
    /// the role's permissions apply to every ops app login of that staff type.
    /// Ops roles never hold emails (they don't grant admin panel access).
    /// </summary>
    public string? OpsRole { get; set; }
}

public interface IRbacService
{
    Task<List<RoleDef>> GetRolesAsync();
    Task SaveRolesAsync(List<RoleDef> roles);
    /// <summary>Resolve which role a signed-in email belongs to (from config).</summary>
    string? RoleForEmail(string email);
    /// <summary>Permission keys for a role name (Admin → wildcard).</summary>
    Task<List<string>> PermissionsForRoleAsync(string roleName);
    /// <summary>Every email that may sign in to the admin (any role).</summary>
    bool IsAllowedEmail(string email);
    /// <summary>Permission keys of an ops app login by staff type (Operator / Rider / FacilityStaff).</summary>
    Task<List<string>> PermissionsForStaffRoleAsync(string staffRole);
}

public class RbacService : IRbacService
{
    private const string ConfigKey = "rbac_roles";
    private readonly AppDbContext _db;
    private readonly IConfiguration _config;
    private readonly ILogger<RbacService> _logger;

    public RbacService(AppDbContext db, IConfiguration config, ILogger<RbacService> logger)
    {
        _db = db;
        _config = config;
        _logger = logger;
    }

    private static string Norm(string email) => email.Trim().ToLowerInvariant();

    // ── Roles (stored in AppConfig, admin-editable) ─────────────────────────

    public async Task<List<RoleDef>> GetRolesAsync()
    {
        var row = await _db.AppConfigs.FirstOrDefaultAsync(c => c.Key == ConfigKey && c.IsActive);
        List<RoleDef> roles;
        if (row == null || string.IsNullOrWhiteSpace(row.Value))
        {
            roles = new List<RoleDef>();
        }
        else
        {
            try
            {
                roles = JsonSerializer.Deserialize<List<RoleDef>>(row.Value) ?? new();
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "rbac_roles JSON was invalid; falling back to defaults");
                roles = new();
            }
        }

        return EnsureSeeded(roles);
    }

    public async Task SaveRolesAsync(List<RoleDef> roles)
    {
        roles ??= new();
        var valid = Permissions.AllKeys.ToHashSet();

        // Normalise every role: dedupe/lowercase emails; validate permission keys
        // (except the Admin system role, which is always full-access).
        foreach (var r in roles)
        {
            r.Emails = r.Emails
                .Select(Norm)
                .Where(e => e.Contains('@'))
                .Distinct()
                .ToList();
            if (string.Equals(r.Name, "Admin", StringComparison.OrdinalIgnoreCase))
            {
                r.IsSystem = true;
                r.Permissions = new List<string> { Permissions.Wildcard };
            }
            else
            {
                r.Permissions = r.Permissions.Where(p => valid.Contains(p)).Distinct().ToList();
            }
        }

        // Guarantee the Admin + Telecaller roles survive, preserving their emails.
        roles = EnsureSeeded(roles);

        var json = JsonSerializer.Serialize(roles);
        var row = await _db.AppConfigs.FirstOrDefaultAsync(c => c.Key == ConfigKey);
        if (row == null)
        {
            _db.AppConfigs.Add(new AppConfig
            {
                Id = Guid.NewGuid(),
                Key = ConfigKey,
                Value = json,
                ValueType = "json",
                Description = "RBAC role → permission definitions (admin-editable)",
                IsActive = true,
                UpdatedAt = DateTime.UtcNow,
            });
        }
        else
        {
            row.Value = json;
            row.ValueType = "json";
            row.IsActive = true;
            row.UpdatedAt = DateTime.UtcNow;
        }
        await _db.SaveChangesAsync();
    }

    /// <summary>Bootstrap admin emails from config — the break-glass owner(s)
    /// who are seeded into the Admin role's DB email list on first run.</summary>
    private List<string> BootstrapAdminEmails() =>
        (_config["AdminAuth:AllowedEmails"] ?? string.Empty)
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(Norm)
            .ToList();

    /// <summary>Guarantees the Admin (all-access) + Telecaller roles always exist,
    /// preserving their assigned emails.</summary>
    private List<RoleDef> EnsureSeeded(List<RoleDef> roles)
    {
        roles ??= new();

        var admin = roles.FirstOrDefault(r => string.Equals(r.Name, "Admin", StringComparison.OrdinalIgnoreCase));
        var adminEmails = admin?.Emails ?? new List<string>();
        // Seed the bootstrap owner(s) into the Admin role so you can always sign in.
        foreach (var e in BootstrapAdminEmails())
            if (!adminEmails.Contains(e)) adminEmails.Add(e);

        roles.RemoveAll(r => string.Equals(r.Name, "Admin", StringComparison.OrdinalIgnoreCase));
        roles.Insert(0, new RoleDef
        {
            Name = "Admin",
            IsSystem = true,
            Permissions = new List<string> { Permissions.Wildcard },
            Emails = adminEmails,
        });

        if (!roles.Any(r => string.Equals(r.Name, "Telecaller", StringComparison.OrdinalIgnoreCase)))
        {
            roles.Add(new RoleDef
            {
                Name = "Telecaller",
                IsSystem = false,
                Permissions = Permissions.TelecallerDefaults.ToList(),
                Emails = new List<string>(),
            });
        }

        // Ops app roles: one per staff type, matched by staff type or name
        // (the admin page may drop the OpsRole field on save).
        foreach (var (name, staffRole, defaults) in Permissions.OpsRoles)
        {
            var ops = roles.FirstOrDefault(r => string.Equals(r.OpsRole, staffRole, StringComparison.OrdinalIgnoreCase))
                ?? roles.FirstOrDefault(r => string.Equals(r.Name, name, StringComparison.OrdinalIgnoreCase));
            if (ops == null)
            {
                ops = new RoleDef { Name = name, Permissions = defaults.ToList() };
                roles.Add(ops);
            }
            ops.OpsRole = staffRole;
            ops.IsSystem = false;
            ops.Emails = new List<string>();
            ops.Permissions.RemoveAll(p => p == Permissions.Wildcard);
        }
        return roles;
    }

    // ── Email → role (DB-driven, admin-editable) ────────────────────────────
    // Assignments live on each role's Emails list (managed in the Roles page).
    // AdminAuth:AllowedEmails in config remains a break-glass owner (always
    // Admin) so you can never lock yourself out of the panel.

    public string? RoleForEmail(string email)
    {
        email = Norm(email);

        // Break-glass owner(s) from config → always Admin.
        if (BootstrapAdminEmails().Contains(email)) return "Admin";

        // DB role assignments. Blocking on the async read here keeps the
        // IAuthService signature simple; role data is tiny + cached by EF.
        var roles = GetRolesAsync().GetAwaiter().GetResult();
        var role = roles.FirstOrDefault(r => r.OpsRole == null && r.Emails.Any(e => Norm(e) == email));
        return role?.Name;
    }

    public bool IsAllowedEmail(string email) => RoleForEmail(email) != null;

    public async Task<List<string>> PermissionsForRoleAsync(string roleName)
    {
        if (string.Equals(roleName, "Admin", StringComparison.OrdinalIgnoreCase))
            return new List<string> { Permissions.Wildcard };

        var roles = await GetRolesAsync();
        var role = roles.FirstOrDefault(r => string.Equals(r.Name, roleName, StringComparison.OrdinalIgnoreCase));
        return role?.Permissions ?? new List<string>();
    }

    public async Task<List<string>> PermissionsForStaffRoleAsync(string staffRole)
    {
        var roles = await GetRolesAsync();
        var role = roles.FirstOrDefault(r => string.Equals(r.OpsRole, staffRole, StringComparison.OrdinalIgnoreCase));
        return role?.Permissions.ToList() ?? new List<string>();
    }
}
