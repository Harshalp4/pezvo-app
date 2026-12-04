namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

/// <summary>
/// Rewards-only wallet ledger (no top-ups). Amount is positive for a credit and
/// negative for a debit. User.WalletBalance is kept equal to the sum of a
/// user's rows, always updated in the same SaveChanges as the row.
/// </summary>
public class WalletTransaction
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public decimal Amount { get; set; }
    public WalletTxnType Type { get; set; }
    public string Description { get; set; } = string.Empty;
    public Guid? OrderId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
    public Order? Order { get; set; }
}
