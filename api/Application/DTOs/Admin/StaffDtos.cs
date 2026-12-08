namespace Pezvo.API.Application.DTOs.Admin;

public record StaffDto(
    Guid Id,
    string? Name,
    string? Email,
    string Phone,
    string Role,
    bool IsActive,
    DateTime CreatedAt,
    bool HasPassword = false,
    bool MustChangePassword = false,
    DateTime? LockedUntil = null);

public record CreateStaffRequest(string Name, string? Email, string Phone, string Role, string? Password = null);

/// <summary>Admin sets a temporary password; the person changes it at first login.</summary>
public record SetStaffPasswordRequest(string Password);

public record UpdateStaffRequest(string? Name = null, string? Phone = null, bool? IsActive = null, string? Role = null);
