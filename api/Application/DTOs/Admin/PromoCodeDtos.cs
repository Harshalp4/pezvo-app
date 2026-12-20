namespace Pezvo.API.Application.DTOs.Admin;

/// <summary>Admin request to create a campaign promo code.</summary>
public record CreatePromoCodeRequest(
    string Code,
    string Title,
    string Type,              // "PercentDiscount" or "FlatDiscount"
    decimal Value,            // 0 is allowed → tracking-only code (no discount)
    decimal MinOrderAmount,
    decimal? MaxDiscountAmount,
    int? MaxTotalRedemptions,
    int MaxPerUser,
    DateTime? StartsAt,
    DateTime ExpiresAt,
    bool IsHidden = false,           // hidden = influencer/private, not shown in app
    bool NewCustomersOnly = false,   // valid only on the user's first order
    string? SourceType = null,       // Influencer / Poster / WhatsApp / Ad / Other
    string? SourceName = null,
    bool IsActive = true,           // false saves an inactive draft; legacy callers retain existing behavior
    Guid? MarketingChannelId = null); // Marketing → Channels: credit customers to this channel

/// <summary>Admin request to update an existing campaign promo code.</summary>
public record UpdatePromoCodeRequest(
    string Title,
    string Type,
    decimal Value,
    decimal MinOrderAmount,
    decimal? MaxDiscountAmount,
    int? MaxTotalRedemptions,
    int MaxPerUser,
    DateTime? StartsAt,
    DateTime ExpiresAt,
    bool IsHidden,
    bool NewCustomersOnly,
    string? SourceType,
    string? SourceName,
    Guid? MarketingChannelId = null);

/// <summary>
/// Admin request to issue a PERSONAL coupon to one or more specific users. Each
/// selected user gets their own single-use Coupon row with the same code — only
/// those users can redeem it. Code is optional (auto-generated when blank).
/// </summary>
public record IssuePersonalCouponRequest(
    List<Guid> UserIds,
    string? Code,
    string Type,              // "PercentDiscount" or "FlatDiscount"
    decimal Value,
    decimal MinOrderAmount,
    DateTime ExpiresAt);

/// <summary>Campaign promo code as shown in the admin portal.</summary>
public record PromoCodeDto(
    Guid Id,
    string Code,
    string Title,
    string Type,
    decimal Value,
    decimal MinOrderAmount,
    decimal? MaxDiscountAmount,
    int? MaxTotalRedemptions,
    int MaxPerUser,
    int TimesRedeemed,
    bool IsActive,
    bool IsHidden,
    bool NewCustomersOnly,
    string? SourceType,
    string? SourceName,
    DateTime? StartsAt,
    DateTime ExpiresAt,
    DateTime CreatedAt,
    Guid? MarketingChannelId = null);

/// <summary>Per-code acquisition/attribution metrics for the campaigns report.</summary>
public record PromoCodeReportDto(
    Guid Id,
    string Code,
    string Title,
    string? SourceType,
    string? SourceName,
    bool IsHidden,
    bool NewCustomersOnly,
    bool IsActive,
    DateTime ExpiresAt,
    int Signups,          // users first acquired through this code (first-touch)
    int Redemptions,      // total times the code was redeemed
    int Orders,           // orders that used this code
    decimal Revenue,      // gross revenue of orders that used this code
    decimal DiscountGiven,// total discount handed out via this code
    int? MaxTotalRedemptions);

// ── Gift cards ──────────────────────────────────────────────────────────────

public record GiftCardDto(
    Guid Id,
    string Code,
    decimal Amount,
    bool IsActive,
    DateTime? ExpiresAt,
    string? Note,
    DateTime CreatedAt,
    Guid? RedeemedByUserId,
    DateTime? RedeemedAt,
    string? RedeemedByName,
    string? RedeemedByEmail);

public record CreateGiftCardsRequest(decimal Amount, int Count, DateTime? ExpiresAt, string? Note);

public record UpdateGiftCardRequest(bool IsActive);
