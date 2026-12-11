namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class Referral
{
    public Guid Id { get; set; }
    public Guid ReferrerUserId { get; set; }
    public Guid ReferredUserId { get; set; }
    public string ReferralCode { get; set; } = string.Empty;
    public ReferralStatus Status { get; set; } = ReferralStatus.Pending;
    public int CoinsEarned { get; set; }

    // ── Admin check before paying (referral_requires_review) ──
    /// <summary>The friend's delivered first order that moved this to AwaitingCheck.</summary>
    public Guid? FirstOrderId { get; set; }
    /// <summary>When the friend's first order was delivered and the check started.</summary>
    public DateTime? AwaitingCheckSince { get; set; }
    /// <summary>When an admin approved or rejected it.</summary>
    public DateTime? CheckedAt { get; set; }
    /// <summary>The admin who approved or rejected it.</summary>
    public Guid? CheckedByUserId { get; set; }
    /// <summary>Why it wasn't rewarded (shown to both customers).</summary>
    public string? RejectionReason { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public User ReferrerUser { get; set; } = null!;
    public User ReferredUser { get; set; } = null!;
}
