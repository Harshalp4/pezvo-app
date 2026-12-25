namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class Referral
{
    public Guid Id { get; set; }
    public Guid ReferrerUserId { get; set; }
    public Guid ReferredUserId { get; set; }
    public string ReferralCode { get; set; } = string.Empty;
    public ReferralStatus Status { get; set; } = ReferralStatus.Pending;
    /// <summary>Legacy: coins paid per side under the old coin referral.</summary>
    public int CoinsEarned { get; set; }

    // ── Rupee reward (Pezvo Cash) ──
    /// <summary>₹ for the person who shared the code, fixed when the friend joined
    /// (referral_reward_rupees). On hold until a qualifying order.</summary>
    public decimal RewardRupees { get; set; }
    /// <summary>₹ for the friend (referral_friend_reward_rupees, default 0).</summary>
    public decimal FriendRewardRupees { get; set; }
    /// <summary>When the reward was credited to Pezvo Cash.</summary>
    public DateTime? CreditedAt { get; set; }
    /// <summary>When the referrer was told the friend placed a qualifying order
    /// (credit on delivery). Sent once.</summary>
    public DateTime? QualifyingNotifiedAt { get; set; }
    /// <summary>When the "your friend hasn't ordered yet" reminder was sent.</summary>
    public DateTime? ReminderSentAt { get; set; }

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
