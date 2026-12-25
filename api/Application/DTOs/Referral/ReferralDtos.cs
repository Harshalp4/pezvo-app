namespace Pezvo.API.Application.DTOs.Referral;

/// <summary>TotalCoinsEarned is legacy (coin referrals). Rupee fields are Pezvo Cash.</summary>
public record ReferralStatsDto(string ReferralCode, int TotalReferrals, int CompletedReferrals, int TotalCoinsEarned,
    decimal TotalEarnedRupees = 0, decimal OnHoldRupees = 0,
    decimal RewardRupees = 0, decimal FriendRewardRupees = 0, decimal MinOrderRupees = 0,
    string CreditOn = "delivered");

/// <summary>GET /api/referrals/friends: the referrer's friends and their reward status.</summary>
public record ReferralFriendsDto(
    string ReferralCode,
    decimal RewardRupees,
    decimal FriendRewardRupees,
    decimal MinOrderRupees,
    string CreditOn,
    decimal TotalEarnedRupees,
    decimal OnHoldRupees,
    List<ReferralFriendDto> Friends);

/// <summary>Status: joined_no_order, ordered_below_min, order_in_progress,
/// waiting_check, credited, rejected.</summary>
public record ReferralFriendDto(
    Guid Id,
    string FriendName,
    DateTime JoinedAt,
    string Status,
    string StatusText,
    decimal RewardRupees,
    decimal? OrderAmount,
    DateTime? CreditedAt,
    string? RejectionReason);

public record ApplyReferralRequest(string ReferralCode);

/// <summary>Status: Pending, AwaitingCheck (first order delivered, reward under
/// review), Completed (rewarded), Rejected (not rewarded: RejectionReason) or Expired.</summary>
public record ReferralHistoryDto(
    Guid Id, string? ReferredUserName, string Status,
    int CoinsEarned, DateTime CreatedAt,
    string? RejectionReason = null,
    // Rupee model (same values as /api/referrals/friends).
    string? RewardStatus = null,
    decimal RewardRupees = 0,
    decimal? OrderAmount = null,
    DateTime? CreditedAt = null);

/// <summary>One automatic pre-check result shown to the admin.</summary>
public record ReferralCheckFlagDto(string Code, string Label);

/// <summary>A referral in the admin "Referrals to check" list.</summary>
public record AdminReferralCheckDto(
    Guid Id,
    string Status,
    Guid FriendUserId,
    string? FriendName,
    /// <summary>Full number for admins who can manage customers, masked otherwise.</summary>
    string? FriendPhone,
    Guid ReferrerUserId,
    string? ReferrerName,
    string? FirstOrderNumber,
    DateTime? FirstOrderDeliveredAt,
    DateTime CreatedAt,
    DateTime? AwaitingCheckSince,
    DateTime? CheckedAt,
    string? RejectionReason,
    int CoinsEarned,
    List<ReferralCheckFlagDto> Flags,
    // ₹ held for / credited to the referrer and the friend.
    decimal RewardRupees = 0,
    decimal FriendRewardRupees = 0,
    // The qualifying order's bill after discounts (before Pezvo Cash) and status.
    decimal? OrderAmount = null,
    string? OrderStatus = null,
    DateTime? CreditedAt = null);

public record RejectReferralRequest(string? Reason);
