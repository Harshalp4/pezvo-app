namespace Pezvo.API.Domain.Enums;

/// <summary>
/// Which processing route a physical garment follows. Decided from the billing
/// line's service when the piece is created (see ServiceRoutes.RouteFor) and
/// stored on the piece so a later catalogue rename can't change a journey
/// that is already under way.
/// </summary>
public enum ServiceRoute
{
    WashIron = 1,
    WashFold = 2,
    IronOnly = 3,
    Specialist = 4,
}

/// <summary>
/// Where a garment is in its own journey. Stored as int; never renumber.
/// Registered = piece exists, tag not yet verified / not released into
/// processing. Voided = created in error before release (kept for history,
/// never deleted).
/// </summary>
public enum PieceStage
{
    Registered = 0,
    Received = 1,
    Sorted = 2,
    Spotting = 3,
    Washing = 4,
    Drying = 5,
    Ironing = 6,
    Folding = 7,
    SpecialistProcessing = 8,
    SpecialistReturned = 9,
    QualityCheck = 10,
    Packed = 11,
    Voided = 99,
}

/// <summary>
/// Physical tag state. Printed only means the print job was handed to a
/// printer (or the preview) — it is NOT proof a label exists. Only a scan of
/// the attached tag moves a piece to Verified.
/// </summary>
public enum TagStatus
{
    NotPrinted = 0,
    Printed = 1,
    Verified = 2,
}
