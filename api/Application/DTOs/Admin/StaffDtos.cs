namespace Pezvo.API.Application.DTOs.Admin;

public record StaffDto(
    Guid Id,
    string? Name,
    string? Email,
    string Phone,
    string Role,
    bool IsActive,
    DateTime CreatedAt);

public record CreateStaffRequest(string Name, string Email, string Phone, string Role);

public record UpdateStaffRequest(string? Name = null, string? Phone = null, bool? IsActive = null, string? Role = null);
