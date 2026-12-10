namespace Pezvo.API.Application.DTOs.Admin;

/// <summary>Admin create/update payload. Dates are UTC instants; the admin UI converts from IST.</summary>
public record SaveBannerRequest(
    string Title,
    string? Subtitle,
    string? ImageUrl,
    string? WideImageUrl,
    string? MediaType,
    string? VideoUrl,
    string? Emoji,
    string? GradientStart,
    string? GradientEnd,
    string? ActionType,
    string? ActionValue,
    int DisplayOrder,
    bool IsActive,
    DateTime? StartDate,
    DateTime? EndDate,
    bool ShowOnApp,
    bool ShowOnWebsite,
    string? AppSlot,
    Guid? PromoCodeId);

public record BannerAdminDto(
    Guid Id,
    string Title,
    string Subtitle,
    string? ImageUrl,
    string? WideImageUrl,
    string MediaType,
    string? VideoUrl,
    string? Emoji,
    string GradientStart,
    string GradientEnd,
    string ActionType,
    string? ActionValue,
    int DisplayOrder,
    bool IsActive,
    DateTime? StartDate,
    DateTime? EndDate,
    bool ShowOnApp,
    bool ShowOnWebsite,
    string AppSlot,
    Guid? PromoCodeId,
    string Status,
    int Views,
    int Clicks,
    DateTime CreatedAt,
    DateTime? UpdatedAt,
    string? AuditLog);

public record BannerUploadResponse(string Url, string Kind, string ContentType, long Bytes, int? Width, int? Height, string? PreviewUrl = null);

public record BannerDailyStatDto(DateTime Date, string Surface, int Views, int Clicks);

/// <summary>Client-reported impressions/taps, batched. Counts are capped server-side.</summary>
public record BannerEventBatch(List<BannerEventItem> Events);
public record BannerEventItem(Guid BannerId, string Type, int Count, string? Surface);

/// <summary>Static lists the admin form needs (routes, slots) so it never hardcodes them.</summary>
public record BannerOptionsDto(
    IReadOnlyList<BannerRouteOption> Routes,
    IReadOnlyList<string> Slots,
    long MaxImageBytes,
    long MaxVideoBytes);
public record BannerRouteOption(string Value, string Label);
