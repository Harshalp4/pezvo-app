namespace Pezvo.API.Application.DTOs.Order;

/// <summary>
/// One historical (pre-app) order as entered in the admin form or parsed from
/// a CSV/Excel sheet. Dates are IST calendar dates in ISO form (yyyy-MM-dd).
/// </summary>
public record ImportOrderDto(
    string OrderRef,
    string CustomerName,
    string Phone,
    string OrderDate,
    string? DeliveredDate,
    string? Status,          // Delivered (default) | Cancelled
    string? PaymentStatus,   // Paid (default) | Pending | Refunded
    string? PaymentMethod,   // Cash | UPI | Online (optional)
    decimal? Discount,
    string? Notes,
    string? Address,
    string? Pincode,
    List<ImportOrderItemDto> Items);

public record ImportOrderItemDto(string Service, string? Garment, int Quantity, decimal? PricePerPiece);

public record ImportOrdersRequest(List<ImportOrderDto> Orders, bool DryRun = false);

public record ImportOrderResult(
    string OrderRef,
    string Outcome,          // created | skipped | error | valid (dry run)
    string? Message,
    string? OrderNumber,
    Guid? OrderId,
    decimal? Total);

public record ImportOrdersResponse(
    Guid BatchId,
    bool DryRun,
    int Created,
    int Skipped,
    int Failed,
    List<ImportOrderResult> Results);

public record ParseCsvRequest(string Csv);
public record ImportRowError(int Row, string Message);
public record ParseCsvResponse(List<ImportOrderDto> Orders, List<ImportRowError> Errors, int RowCount);
