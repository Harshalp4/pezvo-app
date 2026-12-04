namespace Pezvo.API.Application.DTOs.Admin;

public record CreateUserDiscountRequest(
    string Type,
    decimal Value,
    string Reason,
    DateTime? ExpiresAt,
    int? UsageLimit);

public record UserDiscountDto(
    Guid Id,
    Guid UserId,
    string? UserName,
    string? UserPhone,
    string Type,
    decimal Value,
    string Reason,
    bool IsActive,
    DateTime? ExpiresAt,
    int? UsageLimit,
    int UsageCount,
    Guid CreatedByAdminId,
    DateTime CreatedAt);

/// Body for POST /api/admin/users/{userId}/wallet-adjustment. Amount in ₹:
/// positive credits the wallet, negative debits it (never below ₹0).
public record WalletAdjustmentRequest(decimal Amount, string? Reason)
{
    public const decimal MaxAbsAmount = 10000m;
}

public record WalletAdjustmentResultDto(Guid UserId, decimal Amount, decimal WalletBalance);
