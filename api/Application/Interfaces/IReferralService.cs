namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;

public interface IReferralService
{
    Task<Result<ReferralStatsDto>> GetReferralStatsAsync(Guid userId);
    Task<Result<bool>> ApplyReferralCodeAsync(Guid userId, string referralCode);
    Task<Result<List<ReferralHistoryDto>>> GetReferralHistoryAsync(Guid userId);
    Task RewardReferralAsync(Guid referredUserId);
}
