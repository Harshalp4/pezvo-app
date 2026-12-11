namespace Pezvo.API.Application.DTOs.Referral;

public record ReferralStatsDto(string ReferralCode, int TotalReferrals, int CompletedReferrals, int TotalCoinsEarned);

public record ApplyReferralRequest(string ReferralCode);

/// <summary>Status: Pending, AwaitingCheck (first order delivered, reward under
/// review), Completed (rewarded), Rejected (not rewarded: RejectionReason) or Expired.</summary>
public record ReferralHistoryDto(
    Guid Id, string? ReferredUserName, string Status,
    int CoinsEarned, DateTime CreatedAt,
    string? RejectionReason = null);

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
    List<ReferralCheckFlagDto> Flags);

public record RejectReferralRequest(string? Reason);
