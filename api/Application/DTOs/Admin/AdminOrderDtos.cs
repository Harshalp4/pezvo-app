namespace Pezvo.API.Application.DTOs.Admin;

using Pezvo.API.Application.DTOs.Common;

public record AdminOrderListItemDto(
    Guid Id,
    string OrderNumber,
    string Status,
    string? FacilityStage,
    string PaymentStatus,
    decimal TotalAmount,
    int ItemCount,
    Guid CustomerId,
    string? CustomerName,
    string CustomerPhone,
    string? CurrentRiderName,
    Guid? AssignedStoreId,
    string? AssignedStoreName,
    bool IsExpressDelivery,
    bool IsUrgent,
    string Source,
    DateTime CreatedAt,
    bool IsTest = false,
    // "Normal" | "Silent" | "Off"
    string AlarmMode = "Normal",
    bool CustomerIsTest = false);

public record AdminOrderStatsDto(
    int All,
    int Active,
    int Delivered,
    int Cancelled);

public record AdminOrderListResponse(
    PaginatedResponse<AdminOrderListItemDto> Orders,
    AdminOrderStatsDto Stats);
