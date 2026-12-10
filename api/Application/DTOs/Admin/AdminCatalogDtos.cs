namespace Pezvo.API.Application.DTOs.Admin;

// ===========================================================
// Admin catalog DTOs — richer than the public /api/services
// DTOs because admins need to see inactive items and counts.
// ===========================================================

public record AdminServiceDto(
    Guid Id,
    string Name,
    string? Description,
    string Category,
    decimal PricePerPiece,
    string? Emoji,
    string? IconUrl,
    bool IsActive,
    int SortOrder,
    int GarmentCount,
    int TreatmentCount,
    bool CareLevelsEnabled = false,
    string? DisplayName = null);

public record CreateServiceRequest(
    string Name,
    string? Description,
    string? Category,
    decimal PricePerPiece,
    string? Emoji,
    int? SortOrder);

public record UpdateServiceRequest(
    string? Name,
    string? Description,
    string? Category,
    decimal? PricePerPiece,
    string? Emoji,
    bool? IsActive,
    int? SortOrder);

public record AdminGarmentDto(
    Guid Id,
    Guid ServiceId,
    string ServiceName,
    string Name,
    string? Emoji,
    decimal? PriceOverride,
    int SortOrder);

public record CreateGarmentRequest(
    Guid ServiceId,
    string Name,
    string? Emoji,
    decimal? PriceOverride,
    int? SortOrder);

public record UpdateGarmentRequest(
    string? Name,
    string? Emoji,
    decimal? PriceOverride,
    int? SortOrder);

public record AdminTreatmentDto(
    Guid Id,
    Guid ServiceId,
    string ServiceName,
    string Name,
    string? Description,
    decimal PriceMultiplier,
    bool IsActive,
    int SortOrder);

public record CreateTreatmentRequest(
    Guid ServiceId,
    string Name,
    string? Description,
    decimal PriceMultiplier,
    int? SortOrder);

public record UpdateTreatmentRequest(
    string? Name,
    string? Description,
    decimal? PriceMultiplier,
    bool? IsActive,
    int? SortOrder);

// ===========================================================
// Care levels (Services → Care levels)
// ===========================================================

public record AdminCareLevelsDto(
    Guid ServiceId,
    string Name,
    string? DisplayName,
    bool CareLevelsEnabled,
    decimal PricePerPiece,
    List<AdminCareLevelDto> Levels,
    List<AdminCareItemDto> Items,
    string BadgeStyle = "ribbon");

/// <summary>Id is null for a level that isn't saved yet (defaults shown).</summary>
public record AdminCareLevelDto(
    Guid? Id,
    string Code,
    string Name,
    string? Benefits,
    decimal PriceMultiplier,
    int? TurnaroundHours,
    decimal CoinMultiplier,
    bool IsDefault,
    string? BadgeText,
    bool ShowBadge,
    bool IsActive,
    int SortOrder,
    List<Pezvo.API.Application.DTOs.Service.CareLevelFeatureDto>? Features = null,
    string? ImageUrl = null,
    bool AutoMostChosen = false);

public record AdminCareItemDto(
    Guid GarmentTypeId,
    string Name,
    decimal BasePrice,               // today's plain price of the item
    List<AdminCareItemPriceDto> Prices);

public record AdminCareItemPriceDto(
    string Code,
    decimal ComputedPrice,           // base × multiplier, rounded
    decimal? OverridePrice,          // admin's own price, null = use computed
    decimal Price);                  // what customers pay

public record UpdateCareLevelsRequest(
    bool CareLevelsEnabled,
    string? DisplayName,
    List<UpdateCareLevelRequest> Levels,
    // "ribbon" | "label" | "none"; null keeps the saved style (older admin builds).
    string? BadgeStyle = null);

public record UpdateCareLevelRequest(
    string Code,
    string Name,
    string? Benefits,
    decimal PriceMultiplier,
    int? TurnaroundHours,
    decimal CoinMultiplier,
    bool IsDefault,
    string? BadgeText,
    bool ShowBadge,
    bool IsActive = true,
    // Null keeps the saved list (older admin builds don't send it).
    List<Pezvo.API.Application.DTOs.Service.CareLevelFeatureDto>? Features = null,
    string? ImageUrl = null,
    bool AutoMostChosen = false);

/// <summary>Price null clears the override (back to the computed price).</summary>
public record SetCareItemPriceRequest(decimal? Price);
