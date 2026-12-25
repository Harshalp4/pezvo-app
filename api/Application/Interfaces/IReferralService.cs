namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;

public interface IReferralService
{
    Task<Result<ReferralStatsDto>> GetReferralStatsAsync(Guid userId);
    Task<Result<bool>> ApplyReferralCodeAsync(Guid userId, string referralCode);
    Task<Result<List<ReferralHistoryDto>>> GetReferralHistoryAsync(Guid userId);
    /// <summary>A friend's order was delivered: credit, or wait for an admin check.</summary>
    Task RewardReferralAsync(Guid referredUserId, Guid? orderId = null);
    /// <summary>Re-check a friend's held referral after an order was placed, re-priced, delivered or cancelled.</summary>
    Task OnFriendOrderAsync(Guid referredUserId, Guid orderId);
    Task<Result<ReferralFriendsDto>> GetFriendsAsync(Guid userId);
    /// <summary>"Your friend hasn't ordered yet" reminders (referral_reminder_days).</summary>
    Task<int> SendRemindersAsync(int max = 100);
    Task<Result<bool>> ApproveReferralAsync(Guid referralId, Guid adminUserId);
    Task<Result<bool>> RejectReferralAsync(Guid referralId, Guid adminUserId, string? reason);
    Task<int> CountAwaitingCheckAsync();
    Task<Result<List<AdminReferralCheckDto>>> GetReferralsForCheckAsync(string? status, bool showFullPhone);
}
