namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rewards;

public interface IRewardsService
{
    // Spin wheel
    Task<Result<SpinStatusDto>> GetSpinStatusAsync(Guid userId);
    Task<Result<SpinResultDto>> SpinAsync(Guid userId);

    // Scratch cards
    Task<Result<List<ScratchCardDto>>> GetScratchCardsAsync(Guid userId);
    Task<Result<ScratchRevealDto>> RevealScratchCardAsync(Guid userId, Guid cardId);
    Task CreateScratchCardForOrderAsync(Guid userId, Guid orderId);

    // Delivery side-effects: scratch card, golden-hour coins, passport coupon.
    // Call from EVERY path that moves an order to Delivered (after it is saved).
    // Never throws — each side-effect is independently caught and logged.
    Task OnOrderDeliveredAsync(Guid orderId);

    // Wardrobe passport + home-screen summary
    Task<Result<PassportDto>> GetPassportAsync(Guid userId);
    Task<Result<LoyaltyCardDto>> GetLoyaltyCardAsync(Guid userId);
    Task<Result<RewardsSummaryDto>> GetSummaryAsync(Guid userId);

    // Streak
    Task<Result<StreakDto>> GetStreakAsync(Guid userId);
    Task<Result<CheckInResultDto>> CheckInAsync(Guid userId);

    // Games
    Task<Result<GameStatusDto>> GetGameStatusAsync(Guid userId, string gameType);
    Task<Result<GamePlayResultDto>> SubmitGameScoreAsync(Guid userId, string gameType, int score);

    // Coupons
    Task<Result<List<CouponDto>>> GetActiveCouponsAsync(Guid userId);

    // Hub
    Task<Result<RewardsHubDto>> GetRewardsHubAsync(Guid userId);
}
