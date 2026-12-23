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
            o.UserId == userId && o.Status != OrderStatus.Cancelled && !o.IsTest);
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
            r.CoinsEarned, r.CreatedAt,
            r.Status == ReferralStatus.Rejected ? r.RejectionReason : null)).ToList();

        return Result<List<ReferralHistoryDto>>.Success(history);
    }

    /// <summary>
    /// The friend's first order was delivered. With referral_requires_review on
    /// (the default) the referral moves to AwaitingCheck for an admin to check
    /// the friend's mobile number; with it off both sides are paid right away.
    /// Only Pending referrals move, so this runs at most once per friend.
    /// </summary>
    public async Task RewardReferralAsync(Guid referredUserId, Guid? orderId = null)
    {
        var referral = await _referralRepo.FirstOrDefaultAsync(r =>
            r.ReferredUserId == referredUserId && r.Status == ReferralStatus.Pending);
        if (referral == null) return;

        if (await RequiresReviewAsync())
        {
            var now = DateTime.UtcNow;
            var moved = await _dbContext.Referrals
                .Where(r => r.Id == referral.Id && r.Status == ReferralStatus.Pending)
                .ExecuteUpdateAsync(u => u
                    .SetProperty(r => r.Status, ReferralStatus.AwaitingCheck)
                    .SetProperty(r => r.FirstOrderId, orderId)
                    .SetProperty(r => r.AwaitingCheckSince, now)
                    .SetProperty(r => r.UpdatedAt, now));
            _dbContext.Entry(referral).State = EntityState.Detached;
            if (moved > 0)
                _logger.LogInformation("Referral {ReferralId} is waiting for an admin check", referral.Id);
            return;
        }

        await PayAsync(referral, ReferralStatus.Pending, checkedBy: null);
    }

    /// <summary>AppConfig referral_requires_review; missing or unreadable = true.</summary>
    private async Task<bool> RequiresReviewAsync()
    {
        var value = await _dbContext.AppConfigs
            .Where(c => c.Key == "referral_requires_review")
            .Select(c => c.Value).FirstOrDefaultAsync();
        return !bool.TryParse(value?.Trim(), out var b) || b;
    }

    public async Task<Result<bool>> ApproveReferralAsync(Guid referralId, Guid adminUserId)
    {
        var referral = await _referralRepo.GetByIdAsync(referralId);
        if (referral == null) return Result<bool>.NotFound("Referral not found");
        if (referral.Status != ReferralStatus.AwaitingCheck)
            return Result<bool>.Failure($"This referral is {StatusWord(referral.Status)}, not waiting for a check.");

        var paid = await PayAsync(referral, ReferralStatus.AwaitingCheck, adminUserId);
        return paid
            ? Result<bool>.Success(true)
            : Result<bool>.Failure("This referral was already checked by someone else.");
    }

    public async Task<Result<bool>> RejectReferralAsync(Guid referralId, Guid adminUserId, string? reason)
    {
        var why = reason?.Trim();
        if (string.IsNullOrEmpty(why)) return Result<bool>.Failure("Please give a reason. Both customers will see it.");
        if (why.Length > 300) return Result<bool>.Failure("Keep the reason under 300 characters.");

        var referral = await _referralRepo.Query().AsNoTracking()
            .FirstOrDefaultAsync(r => r.Id == referralId);
        if (referral == null) return Result<bool>.NotFound("Referral not found");
        if (referral.Status != ReferralStatus.AwaitingCheck)
            return Result<bool>.Failure($"This referral is {StatusWord(referral.Status)}, not waiting for a check.");

        var now = DateTime.UtcNow;
        var claimed = await _dbContext.Referrals
            .Where(r => r.Id == referralId && r.Status == ReferralStatus.AwaitingCheck)
            .ExecuteUpdateAsync(u => u
                .SetProperty(r => r.Status, ReferralStatus.Rejected)
                .SetProperty(r => r.RejectionReason, why)
                .SetProperty(r => r.CoinsEarned, 0)
                .SetProperty(r => r.CheckedAt, now)
                .SetProperty(r => r.CheckedByUserId, adminUserId)
                .SetProperty(r => r.UpdatedAt, now));
        if (claimed == 0) return Result<bool>.Failure("This referral was already checked by someone else.");

        var referred = await _dbContext.Users.AsNoTracking().FirstOrDefaultAsync(u => u.Id == referral.ReferredUserId);
        var said = why.TrimEnd('.', ' ');
        _logger.LogInformation("Referral {ReferralId} rejected by {AdminId}", referralId, adminUserId);

        await _notifications.SendNotificationAsync(referral.ReferrerUserId, "About your referral reward",
            $"We checked {FirstName(referred?.Name) ?? "your friend"}'s referral and couldn't give a reward this time. Reason: {said}. " +
            "If you think this is a mistake, please contact us.",
            NotificationType.Referral);
        await _notifications.SendNotificationAsync(referral.ReferredUserId, "About your referral bonus",
            $"Thanks for joining Pezvo. We couldn't give the referral bonus this time. Reason: {said}. " +
            "If you think this is a mistake, please contact us.",
            NotificationType.Referral);
        return Result<bool>.Success(true);
    }

    public Task<int> CountAwaitingCheckAsync() =>
        _dbContext.Referrals.CountAsync(r => r.Status == ReferralStatus.AwaitingCheck);

    public async Task<Result<List<AdminReferralCheckDto>>> GetReferralsForCheckAsync(string? status, bool showFullPhone)
    {
        var query = _dbContext.Referrals.AsNoTracking()
            .Include(r => r.ReferredUser).Include(r => r.ReferrerUser).AsQueryable();
        var st = string.IsNullOrWhiteSpace(status) ? "AwaitingCheck" : status.Trim();
        var waitingOnly = true;
        if (!st.Equals("all", StringComparison.OrdinalIgnoreCase))
        {
            if (!Enum.TryParse<ReferralStatus>(st, true, out var parsed))
                return Result<List<AdminReferralCheckDto>>.Failure("status must be AwaitingCheck, Pending, Completed, Rejected, Expired or all");
            query = query.Where(r => r.Status == parsed);
            waitingOnly = parsed == ReferralStatus.AwaitingCheck;
        }
        else waitingOnly = false;

        // Waiting: oldest first (a queue). Others: most recently changed first.
        query = waitingOnly
            ? query.OrderBy(r => r.AwaitingCheckSince ?? r.UpdatedAt)
            : query.OrderByDescending(r => r.UpdatedAt);
        var rows = await query.Take(200).ToListAsync();

        var orderIds = rows.Where(r => r.FirstOrderId != null).Select(r => r.FirstOrderId!.Value).ToList();
        var orders = await _dbContext.Orders.AsNoTracking()
            .Where(o => orderIds.Contains(o.Id))
            .Select(o => new { o.Id, o.OrderNumber, o.DeliveredAt })
            .ToDictionaryAsync(o => o.Id);

        var result = new List<AdminReferralCheckDto>();
        foreach (var r in rows)
        {
            var flags = await ComputeFlagsAsync(r);
            var order = r.FirstOrderId is Guid oid && orders.TryGetValue(oid, out var o) ? o : null;
            result.Add(new AdminReferralCheckDto(
                r.Id, r.Status.ToString(),
                r.ReferredUserId, r.ReferredUser?.Name,
                showFullPhone ? r.ReferredUser?.Phone : MaskPhone(r.ReferredUser?.Phone),
                r.ReferrerUserId, r.ReferrerUser?.Name,
                order?.OrderNumber, order?.DeliveredAt ?? r.AwaitingCheckSince,
                r.CreatedAt, r.AwaitingCheckSince, r.CheckedAt, r.RejectionReason, r.CoinsEarned,
                flags));
        }
        return Result<List<AdminReferralCheckDto>>.Success(result);
    }

    // ── Automatic pre-checks ────────────────────────────────────────────────

    /// <summary>
    /// The 10-digit Indian mobile number in <paramref name="phone"/> (spaces,
    /// dashes, brackets, +91 / 91 / 0 prefixes removed), or null when it isn't
    /// 10 digits starting 6-9.
    /// </summary>
    public static string? NormalizeIndianMobile(string? phone)
    {
        if (string.IsNullOrWhiteSpace(phone)) return null;
        var s = phone.Trim();
        var plus = s.StartsWith('+');
        var digits = new string(s.Where(char.IsDigit).ToArray());
        if (s.Any(ch => !char.IsDigit(ch) && ch != '+' && ch != ' ' && ch != '-' && ch != '(' && ch != ')'))
            return null;
        if (plus)
        {
            if (!digits.StartsWith("91")) return null;
            digits = digits[2..];
        }
        else if (digits.Length == 12 && digits.StartsWith("91")) digits = digits[2..];
        else if (digits.Length == 11 && digits.StartsWith('0')) digits = digits[1..];
        if (digits.Length != 10 || digits[0] < '6') return null;
        return digits;
    }

    /// <summary>"+91 98•••••210" style: first two and last three digits.</summary>
    public static string? MaskPhone(string? phone)
    {
        if (string.IsNullOrWhiteSpace(phone)) return phone;
        var n = NormalizeIndianMobile(phone);
        if (n != null) return $"+91 {n[..2]}\u2022\u2022\u2022\u2022\u2022{n[7..]}";
        var t = phone.Trim();
        return t.Length <= 3 ? new string('\u2022', t.Length) : new string('\u2022', t.Length - 3) + t[^3..];
    }

    private async Task<List<ReferralCheckFlagDto>> ComputeFlagsAsync(Referral r)
    {
        var flags = new List<ReferralCheckFlagDto>();
        var friendPhone = r.ReferredUser?.Phone;
        var referrerPhone = r.ReferrerUser?.Phone;

        if (string.IsNullOrWhiteSpace(friendPhone))
        {
            flags.Add(new("phone_missing", "No mobile number on the friend's account"));
        }
        else
        {
            var mobile = NormalizeIndianMobile(friendPhone);
            if (mobile == null)
            {
                flags.Add(new("phone_invalid", "Not a valid Indian mobile number"));
            }
            else
            {
                if (NormalizeIndianMobile(referrerPhone) == mobile)
                    flags.Add(new("same_as_referrer", "Same mobile number as the person who referred them"));

                // Other accounts with the same number (stored in any format).
                var others = await _dbContext.Users.AsNoTracking()
                    .Where(u => u.Id != r.ReferredUserId && u.Id != r.ReferrerUserId && u.Phone.EndsWith(mobile))
                    .Select(u => new { u.Id, u.Name, u.Phone })
                    .ToListAsync();
                var sameNumber = others.Where(u => NormalizeIndianMobile(u.Phone) == mobile).ToList();
                if (sameNumber.Count > 0)
                {
                    var ids = sameNumber.Select(u => u.Id).ToList();
                    var inOtherReferral = await _dbContext.Referrals.AsNoTracking()
                        .AnyAsync(x => x.Id != r.Id && ids.Contains(x.ReferredUserId));
                    var names = string.Join(", ", sameNumber.Take(3).Select(u => FirstName(u.Name) ?? "no name"));
                    flags.Add(new("phone_used_elsewhere", inOtherReferral
                        ? $"Number already used in another referral ({names})"
                        : $"Number already on another account ({names})"));
                }
            }
        }

        // Same phone/install: both accounts registered the same push token
        // (one token per app install).
        var tokens = await _dbContext.DeviceTokens.AsNoTracking()
            .Where(t => t.UserId == r.ReferredUserId || t.UserId == r.ReferrerUserId)
            .Select(t => new { t.UserId, t.Token })
            .ToListAsync();
        var friendTokens = tokens.Where(t => t.UserId == r.ReferredUserId).Select(t => t.Token).ToHashSet();
        if (!string.IsNullOrWhiteSpace(r.ReferredUser?.FcmToken)) friendTokens.Add(r.ReferredUser.FcmToken.Trim());
        var referrerTokens = tokens.Where(t => t.UserId == r.ReferrerUserId).Select(t => t.Token).ToHashSet();
        if (!string.IsNullOrWhiteSpace(r.ReferrerUser?.FcmToken)) referrerTokens.Add(r.ReferrerUser.FcmToken.Trim());
        if (friendTokens.Overlaps(referrerTokens))
            flags.Add(new("same_device", "Signed in on the same phone as the person who referred them"));

        return flags;
    }

    private static string StatusWord(ReferralStatus s) => s switch
    {
        ReferralStatus.Completed => "already rewarded",
        ReferralStatus.Rejected => "already rejected",
        ReferralStatus.Pending => "still waiting for the first delivery",
        ReferralStatus.Expired => "expired",
        _ => s.ToString(),
    };

    /// <summary>
    /// Pays both sides once: claims the referral atomically
    /// (<paramref name="from"/> -> Completed in one UPDATE) so two deliveries or
    /// two admins at the same time can't both pay it. False if someone else
    /// claimed it first.
    /// </summary>
    private async Task<bool> PayAsync(Referral referral, ReferralStatus from, Guid? checkedBy)
    {
        var referredUserId = referral.ReferredUserId;
        var configs = await _dbContext.AppConfigs
            .Where(c => c.Key == "referral_bonus_coins" || c.Key == "coins_per_rupee")
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        var rewardCoins = configs.TryGetValue("referral_bonus_coins", out var rc) && int.TryParse(rc, out var parsed)
            ? Math.Max(parsed, 0) : 500;
        var coinsPerRupee = configs.TryGetValue("coins_per_rupee", out var cpr) && int.TryParse(cpr, out var c) && c > 0
            ? c : 10;

        var now = DateTime.UtcNow;
        var claimed = await _dbContext.Referrals
            .Where(r => r.Id == referral.Id && r.Status == from)
            .ExecuteUpdateAsync(u => u
                .SetProperty(r => r.Status, ReferralStatus.Completed)
                .SetProperty(r => r.CoinsEarned, rewardCoins)
                .SetProperty(r => r.CheckedAt, checkedBy == null ? (DateTime?)null : now)
                .SetProperty(r => r.CheckedByUserId, checkedBy)
                .SetProperty(r => r.UpdatedAt, now));
        if (claimed == 0) return false;
        // Keep the tracked copy in step with the row so SaveChanges below doesn't
        // write the old status back.
        _dbContext.Entry(referral).State = EntityState.Detached;

        var referrer = await _userRepo.GetByIdAsync(referral.ReferrerUserId);
        var referred = await _userRepo.GetByIdAsync(referredUserId);
        if (rewardCoins == 0) return true;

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
            // Coins didn't land: put the referral back where it was so it can be
            // retried (next delivery, or the admin approves again) instead of
            // silently losing the reward.
            await _dbContext.Referrals
                .Where(r => r.Id == referral.Id)
                .ExecuteUpdateAsync(u => u
                    .SetProperty(r => r.Status, from)
                    .SetProperty(r => r.CoinsEarned, 0)
                    .SetProperty(r => r.CheckedAt, (DateTime?)null)
                    .SetProperty(r => r.CheckedByUserId, (Guid?)null));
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
        return true;
    }

    private static string? FirstName(string? name)
    {
        var first = name?.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return string.IsNullOrEmpty(first) ? null : first;
    }
}
