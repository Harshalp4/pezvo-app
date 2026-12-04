namespace Pezvo.API.Domain.Entities;

/// <summary>
/// Admin-issued, single-use gift card. Redeeming it credits the customer's
/// rewards wallet (WalletTxnType.GiftCard) with <see cref="Amount"/>.
/// Code format: "PZGC-XXXX-XXXX" (uppercase, no ambiguous characters).
/// </summary>
public class GiftCard
{
    public Guid Id { get; set; }
    public string Code { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTime? ExpiresAt { get; set; }
    public string? Note { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public Guid? RedeemedByUserId { get; set; }
    public DateTime? RedeemedAt { get; set; }

    public User? RedeemedByUser { get; set; }
}
