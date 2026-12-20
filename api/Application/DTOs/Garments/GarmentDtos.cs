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
    string? HandedOverByName = null);

public record GarmentLineDto(Guid OrderItemId, string Label, string ServiceName, string Route,
    int Quantity, int ActivePieces, Guid ServiceId, Guid? GarmentTypeId, Guid? ServiceTreatmentId,
    string? GarmentTypeName, decimal PricePerPiece, string? CareLevelCode = null);

public record DiscrepancyDto(Guid Id, Guid? OrderItemId, string ItemLabel, int Booked, int Received,
    string? Note, bool IsResolved, string? Resolution, string? ResolutionNote, DateTime CreatedAt);

public record GarmentSummaryDto(int Expected, int Active, int Printed, int Verified, int Released,
    int OnHold, int Voided, int Packed = 0, int HandedOver = 0);

/// <summary>Result of a pack (shop) or handover (rider) tag scan.
/// Outcome: ok | already | wrong_order | not_found | voided | not_a_tag | invalid.</summary>
public record CheckScanResultDto(string Outcome, string Message, string? PieceCode, int Done, int Total,
    List<CheckPieceDto> Pieces);

public record CheckPieceDto(Guid Id, string PieceCode, string Label, string? Colour, bool Done, DateTime? DoneAt);

/// <summary>Garment list for one outbound check. Mode applies to handover only
/// (off | optional | required); the pack check is always required for tagged orders.</summary>
public record CheckListDto(Guid OrderId, string OrderNumber, bool Tagged, string Mode, int Done, int Total,
    List<CheckPieceDto> Pieces);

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
