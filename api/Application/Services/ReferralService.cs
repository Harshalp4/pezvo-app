namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public class ReferralService : IReferralService
{
    private readonly IRepository<User> _userRepo;
    private readonly IRepository<Referral> _referralRepo;
    private readonly IRepository<CoinsLedger> _coinsRepo;
    private readonly Infrastructure.Data.AppDbContext _dbContext;
    private readonly INotificationService _notifications;
    private readonly ILogger<ReferralService> _logger;

    public ReferralService(
        IRepository<User> userRepo,
        IRepository<Referral> referralRepo,
        IRepository<CoinsLedger> coinsRepo,
        Infrastructure.Data.AppDbContext dbContext,
        INotificationService notifications,
        ILogger<ReferralService> logger)
    {
        _userRepo = userRepo;
        _referralRepo = referralRepo;
        _coinsRepo = coinsRepo;
        _dbContext = dbContext;
        _notifications = notifications;
        _logger = logger;
    }

    public async Task<Result<ReferralStatsDto>> GetReferralStatsAsync(Guid userId)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<ReferralStatsDto>.NotFound("User not found");

        var referrals = await _referralRepo.FindAsync(r => r.ReferrerUserId == userId);
        var referralList = referrals.ToList();

        return Result<ReferralStatsDto>.Success(new ReferralStatsDto(
            user.ReferralCode,
            referralList.Count,
            referralList.Count(r => r.Status == ReferralStatus.Completed),
            referralList.Sum(r => r.CoinsEarned)));
    }

    /// <summary>Codes are stored upper-case; friends often type or paste them
    /// in lower case or with spaces around them.</summary>
    public static string NormalizeCode(string? code) =>
        (code ?? string.Empty).Trim().ToUpperInvariant();

    public async Task<Result<bool>> ApplyReferralCodeAsync(Guid userId, string referralCode)
    {
        referralCode = NormalizeCode(referralCode);
        var referrer = await _userRepo.FirstOrDefaultAsync(u => u.ReferralCode == referralCode);
        if (referrer == null || referrer.IsDeleted) return Result<bool>.Failure("Invalid referral code");
        if (referrer.Id == userId) return Result<bool>.Failure("Cannot use your own referral code");

        var existingReferral = await _referralRepo.AnyAsync(r => r.ReferredUserId == userId);
        if (existingReferral) return Result<bool>.Failure("Referral already applied");

        // Referral codes are for new customers: once someone has placed an
        // order (not cancelled) it's too late to apply one.
        var hasOrdered = await _dbContext.Orders.AnyAsync(o =>
            o.UserId == userId && o.Status != OrderStatus.Cancelled);
        if (hasOrdered) return Result<bool>.Failure("Referral codes can only be used before your first order");

        // No two-way referrals: if you referred this person, you can't use their code.
        var circular = await _referralRepo.AnyAsync(r =>
            r.ReferrerUserId == userId && r.ReferredUserId == referrer.Id);
        if (circular) return Result<bool>.Failure("You can't use the code of someone you referred");

        await _referralRepo.AddAsync(new Referral
        {
            Id = Guid.NewGuid(),
            ReferrerUserId = referrer.Id,
            ReferredUserId = userId,
            ReferralCode = referralCode,
            Status = ReferralStatus.Pending
        });
        await _referralRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<List<ReferralHistoryDto>>> GetReferralHistoryAsync(Guid userId)
    {
        var referrals = await _referralRepo.Query()
            .Where(r => r.ReferrerUserId == userId)
            .Include(r => r.ReferredUser)
            .OrderByDescending(r => r.CreatedAt)
            .ToListAsync();

        var history = referrals.Select(r => new ReferralHistoryDto(
            r.Id, r.ReferredUser.Name, r.Status.ToString(),
            r.CoinsEarned, r.CreatedAt)).ToList();

        return Result<List<ReferralHistoryDto>>.Success(history);
    }

    public async Task RewardReferralAsync(Guid referredUserId)
    {
        var referral = await _referralRepo.FirstOrDefaultAsync(r =>
            r.ReferredUserId == referredUserId && r.Status == ReferralStatus.Pending);
        if (referral == null) return;

        var configs = await _dbContext.AppConfigs
            .Where(c => c.Key == "referral_bonus_coins" || c.Key == "coins_per_rupee")
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        var rewardCoins = configs.TryGetValue("referral_bonus_coins", out var rc) && int.TryParse(rc, out var parsed)
            ? Math.Max(parsed, 0) : 500;
        var coinsPerRupee = configs.TryGetValue("coins_per_rupee", out var cpr) && int.TryParse(cpr, out var c) && c > 0
            ? c : 10;

        // Claim the referral atomically (Pending -> Completed in one UPDATE) so two
        // deliveries landing at the same time can't both pay it.
        var claimed = await _dbContext.Referrals
            .Where(r => r.Id == referral.Id && r.Status == ReferralStatus.Pending)
            .ExecuteUpdateAsync(u => u
                .SetProperty(r => r.Status, ReferralStatus.Completed)
                .SetProperty(r => r.CoinsEarned, rewardCoins)
                .SetProperty(r => r.UpdatedAt, DateTime.UtcNow));
        if (claimed == 0) return;
        // Keep the tracked copy in step with the row so SaveChanges below doesn't
        // write the old status back.
        _dbContext.Entry(referral).State = EntityState.Detached;

        var referrer = await _userRepo.GetByIdAsync(referral.ReferrerUserId);
        var referred = await _userRepo.GetByIdAsync(referredUserId);
        if (rewardCoins == 0) return;

        try
        {
            if (referrer != null)
            {
                referrer.CoinBalance += rewardCoins;
                _userRepo.Update(referrer);
                await _coinsRepo.AddAsync(new CoinsLedger
                {
                    Id = Guid.NewGuid(), UserId = referrer.Id, Amount = rewardCoins,
                    Type = CoinsType.Referral,
                    Description = $"Referral reward · {FirstName(referred?.Name) ?? "your friend"}'s first order"
                });
            }

            if (referred != null)
            {
                referred.CoinBalance += rewardCoins;
                _userRepo.Update(referred);
                await _coinsRepo.AddAsync(new CoinsLedger
                {
                    Id = Guid.NewGuid(), UserId = referred.Id, Amount = rewardCoins,
                    Type = CoinsType.Referral, Description = "Referral welcome bonus"
                });
            }

            await _referralRepo.SaveChangesAsync();
        }
        catch
        {
            // Coins didn't land: put the referral back to Pending so the next
            // delivery retries it instead of silently losing the reward.
            await _dbContext.Referrals
                .Where(r => r.Id == referral.Id)
                .ExecuteUpdateAsync(u => u
                    .SetProperty(r => r.Status, ReferralStatus.Pending)
                    .SetProperty(r => r.CoinsEarned, 0));
            throw;
        }

        _logger.LogInformation("Referral reward processed for referrer {ReferrerId} and referred {ReferredId}",
            referral.ReferrerUserId, referredUserId);

        var rupees = rewardCoins / coinsPerRupee;
        var worth = rupees > 0 ? $" (worth \u20B9{rupees})" : "";
        if (referrer != null)
            await _notifications.SendNotificationAsync(referrer.Id, "You earned a referral reward",
                $"{FirstName(referred?.Name) ?? "Your friend"}'s first Pezvo order was delivered. {rewardCoins} coins{worth} added to your balance.",
                NotificationType.Referral);
        if (referred != null)
            await _notifications.SendNotificationAsync(referred.Id, "Referral bonus unlocked",
                $"Thanks for joining with a friend's code. {rewardCoins} coins{worth} added to your balance.",
                NotificationType.Referral);
    }

    private static string? FirstName(string? name)
    {
        var first = name?.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return string.IsNullOrEmpty(first) ? null : first;
    }
}
