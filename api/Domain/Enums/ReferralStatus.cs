namespace Pezvo.API.Domain.Enums;

public enum ReferralStatus
{
    /// <summary>Code applied; the friend's first order isn't delivered yet.</summary>
    Pending = 0,
    /// <summary>Reward paid to both sides.</summary>
    Completed = 1,
    Expired = 2,
    /// <summary>The friend's first order was delivered; an admin checks the
    /// friend's mobile number before the reward is paid
    /// (AppConfig referral_requires_review).</summary>
    AwaitingCheck = 3,
    /// <summary>An admin decided not to pay (reason in Referral.RejectionReason).</summary>
    Rejected = 4
}
