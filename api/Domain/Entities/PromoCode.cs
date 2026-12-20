namespace Pezvo.API.Domain.Entities;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Enums;

/// <summary>
/// A campaign/public promo code created by an admin and redeemable by many users
/// (e.g. "DIWALI50"). Distinct from <see cref="Coupon"/>, which is a single
/// per-user reward (welcome bonus, spin/scratch wins). Per-user and total usage
/// limits are enforced via <see cref="PromoRedemption"/> rows.
/// </summary>
[Index(nameof(Code), IsUnique = true)]
public class PromoCode
{
    public Guid Id { get; set; }

    /// <summary>Uppercase code customers type at checkout, e.g. "DIWALI50".</summary>
    public string Code { get; set; } = string.Empty;

    /// <summary>Short human-readable campaign name shown in the admin portal.</summary>
    public string Title { get; set; } = string.Empty;

    public RewardType Type { get; set; } = RewardType.PercentDiscount;

    /// <summary>Percent (when Type=PercentDiscount) or flat ₹ (when FlatDiscount).</summary>
    public decimal Value { get; set; }

    public decimal MinOrderAmount { get; set; }

    /// <summary>Cap on the discount for percentage codes (e.g. 50% up to ₹100). Null = no cap.</summary>
    public decimal? MaxDiscountAmount { get; set; }

    /// <summary>Total redemptions allowed across all users. Null = unlimited.</summary>
    public int? MaxTotalRedemptions { get; set; }

    /// <summary>How many times each user may use this code.</summary>
    public int MaxPerUser { get; set; } = 1;

    /// <summary>Running counter of total redemptions (kept in sync on redeem).</summary>
    public int TimesRedeemed { get; set; }

    public bool IsActive { get; set; } = true;

    /// <summary>
    /// Hidden codes never appear in the app's offers list and are never
    /// broadcast — they only work if the user types the exact code at checkout.
    /// Used for influencer / private codes. Public codes (false) show in-app.
    /// </summary>
    public bool IsHidden { get; set; } = false;

    /// <summary>
    /// When true the code is valid ONLY on a user's first order (no prior,
    /// non-cancelled orders). This both restricts the discount to genuinely new
    /// customers and makes attribution clean — every redemption is an
    /// acquisition. Used for influencer/new-customer codes.
    /// </summary>
    public bool NewCustomersOnly { get; set; } = false;

    /// <summary>
    /// Attribution channel for reporting: "Influencer", "Poster", "WhatsApp",
    /// "Ad", "Other". Null for a generic promo with no source.
    /// </summary>
    public string? SourceType { get; set; }

    /// <summary>Human label for the source, e.g. "Influencer – Riya".</summary>
    public string? SourceName { get; set; }

    /// <summary>
    /// Marketing channel this code belongs to (Marketing → Channels). Customers
    /// first acquired through the code are credited to the channel.
    /// </summary>
    public Guid? MarketingChannelId { get; set; }

    public DateTime? StartsAt { get; set; }
    public DateTime ExpiresAt { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public Guid? CreatedByAdminId { get; set; }

    public ICollection<PromoRedemption> Redemptions { get; set; } = new List<PromoRedemption>();
}
