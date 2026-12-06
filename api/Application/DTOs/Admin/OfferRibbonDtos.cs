namespace Pezvo.API.Application.DTOs.Admin;

/// <summary>Admin create/update payload for an offer ribbon. Dates are UTC instants.</summary>
public record SaveOfferRibbonRequest(
    string Text,
    Guid? PromoCodeId,
    string? ActionType,
    string? ActionValue,
    string? Style,
    string? HomeStyle,
    string? TicketTitle,
    string? TicketSubtitle,
    List<string>? Screens,
    bool ShowSideTab,
    string? CornerLabel,
    List<string>? CornerServiceIds,
    bool CornerOnBookCard,
    bool CornerOnRewardsCard,
    string? Audience,
    DateTime? StartsAt,
    DateTime? EndsAt,
    bool ShowCountdown,
    bool Dismissible = true,
    int DisplayOrder = 0,
    bool IsActive = true);

public record OfferRibbonAdminDto(
    Guid Id,
    string Text,
    Guid? PromoCodeId,
    string? PromoCode,
    string ActionType,
    string? ActionValue,
    string Style,
    string HomeStyle,
    string? TicketTitle,
    string? TicketSubtitle,
    List<string> Screens,
    bool ShowSideTab,
    string? CornerLabel,
    List<string> CornerServiceIds,
    bool CornerOnBookCard,
    bool CornerOnRewardsCard,
    string Audience,
    DateTime? StartsAt,
    DateTime? EndsAt,
    bool ShowCountdown,
    bool Dismissible,
    int DisplayOrder,
    bool IsActive,
    /// <summary>"live" | "scheduled" | "paused" | "ended".</summary>
    string Status,
    DateTime CreatedAt,
    DateTime? UpdatedAt,
    string? AuditLog);

/// <summary>Static lists the admin editor needs, so it never hardcodes them.</summary>
public record OfferRibbonOptionsDto(
    IReadOnlyList<BannerRouteOption> Routes,
    IReadOnlyList<string> Screens,
    IReadOnlyList<string> Styles,
    IReadOnlyList<string> HomeStyles,
    IReadOnlyList<string> ActionTypes,
    IReadOnlyList<string> Audiences);
