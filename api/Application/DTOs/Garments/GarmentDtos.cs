namespace Pezvo.API.Application.DTOs.Garments;

public record PieceDto(
    Guid Id,
    string PieceCode,
    string Payload,
    Guid OrderId,
    string OrderNumber,
    Guid? OrderItemId,
    Guid? ParentPieceId,
    int Seq,
    string ServiceName,
    string? GarmentTypeName,
    string Route,
    string RouteLabel,
    string RouteAbbrev,
    string? Description,
    string? ComponentLabel,
    string? Colour,
    string? CareNotes,
    string? ConditionNotes,
    List<string> PhotoUrls,
    string Stage,
    string? Location,
    bool IsOnHold,
    string? HoldReason,
    int ReworkCount,
    string TagStatus,
    int PrintCount,
    DateTime? TagVerifiedAt,
    DateTime? ReleasedAt,
    bool IsVoided,
    string? VoidReason,
    DateTime CreatedAt,
    DateTime? LastEventAt,
    string? LastActorName,
    List<string> NextSteps,
    // Care level printed on the tag ("regular" | "premium" | "express"; null = none).
    string? CareLevel = null,
    DateTime? PackedAt = null,
    string? PackedByName = null,
    DateTime? HandedOverAt = null,
    string? HandedOverByName = null,
    // Missing / found / lost and manual (no-scan) checks.
    bool IsMissing = false,
    DateTime? MissingAt = null,
    string? MissingReason = null,
    string? MissingReasonLabel = null,
    string? MissingNote = null,
    string? MissingPhotoUrl = null,
    string? MissingByName = null,
    DateTime? FoundAt = null,
    string? FoundByName = null,
    bool IsLost = false,
    DateTime? LostConfirmedAt = null,
    string? LostResolution = null,
    bool PackedManually = false,
    string? PackedManualReason = null,
    bool HandedOverManually = false,
    string? HandedOverManualReason = null,
    bool ReturnPending = false);

public record GarmentLineDto(Guid OrderItemId, string Label, string ServiceName, string Route,
    int Quantity, int ActivePieces, Guid ServiceId, Guid? GarmentTypeId, Guid? ServiceTreatmentId,
    string? GarmentTypeName, decimal PricePerPiece, string? CareLevelCode = null);

public record DiscrepancyDto(Guid Id, Guid? OrderItemId, string ItemLabel, int Booked, int Received,
    string? Note, bool IsResolved, string? Resolution, string? ResolutionNote, DateTime CreatedAt);

public record GarmentSummaryDto(int Expected, int Active, int Printed, int Verified, int Released,
    int OnHold, int Voided, int Packed = 0, int HandedOver = 0,
    int Missing = 0, int Lost = 0, int ReturnPending = 0, int PackedManually = 0);

/// <summary>Result of a pack (shop) or handover (rider) tag scan.
/// Outcome: ok | already | wrong_order | not_found | voided | not_a_tag | invalid
/// | bag_label | found | found_other_order | manual_ok | missing_marked.
/// Done/Total leave out held-back (missing or lost) garments; Missing counts them.</summary>
public record CheckScanResultDto(string Outcome, string Message, string? PieceCode, int Done, int Total,
    List<CheckPieceDto> Pieces, int Missing = 0, string? Note = null);

/// <summary>Missing = held back (open missing or confirmed lost): not expected in the bag.</summary>
public record CheckPieceDto(Guid Id, string PieceCode, string Label, string? Colour, bool Done, DateTime? DoneAt,
    bool Manual = false, bool Missing = false, bool Lost = false, string? Description = null,
    string? PhotoUrl = null, string? CareLevel = null);

/// <summary>Garment list for one outbound check. Mode applies to handover only
/// (off | optional | required); the pack check is always required for tagged orders.</summary>
public record CheckListDto(Guid OrderId, string OrderNumber, bool Tagged, string Mode, int Done, int Total,
    List<CheckPieceDto> Pieces, int Missing = 0, string? Note = null);

/// <summary>Result of "Found it" (button or scan of a missing tag).</summary>
public record FoundResultDto(PieceDto Piece, Guid OrderId, string OrderNumber, string OrderStatus, bool Delivered,
    string Message);

/// <summary>Order bag label: QR payload pezvo:v1:order:&lt;id&gt; plus what's printed.</summary>
public record BagLabelDto(Guid OrderId, string OrderNumber, string Payload, string CustomerFirstName,
    int GarmentCount, string CareKind, string? CareLabel, bool IsExpressDelivery, string? PickupDate,
    string? PickupDateLabel);

/// <summary>One open problem garment for the admin list: missing, or found after delivery.</summary>
public record MissingItemDto(Guid PieceId, string PieceCode, string Label, string? Colour, string? PhotoUrl,
    Guid OrderId, string OrderNumber, string OrderStatus, string OrderStatusLabel, string CustomerName,
    string? CustomerPhone, string State, DateTime? MissingAt, string? MissingReason, string? MissingReasonLabel,
    string? MissingNote, string? MissingByName, string? MissingPhotoUrl, DateTime? FoundAt);

public record GarmentOrderDto(
    Guid OrderId,
    string OrderNumber,
    string OrderStatus,
    string? FacilityStage,
    string Mode,              // off | optional | required
    bool Enrolled,
    bool CanEnrol,
    string? CannotEnrolReason,
    bool IsAwaitingCount,
    DateTime? CountCheckedAt,
    List<GarmentLineDto> Lines,
    List<DiscrepancyDto> Discrepancies,
    List<PieceDto> Pieces,
    GarmentSummaryDto Summary,
    List<string> ReleaseBlockers,
    bool CanRelease);

public record PieceEventDto(Guid Id, string Type, string? FromStage, string? ToStage, string? ActorName,
    string? Station, string? Location, DateTime CreatedAt, DateTime? ClientAt, string? Reason,
    string? Details, int? ReworkCycle);

public record PieceDetailDto(PieceDto Piece, List<PieceEventDto> Events, List<PieceDto> Components);

/// <summary>
/// Typed scan result. Kind: piece | order | unsupported | invalid | not_found.
/// Always 200 so the app can show a precise message for each case.
/// </summary>
public record ScanResultDto(string Kind, string Message, PieceDto? Piece = null, Guid? OrderId = null,
    string? OrderNumber = null);

public record VerifyTagResultDto(string Outcome, string Message, PieceDto? Piece, GarmentOrderDto? Order);

// ── Requests ────────────────────────────────────────────────────────────────
public record CountLineRequest(Guid OrderItemId, int Received);
public record CountCheckRequest(List<CountLineRequest> Lines, string? Note);
public record ResolveDiscrepancyRequest(string Resolution, string Note);
public record UpdatePieceRequest(string? Description, string? Colour, string? CareNotes, string? ConditionNotes);
public record AddComponentRequest(string Label);
public record VoidPieceRequest(string Reason);
public record RecordPrintRequest(List<Guid> PieceIds, string Outcome, string Adapter, string? Reason, string? Error);
public record VerifyTagRequest(string Code, DateTime? ClientAt);
public record ScanRequest(string Code);
public record ManualCheckRequest(string? Reason);
public record MarkMissingRequest(string? Reason, string? Note);
public record MarkFoundRequest(string? Note);
public record ConfirmLostRequest(string? Resolution);
