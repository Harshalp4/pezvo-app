namespace Pezvo.API.Application.DTOs.Lookup;

/// <summary>Body for every scan-lookup route.</summary>
public record LookupRequest(string? Code);

/// <summary>
/// Scan lookup: one scanned/typed code → the parent order and everything
/// linked to it. Always returned with 200 so each screen can explain the
/// outcome in plain words.
///
/// Outcome: found | not_found | invalid | unsupported | not_yours.
/// Only "found" carries an order.
/// </summary>
public record LookupResultDto(
    string Outcome,
    string Message,
    LookupMatchDto? Matched,
    LookupOrderDto? Order,
    List<LookupLineDto> Lines,
    List<LookupPieceDto> Pieces,
    List<LookupShoeItemDto> ShoeItems,
    List<string> PickupPhotoUrls,
    List<LookupEventDto> Timeline,
    // Rider route only: the rider's own assignment for this order, so the app
    // can open the job screen.
    Guid? RiderAssignmentId = null,
    // The scanned tag was a missing garment: it is now marked found.
    bool Recovered = false,
    string? RecoveredMessage = null)
{
    public bool Found => Outcome == "found";

    public static LookupResultDto Empty(string outcome, string message) =>
        new(outcome, message, null, null, new(), new(), new(), new(), new());
}

/// <summary>What the code matched. Kind: piece | order.</summary>
public record LookupMatchDto(string Kind, string Code, Guid? PieceId);

public record LookupOrderDto(
    Guid Id,
    string OrderNumber,
    string Status,
    string StatusLabel,
    string? FacilityStage,
    DateTime CreatedAt,
    DateOnly? PickupDate,
    string? SlotStart,          // "HH:mm" (24h)
    string? SlotEnd,
    bool IsUrgent,
    DateTime? PickedUpAt,
    DateTime? FacilityReceivedAt,
    DateTime? ReadyAt,
    DateTime? OutForDeliveryAt,
    DateTime? DeliveredAt,
    string? ReturnMethod,        // walk-in orders: collection | delivery
    string Source,
    string CareKind,             // regular | premium | express
    string? CareLevelName,
    string? Area,
    bool IsExpressDelivery,
    decimal TotalAmount,
    string PaymentStatus,
    string? PaymentMethod,
    DateTime? PaidAt,
    string? SpecialInstructions,
    string? FacilityNotes,
    string CustomerName,
    string? CustomerPhone,
    string? Address,
    string? Pincode,
    string? PickupRiderName,
    string? DeliveryRiderName,
    string? StoreName,
    bool GarmentTrackingEnabled,
    int ItemCount,
    int MissingCount = 0,
    int LostCount = 0,
    int ReturnCount = 0);

public record LookupLineDto(
    Guid Id,
    string Label,
    string ServiceName,
    string? GarmentTypeName,
    string? CareLevel,
    string? TreatmentName,
    int Quantity,
    int TaggedCount,
    decimal PricePerPiece,
    decimal Subtotal);

public record LookupPieceDto(
    Guid Id,
    string PieceCode,
    string Label,
    string ServiceName,
    string? GarmentTypeName,
    string? Description,
    string? ComponentLabel,
    string? Colour,
    string? CareNotes,
    string? ConditionNotes,
    string? CareLevel,
    string Stage,
    string? Location,
    string TagStatus,
    bool IsVoided,
    string? VoidReason,
    bool IsOnHold,
    string? HoldReason,
    Guid? OrderItemId,
    string? LineLabel,
    Guid? ParentPieceId,
    string? ParentPieceCode,
    List<string> PhotoUrls,
    DateTime? ScannedInAt,
    string? ScannedInByName,
    DateTime? PackedAt,
    string? PackedByName,
    DateTime? HandedOverAt,
    string? HandedOverByName,
    bool IsMatch,
    bool IsMissing = false,
    DateTime? MissingAt = null,
    string? MissingReasonLabel = null,
    string? MissingNote = null,
    string? MissingPhotoUrl = null,
    string? MissingByName = null,
    bool IsLost = false,
    string? LostResolution = null,
    DateTime? FoundAt = null,
    bool PackedManually = false,
    string? PackedManualReason = null,
    bool HandedOverManually = false,
    string? HandedOverManualReason = null,
    bool ReturnPending = false);

/// <summary>Shoes aren't a separate entity yet: their photos live in the
/// order's pickup photos under shoe-photos/{orderId}/{shoeItemId}/.</summary>
public record LookupShoeItemDto(string Key, string Label, List<string> PhotoUrls);

/// <summary>Order milestone or garment event, newest first.</summary>
public record LookupEventDto(DateTime At, string Title, string? Detail, string? ActorName, string? PieceCode);
