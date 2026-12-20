namespace Pezvo.API.API.Endpoints;

using System.Security.Cryptography;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services;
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
        u.Id, u.Name, u.Email, u.Phone, u.Role.ToString(), u.IsActive, u.CreatedAt,
        u.PasswordHash != null, u.MustChangePassword, u.LockedUntil > DateTime.UtcNow ? u.LockedUntil : null);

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
                .ToListAsync();
            var dtos = staff.Select(ToDto).ToList();
            return Results.Ok(ApiResponse<List<StaffDto>>.Ok(dtos));
        });

        // Register a new staff member. They sign in to the ops app with phone +
        // the temporary password the admin gives them in person (or an email
        // code if an email is set). Nothing is sent to them.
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

            // Phone + password is the ops-app login, so phone is required and
            // must be unique across every account (customers included).
            var phone = AuthService.NormalizeStaffPhone(request.Phone);
            if (phone == null)
                return Results.BadRequest(ApiResponse.Fail("Phone must be a valid 10-digit Indian mobile number"));
            // A deleted customer's record is kept for history but must not
            // block the number: release it from that record so staff can use it.
            var releasedPhoneFrom = await db.Users
                .Where(u => u.Phone == phone && u.IsDeleted && !StaffRoles.Contains(u.Role))
                .ToListAsync();
            foreach (var old in releasedPhoneFrom) { old.Phone = ""; old.UpdatedAt = DateTime.UtcNow; }
            var phoneOwner = await db.Users.Where(u => u.Phone == phone && !u.IsDeleted).Select(u => new { u.Role }).FirstOrDefaultAsync();
            if (phoneOwner != null)
                return Results.Conflict(ApiResponse.Fail(StaffRoles.Contains(phoneOwner.Role)
                    ? "This phone number is already a staff login. Edit that person instead."
                    : "This phone number already belongs to a Pezvo customer account, so it can't also be a staff login. Use another number."));

            // Email is optional (a second way to sign in, with an emailed code).
            string? email = string.IsNullOrWhiteSpace(request.Email) ? null : NormalizeEmail(request.Email);
            if (email != null)
            {
                if (!IsValidEmail(email))
                    return Results.BadRequest(ApiResponse.Fail("Enter a valid email, or leave it blank"));
                var releasedEmailFrom = await db.Users
                    .Where(u => u.Email == email && u.IsDeleted && !StaffRoles.Contains(u.Role))
                    .ToListAsync();
                foreach (var old in releasedEmailFrom) { old.Email = null; old.UpdatedAt = DateTime.UtcNow; }
                var existing = await db.Users.Where(u => u.Email == email && !u.IsDeleted).Select(u => new { u.Role }).FirstOrDefaultAsync();
                if (existing != null)
                    return Results.Conflict(ApiResponse.Fail(StaffRoles.Contains(existing.Role)
                        ? "This email is already a staff login. Edit that person instead."
                        : "This email is already a Pezvo customer or admin login. Leave email blank or use another one."));
            }

            string? passwordHash = null;
            if (!string.IsNullOrEmpty(request.Password))
            {
                var problem = AuthService.StaffPasswordProblem(request.Password);
                if (problem != null) return Results.BadRequest(ApiResponse.Fail(problem));
                passwordHash = BCrypt.Net.BCrypt.HashPassword(request.Password, 11);
            }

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
                PasswordHash = passwordHash,
                MustChangePassword = passwordHash != null,
            };

            await db.SaveChangesAsync(); // free any number/email released above first
            db.Users.Add(user);
            await db.SaveChangesAsync();
            logger.LogInformation("Admin created staff user {UserId} ({Role}), password set: {HasPassword}",
                user.Id, role, passwordHash != null);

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
                if (user.PasswordHash != null)
                    return Results.BadRequest(ApiResponse.Fail("Phone is this person's login, so it can't be removed."));
                user.Phone = string.Empty; // cleared: phone is optional
                user.PhoneVerified = false;
            }
            else if (request.Phone != null)
            {
                var phone = AuthService.NormalizeStaffPhone(request.Phone) ?? string.Empty;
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

        // Set or reset a temporary password. Unlocks the account, signs the
        // person out everywhere, and asks for a new password at next sign-in.
        group.MapPost("/{id:guid}/password", async (
            Guid id, SetStaffPasswordRequest request, AppDbContext db, ILogger<Program> logger) =>
        {
            var user = await db.Users.FirstOrDefaultAsync(u => u.Id == id && StaffRoles.Contains(u.Role));
            if (user == null) return Results.NotFound(ApiResponse.Fail("Staff member not found"));
            if (string.IsNullOrEmpty(user.Phone))
                return Results.BadRequest(ApiResponse.Fail("Add a phone number first: it is the login for password sign-in."));
            var problem = AuthService.StaffPasswordProblem(request.Password);
            if (problem != null) return Results.BadRequest(ApiResponse.Fail(problem));

            user.PasswordHash = BCrypt.Net.BCrypt.HashPassword(request.Password, 11);
            user.MustChangePassword = true;
            user.FailedLoginCount = 0;
            user.LockedUntil = null;
            user.PasswordChangedAt = DateTime.UtcNow;
            user.UpdatedAt = DateTime.UtcNow;
            await db.RefreshTokens.Where(t => t.UserId == id && !t.IsRevoked)
                .ExecuteUpdateAsync(x => x.SetProperty(t => t.IsRevoked, true));
            await db.SaveChangesAsync();
            logger.LogInformation("Admin set a temporary password for staff {UserId}", id);
            return Results.Ok(ApiResponse<StaffDto>.Ok(ToDto(user), "Temporary password set"));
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
