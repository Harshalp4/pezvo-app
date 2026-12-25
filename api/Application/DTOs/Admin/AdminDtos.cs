namespace Pezvo.API.Application.DTOs.Admin;

public record DashboardDto(
    int TotalOrders, int PendingOrders, int ActiveOrders,
    int CompletedOrders, decimal TotalRevenue, decimal TodayRevenue,
    int TotalCustomers, int ActiveRiders);

public record AssignRiderRequest(Guid OrderId, Guid RiderId, string Type);

public record CustomerListDto(
    Guid Id, string? Name, string Phone, string? Email,
    bool IsStudentVerified, int CoinBalance, int OrderCount,
    decimal TotalSpent, DateTime? LastOrderAt, DateTime CreatedAt,
    bool IsActive, bool IsDeleted,
    // Pezvo Cash balance (₹). CoinBalance is legacy (0 after the conversion).
    decimal WalletBalance = 0);

public record CustomerRecentOrderDto(
    Guid Id, string OrderNumber, string Status, decimal TotalAmount,
    int ItemCount, DateTime CreatedAt);

public record CustomerDetailDto(
    Guid Id,
    string? Name,
    string Phone,
    string? Email,
    bool IsStudentVerified,
    int CoinBalance,
    int OrderCount,
    decimal TotalSpent,
    decimal AverageOrderValue,
    DateTime? FirstOrderAt,
    DateTime? LastOrderAt,
    DateTime CreatedAt,
    bool IsActive,
    bool IsDeleted,
    List<CustomerRecentOrderDto> RecentOrders,
    // Pezvo Wallet balance (₹), adjustable via POST /api/admin/users/{id}/wallet-adjustment.
    decimal WalletBalance = 0,
    // Staff test account: every order it places is a test order.
    bool IsTestCustomer = false);

public record UpdateSlotRequest(int? MaxOrders, bool? IsActive, int? SortOrder);

public record CreateSlotRequest(TimeOnly StartTime, TimeOnly EndTime, int MaxOrders, int? SortOrder);

public record AdminSlotDto(
    Guid Id,
    TimeOnly StartTime,
    TimeOnly EndTime,
    int MaxOrders,
    bool IsActive,
    int SortOrder);

public record ReviewStudentVerificationRequest(bool Approved, string? ReviewNote);

/// <summary>One college-ID request for the admin review queue. PhotoUrl is the
/// stored blob URL (the endpoint swaps in a short-lived signed link).</summary>
public record AdminStudentVerificationDto(
    Guid Id, Guid UserId, string? CustomerName, string? Phone, string? Email,
    string PhotoUrl, string Status, string? ReviewNote,
    DateTime CreatedAt, DateTime UpdatedAt, bool IsStudentVerified);

public record PaymentListDto(
    Guid OrderId, string OrderNumber, decimal Amount,
    string PaymentStatus, string? RazorpayPaymentId, DateTime CreatedAt);

