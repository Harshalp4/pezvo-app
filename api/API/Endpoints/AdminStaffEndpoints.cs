namespace Pezvo.API.API.Endpoints;

using System.Security.Cryptography;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin-only management of operations staff (riders + facility staff).
/// Staff accounts are created here and log into the ops app via email OTP
/// (/api/auth/staff/*). That login flow is login-only — it never creates
/// accounts — so this is the single place staff accounts come from.
/// </summary>
public static class AdminStaffEndpoints
{
    private static readonly UserRole[] StaffRoles = { UserRole.Rider, UserRole.FacilityStaff, UserRole.Operator };

    private static StaffDto ToDto(User u) => new(
        u.Id, u.Name, u.Email, u.Phone, u.Role.ToString(), u.IsActive, u.CreatedAt);

    public static RouteGroupBuilder MapAdminStaffEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/staff")
            .WithTags("Admin Staff")
            .RequireAuthorization("AdminOnly");

        // List all operations staff (riders + facility staff).
        group.MapGet("", async (AppDbContext db) =>
        {
            var staff = await db.Users
                .Where(u => StaffRoles.Contains(u.Role))
                .OrderByDescending(u => u.CreatedAt)
                .Select(u => new StaffDto(
                    u.Id, u.Name, u.Email, u.Phone, u.Role.ToString(), u.IsActive, u.CreatedAt))
                .ToListAsync();
            return Results.Ok(ApiResponse<List<StaffDto>>.Ok(staff));
        });

        // Register a new staff member. They can then log into the ops app with
        // email OTP; no invite email is sent — the admin tells them out-of-band.
        group.MapPost("", async (
            CreateStaffRequest request,
            AppDbContext db,
            ILogger<Program> logger) =>
        {
            if (string.IsNullOrWhiteSpace(request.Name))
                return Results.BadRequest(ApiResponse.Fail("Name is required"));

            if (!Enum.TryParse<UserRole>(request.Role, true, out var role)
                || !StaffRoles.Contains(role))
                return Results.BadRequest(ApiResponse.Fail("Role must be Rider, FacilityStaff, or Operator"));

            var email = NormalizeEmail(request.Email);
            if (!IsValidEmail(email))
                return Results.BadRequest(ApiResponse.Fail("A valid email is required"));

            // Phone is optional: the ops-app login is the email. When given it
            // must be valid and unique (customers see a rider's number).
            var phone = string.IsNullOrWhiteSpace(request.Phone) ? string.Empty : NormalizePhone(request.Phone);
            if (phone.Length > 0 && !IsValidPhone(phone))
                return Results.BadRequest(ApiResponse.Fail("Phone must be a valid 10-digit Indian mobile number"));

            // Email must be unique across ALL users (customers included) because
            // staff login looks users up by email alone.
            var existing = await db.Users.Where(u => u.Email == email).Select(u => new { u.Role }).FirstOrDefaultAsync();
            if (existing != null)
                return Results.Conflict(ApiResponse.Fail(StaffRoles.Contains(existing.Role)
                    ? "This email is already a staff login. Edit that person instead."
                    : "This email is already a Pezvo customer or admin login, so it can't also be a staff login. "
                      + "Use another email. With Gmail you can add +ops before the @ (name+ops@gmail.com); the code still arrives in the same inbox."));

            if (phone.Length > 0 && await db.Users.AnyAsync(u => u.Phone == phone))
                return Results.Conflict(ApiResponse.Fail("A user with this phone number already exists"));

            var user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = $"staff_{Guid.NewGuid():N}",
                Name = request.Name.Trim(),
                Email = email,
                Phone = phone,
                EmailVerified = false,
                PhoneVerified = false,
                IsActive = true,
                Role = role,
                ReferralCode = GenerateReferralCode(),
            };

            db.Users.Add(user);
            await db.SaveChangesAsync();
            logger.LogInformation("Admin created staff user {UserId} ({Role}) with email {Email}",
                user.Id, role, email);

            return Results.Ok(ApiResponse<StaffDto>.Ok(ToDto(user), "Staff member created"));
        });

        // Update a staff member (name/phone/active). Email is immutable — it is
        // the login identity; create a new account if it must change.
        group.MapPatch("/{id:guid}", async (
            Guid id,
            UpdateStaffRequest request,
            AppDbContext db,
            ILogger<Program> logger) =>
        {
            var user = await db.Users.FirstOrDefaultAsync(
                u => u.Id == id && StaffRoles.Contains(u.Role));
            if (user == null)
                return Results.NotFound(ApiResponse.Fail("Staff member not found"));

            if (request.Name != null)
            {
                if (string.IsNullOrWhiteSpace(request.Name))
                    return Results.BadRequest(ApiResponse.Fail("Name cannot be empty"));
                user.Name = request.Name.Trim();
            }

            if (request.Phone != null && string.IsNullOrWhiteSpace(request.Phone))
            {
                user.Phone = string.Empty; // cleared: phone is optional
                user.PhoneVerified = false;
            }
            else if (request.Phone != null)
            {
                var phone = NormalizePhone(request.Phone);
                if (!IsValidPhone(phone))
                    return Results.BadRequest(ApiResponse.Fail("Phone must be a valid 10-digit Indian mobile number"));
                if (phone != user.Phone && await db.Users.AnyAsync(u => u.Phone == phone && u.Id != id))
                    return Results.Conflict(ApiResponse.Fail("A user with this phone number already exists"));
                if (phone != user.Phone)
                {
                    user.Phone = phone;
                    user.PhoneVerified = false;
                }
            }

            if (request.IsActive.HasValue)
                user.IsActive = request.IsActive.Value;

            // Change between Rider, FacilityStaff and Operator (Operator = both).
            if (!string.IsNullOrWhiteSpace(request.Role))
            {
                if (!Enum.TryParse<UserRole>(request.Role, true, out var newRole) || !StaffRoles.Contains(newRole))
                    return Results.BadRequest(ApiResponse.Fail("Role must be Rider, FacilityStaff, or Operator"));
                // Shop-only staff can't carry deliveries: finish or reassign those first.
                if (newRole == UserRole.FacilityStaff && user.Role != UserRole.FacilityStaff)
                {
                    var done = new[] { AssignmentStatus.Completed, AssignmentStatus.Cancelled, AssignmentStatus.Expired, AssignmentStatus.Declined };
                    if (await db.OrderAssignments.AnyAsync(a => a.RiderId == id && !done.Contains(a.Status)))
                        return Results.Conflict(ApiResponse.Fail("This person still has pickups or deliveries. Reassign them before making them shop staff only."));
                }
                user.Role = newRole;
            }

            user.UpdatedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            logger.LogInformation("Admin updated staff user {UserId}", user.Id);

            return Results.Ok(ApiResponse<StaffDto>.Ok(ToDto(user), "Staff member updated"));
        });

        return group;
    }

    private static string NormalizeEmail(string? email) =>
        (email ?? string.Empty).Trim().ToLowerInvariant();

    private static bool IsValidEmail(string email)
    {
        if (string.IsNullOrWhiteSpace(email)) return false;
        try
        {
            var addr = new System.Net.Mail.MailAddress(email);
            return addr.Address == email;
        }
        catch
        {
            return false;
        }
    }

    // Mirrors AuthService.NormalizePhone: strip to digits, assume +91 for
    // 10-digit numbers.
    private static string NormalizePhone(string phone)
    {
        var digits = new string(phone.Where(char.IsDigit).ToArray());
        if (digits.Length == 10) digits = "91" + digits;
        return "+" + digits;
    }

    private static bool IsValidPhone(string normalizedPhone) =>
        normalizedPhone.Length == 13
        && normalizedPhone.StartsWith("+91", StringComparison.Ordinal)
        && normalizedPhone.Skip(1).All(char.IsDigit);

    // Same alphabet/length as AuthService.GenerateReferralCode; ReferralCode is
    // a required unique column, so staff rows need one too.
    private static string GenerateReferralCode()
    {
        const string chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        var bytes = RandomNumberGenerator.GetBytes(8);
        return new string(bytes.Select(b => chars[b % chars.Length]).ToArray());
    }
}
