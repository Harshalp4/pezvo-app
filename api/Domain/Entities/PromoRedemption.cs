namespace Pezvo.API.Domain.Entities;

using Microsoft.EntityFrameworkCore;

/// <summary>
/// One row per time a user redeems a <see cref="PromoCode"/>. Used to enforce the
/// per-user limit and the total redemption cap, and to audit campaign usage.
/// </summary>
[Index(nameof(PromoCodeId), nameof(UserId))]
public class PromoRedemption
{
    public Guid Id { get; set; }

    public Guid PromoCodeId { get; set; }
    public PromoCode PromoCode { get; set; } = null!;

    public Guid UserId { get; set; }
    public User User { get; set; } = null!;

    /// <summary>The order the code was applied to. Null until the order is created/finalized.</summary>
    public Guid? OrderId { get; set; }

    /// <summary>Discount actually granted (₹), recorded when applied to the bill.</summary>
    public decimal DiscountAmount { get; set; }

    public DateTime RedeemedAt { get; set; } = DateTime.UtcNow;
}
