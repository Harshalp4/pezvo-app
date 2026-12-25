namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.Rewards;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

/// <summary>
/// Refer &amp; earn in rupees (Pezvo Cash). The person who shares the code gets
/// referral_reward_rupees (friend: referral_friend_reward_rupees, default 0).
/// The reward is ON HOLD from the moment the friend joins with the code, and
/// becomes payable when the friend has a non-test, non-cancelled order whose
/// bill after discounts (before Pezvo Cash) is at least
/// referral_min_order_rupees — when that order is delivered, or when it is
/// placed (referral_credit_on). With referral_requires_review it then waits for
/// an admin check before it is credited.
/// </summary>
public class ReferralService : IReferralService
{
    // Status values the customer app shows for each friend.
    public const string StatusJoinedNoOrder = "joined_no_order";
    public const string StatusOrderedBelowMin = "ordered_below_min";
    public const string StatusOrderInProgress = "order_in_progress";
    public const string StatusWaitingCheck = "waiting_check";
    public const string StatusCredited = "credited";
    public const string StatusRejected = "rejected";

    private readonly IRepository<User> _userRepo;
    private readonly IRepository<Referral> _referralRepo;
    private readonly IRepository<CoinsLedger> _coinsRepo;
    private readonly Infrastructure.Data.AppDbContext _dbContext;
    private readonly INotificationService _notifications;
    private readonly IWalletService _wallet;
    private readonly ILogger<ReferralService> _logger;

    public ReferralService(
        IRepository<User> userRepo,
        IRepository<Referral> referralRepo,
        IRepository<CoinsLedger> coinsRepo,
        Infrastructure.Data.AppDbContext dbContext,
        INotificationService notifications,
        IWalletService wallet,
        ILogger<ReferralService> logger)
    {
        _userRepo = userRepo;
        _referralRepo = referralRepo;
        _coinsRepo = coinsRepo;
        _dbContext = dbContext;
        _notifications = notifications;
        _wallet = wallet;
        _logger = logger;
    }

    /// <summary>The bill that counts for the minimum: after every discount, before Pezvo Cash.</summary>
    public static decimal QualifyingAmount(Order o) => o.TotalAmount + o.WalletDiscount;

    private static string Rs(decimal v) => "\u20B9" + v.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);

    public async Task<Result<ReferralStatsDto>> GetReferralStatsAsync(Guid userId)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<ReferralStatsDto>.NotFound("User not found");

        var list = await _dbContext.Referrals.AsNoTracking().Where(r => r.ReferrerUserId == userId).ToListAsync();
        var rules = await RewardConfig.LoadAsync(_dbContext);
        return Result<ReferralStatsDto>.Success(new ReferralStatsDto(
            user.ReferralCode,
            list.Count,
            list.Count(r => r.Status == ReferralStatus.Completed),
            list.Sum(r => r.CoinsEarned),
            TotalEarnedRupees: list.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.RewardRupees),
            OnHoldRupees: list.Where(IsOnHold).Sum(r => r.RewardRupees),
            RewardRupees: rules.ReferralRewardRupees,
            FriendRewardRupees: rules.ReferralFriendRewardRupees,
            MinOrderRupees: rules.ReferralMinOrderRupees,
            CreditOn: rules.ReferralCreditOn));
    }

    private static bool IsOnHold(Referral r) =>
        r.Status is ReferralStatus.Pending or ReferralStatus.AwaitingCheck;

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

        // The amounts are fixed now, so what the referrer sees on hold is what
        // they get even if the admin changes the setting later.
        var rules = await RewardConfig.LoadAsync(_dbContext);
        await _referralRepo.AddAsync(new Referral
        {
            Id = Guid.NewGuid(),
            ReferrerUserId = referrer.Id,
            ReferredUserId = userId,
            ReferralCode = referralCode,
            Status = ReferralStatus.Pending,
            RewardRupees = rules.ReferralRewardRupees,
            FriendRewardRupees = rules.ReferralFriendRewardRupees,
        });
        await _referralRepo.SaveChangesAsync();

        if (rules.ReferralRewardRupees > 0)
        {
            var friend = await _dbContext.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.Name).FirstOrDefaultAsync();
            await SafeNotifyAsync(referrer.Id, "Your friend joined Pezvo",
                $"{FirstName(friend) ?? "Your friend"} joined with your code. {Rs(rules.ReferralRewardRupees)} is on hold for you " +
                $"and comes to your Pezvo Cash after their first order of {Rs(rules.ReferralMinOrderRupees)} or more" +
                (rules.CreditOnPlaced ? "." : " is delivered."));
        }
        return Result<bool>.Success(true);
    }

    public async Task<Result<List<ReferralHistoryDto>>> GetReferralHistoryAsync(Guid userId)
    {
        var friends = await BuildFriendsAsync(userId);
        var referrals = await _dbContext.Referrals.AsNoTracking()
            .Where(r => r.ReferrerUserId == userId)
            .Include(r => r.ReferredUser)
            .OrderByDescending(r => r.CreatedAt)
            .ToListAsync();
        var byId = friends.ToDictionary(f => f.Id);

        var history = referrals.Select(r =>
        {
            var f = byId[r.Id];
            return new ReferralHistoryDto(
                r.Id, r.ReferredUser.Name, r.Status.ToString(),
                r.CoinsEarned, r.CreatedAt,
                r.Status == ReferralStatus.Rejected ? r.RejectionReason : null,
                RewardStatus: f.Status, RewardRupees: f.RewardRupees,
                OrderAmount: f.OrderAmount, CreditedAt: f.CreditedAt);
        }).ToList();

        return Result<List<ReferralHistoryDto>>.Success(history);
    }

    public async Task<Result<ReferralFriendsDto>> GetFriendsAsync(Guid userId)
    {
        var user = await _dbContext.Users.AsNoTracking().FirstOrDefaultAsync(u => u.Id == userId);
        if (user == null) return Result<ReferralFriendsDto>.NotFound("User not found");
        var rules = await RewardConfig.LoadAsync(_dbContext);
        var friends = await BuildFriendsAsync(userId);
        return Result<ReferralFriendsDto>.Success(new ReferralFriendsDto(
            user.ReferralCode,
            rules.ReferralRewardRupees,
            rules.ReferralFriendRewardRupees,
            rules.ReferralMinOrderRupees,
            rules.ReferralCreditOn,
            friends.Where(f => f.Status == StatusCredited).Sum(f => f.RewardRupees),
            friends.Where(f => f.Status is not StatusCredited and not StatusRejected).Sum(f => f.RewardRupees),
            friends));
    }

    /// <summary>Every friend of the referrer with the live status of their reward.</summary>
    private async Task<List<ReferralFriendDto>> BuildFriendsAsync(Guid referrerId)
    {
        var rules = await RewardConfig.LoadAsync(_dbContext);
        var referrals = await _dbContext.Referrals.AsNoTracking()
            .Where(r => r.ReferrerUserId == referrerId)
            .Include(r => r.ReferredUser)
            .OrderByDescending(r => r.CreatedAt)
            .ToListAsync();
        var friendIds = referrals.Select(r => r.ReferredUserId).ToList();
        var orders = await _dbContext.Orders.AsNoTracking()
            .Where(o => friendIds.Contains(o.UserId) && !o.IsTest && o.Status != OrderStatus.Cancelled)
            .Select(o => new { o.UserId, o.Status, o.TotalAmount, o.WalletDiscount, o.IsAwaitingCount })
            .ToListAsync();

        var result = new List<ReferralFriendDto>();
        foreach (var r in referrals)
        {
            var mine = orders.Where(o => o.UserId == r.ReferredUserId && !o.IsAwaitingCount).ToList();
            var best = mine.Count == 0 ? (decimal?)null : mine.Max(o => o.TotalAmount + o.WalletDiscount);
            var anyOrder = orders.Any(o => o.UserId == r.ReferredUserId);
            string status;
            decimal? amount = null;
            string text;
            switch (r.Status)
            {
                case ReferralStatus.Completed:
                    status = StatusCredited;
                    text = $"{Rs(r.RewardRupees)} added to your Pezvo Cash";
                    break;
                case ReferralStatus.Rejected:
                case ReferralStatus.Expired:
                    status = StatusRejected;
                    text = r.Status == ReferralStatus.Expired ? "Expired" : "Not rewarded";
                    break;
                case ReferralStatus.AwaitingCheck:
                    status = StatusWaitingCheck;
                    text = "Order done. We're checking it, then your reward is added.";
                    break;
                default:
                    if (best.HasValue && best.Value >= rules.ReferralMinOrderRupees)
                    {
                        status = StatusOrderInProgress;
                        amount = best;
                        text = "Order placed. Your reward is added after delivery.";
                    }
                    else if (best.HasValue)
                    {
                        status = StatusOrderedBelowMin;
                        amount = best;
                        text = $"Ordered {Rs(best.Value)}. An order of {Rs(rules.ReferralMinOrderRupees)} or more releases your reward.";
                    }
                    else
                    {
                        status = StatusJoinedNoOrder;
                        text = anyOrder ? "Order placed, bill not ready yet." : "No order placed yet by your friend.";
                    }
                    break;
            }
            result.Add(new ReferralFriendDto(
                r.Id, FirstName(r.ReferredUser?.Name) ?? "Friend", r.CreatedAt, status, text,
                r.RewardRupees, amount, r.CreditedAt ?? (r.Status == ReferralStatus.Completed ? r.UpdatedAt : null),
                r.Status is ReferralStatus.Rejected or ReferralStatus.Expired ? r.RejectionReason ?? (r.Status == ReferralStatus.Expired ? "Expired" : null) : null));
        }
        return result;
    }

    /// <summary>
    /// A friend's order was delivered (orderId given) — kept for the delivery
    /// hook and older callers. Without an order id the friend's best order is used.
    /// </summary>
    public async Task RewardReferralAsync(Guid referredUserId, Guid? orderId = null)
    {
        if (orderId is Guid id) { await OnFriendOrderAsync(referredUserId, id); return; }

        var rules = await RewardConfig.LoadAsync(_dbContext);
        var best = await _dbContext.Orders.AsNoTracking()
            .Where(o => o.UserId == referredUserId && !o.IsTest && o.Status != OrderStatus.Cancelled
                && o.TotalAmount + o.WalletDiscount >= rules.ReferralMinOrderRupees)
            .OrderByDescending(o => o.Status == OrderStatus.Delivered)
            .ThenBy(o => o.CreatedAt)
            .Select(o => (Guid?)o.Id)
            .FirstOrDefaultAsync();
        if (best is Guid b) await OnFriendOrderAsync(referredUserId, b);
    }

    /// <summary>
    /// Re-checks a friend's pending referral after one of their orders was
    /// placed, re-priced, delivered or cancelled. Safe to call any number of times.
    /// </summary>
    public async Task OnFriendOrderAsync(Guid referredUserId, Guid orderId)
    {
        var referral = await _dbContext.Referrals.AsNoTracking().FirstOrDefaultAsync(r =>
            r.ReferredUserId == referredUserId
            && (r.Status == ReferralStatus.Pending || r.Status == ReferralStatus.AwaitingCheck));
        if (referral == null) return;

        var order = await _dbContext.Orders.AsNoTracking().FirstOrDefaultAsync(o => o.Id == orderId && o.UserId == referredUserId);
        if (order == null) return;

        // The order that sent the reward for a check was cancelled: back on hold.
        if (order.Status == OrderStatus.Cancelled || order.IsTest)
        {
            if (referral.Status == ReferralStatus.AwaitingCheck && referral.FirstOrderId == orderId)
            {
                await _dbContext.Referrals
                    .Where(r => r.Id == referral.Id && r.Status == ReferralStatus.AwaitingCheck && r.FirstOrderId == orderId)
                    .ExecuteUpdateAsync(u => u
                        .SetProperty(r => r.Status, ReferralStatus.Pending)
                        .SetProperty(r => r.FirstOrderId, (Guid?)null)
                        .SetProperty(r => r.AwaitingCheckSince, (DateTime?)null)
                        .SetProperty(r => r.UpdatedAt, DateTime.UtcNow));
                _logger.LogInformation("Referral {ReferralId} back on hold: order {OrderNumber} cancelled", referral.Id, order.OrderNumber);
            }
            return;
        }
        if (referral.Status != ReferralStatus.Pending) return;
        if (order.IsAwaitingCount) return; // no bill yet: checked again when counted

        var rules = await RewardConfig.LoadAsync(_dbContext);
        if (QualifyingAmount(order) < rules.ReferralMinOrderRupees) return;

        var payableNow = order.Status == OrderStatus.Delivered || rules.CreditOnPlaced;
        if (!payableNow)
        {
            // Qualifying order placed, credit after delivery: tell the referrer once.
            var now = DateTime.UtcNow;
            var first = await _dbContext.Referrals
                .Where(r => r.Id == referral.Id && r.QualifyingNotifiedAt == null)
                .ExecuteUpdateAsync(u => u.SetProperty(r => r.QualifyingNotifiedAt, now));
            if (first > 0 && referral.RewardRupees > 0)
            {
                var friend = await FriendNameAsync(referredUserId);
                await SafeNotifyAsync(referral.ReferrerUserId, "Your friend placed an order",
                    $"{friend ?? "Your friend"} placed an order. Your {Rs(referral.RewardRupees)} comes to your Pezvo Cash after it is delivered.");
            }
            return;
        }

        if (rules.ReferralRequiresReview)
        {
            var now = DateTime.UtcNow;
            var moved = await _dbContext.Referrals
                .Where(r => r.Id == referral.Id && r.Status == ReferralStatus.Pending)
                .ExecuteUpdateAsync(u => u
                    .SetProperty(r => r.Status, ReferralStatus.AwaitingCheck)
                    .SetProperty(r => r.FirstOrderId, orderId)
                    .SetProperty(r => r.AwaitingCheckSince, now)
                    .SetProperty(r => r.UpdatedAt, now));
            if (moved > 0)
                _logger.LogInformation("Referral {ReferralId} is waiting for an admin check", referral.Id);
            return;
        }

        var tracked = await _dbContext.Referrals.FirstAsync(r => r.Id == referral.Id);
        tracked.FirstOrderId ??= orderId;
        await PayAsync(tracked, ReferralStatus.Pending, checkedBy: null, orderId);
    }

    public async Task<Result<bool>> ApproveReferralAsync(Guid referralId, Guid adminUserId)
    {
        var referral = await _referralRepo.GetByIdAsync(referralId);
        if (referral == null) return Result<bool>.NotFound("Referral not found");
        if (referral.Status != ReferralStatus.AwaitingCheck)
            return Result<bool>.Failure($"This referral is {StatusWord(referral.Status)}, not waiting for a check.");

        var paid = await PayAsync(referral, ReferralStatus.AwaitingCheck, adminUserId, referral.FirstOrderId);
        return paid
            ? Result<bool>.Success(true)
            : Result<bool>.Failure("This referral was already checked by someone else.");
    }

    public async Task<Result<bool>> RejectReferralAsync(Guid referralId, Guid adminUserId, string? reason)
    {
        var why = reason?.Trim();
        if (string.IsNullOrEmpty(why)) return Result<bool>.Failure("Please give a reason. The customer will see it.");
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

        var friend = await FriendNameAsync(referral.ReferredUserId);
        var said = why.TrimEnd('.', ' ');
        _logger.LogInformation("Referral {ReferralId} rejected by {AdminId}", referralId, adminUserId);

        await SafeNotifyAsync(referral.ReferrerUserId, "About your referral reward",
            $"We checked {friend ?? "your friend"}'s referral and couldn't give a reward this time. Reason: {said}. " +
            "If you think this is a mistake, please contact us.");
        if (referral.FriendRewardRupees > 0)
            await SafeNotifyAsync(referral.ReferredUserId, "About your referral bonus",
                $"Thanks for joining Pezvo. We couldn't give the referral bonus this time. Reason: {said}. " +
                "If you think this is a mistake, please contact us.");
        return Result<bool>.Success(true);
    }

    /// <summary>
    /// Reminds referrers whose friend joined referral_reminder_days ago and
    /// hasn't placed an order yet. Once per referral. Returns how many were sent.
    /// </summary>
    public async Task<int> SendRemindersAsync(int max = 100)
    {
        var rules = await RewardConfig.LoadAsync(_dbContext);
        if (rules.ReferralReminderDays <= 0) return 0;
        var cutoff = DateTime.UtcNow.AddDays(-rules.ReferralReminderDays);
        var due = await _dbContext.Referrals.AsNoTracking()
            .Where(r => r.Status == ReferralStatus.Pending && r.ReminderSentAt == null && r.CreatedAt <= cutoff
                && r.RewardRupees > 0
                && !_dbContext.Orders.Any(o => o.UserId == r.ReferredUserId && !o.IsTest && o.Status != OrderStatus.Cancelled))
            .OrderBy(r => r.CreatedAt)
            .Take(max)
            .Select(r => new { r.Id, r.ReferrerUserId, r.ReferredUserId, r.RewardRupees })
            .ToListAsync();
        var sent = 0;
        foreach (var r in due)
        {
            var now = DateTime.UtcNow;
            var claimed = await _dbContext.Referrals.Where(x => x.Id == r.Id && x.ReminderSentAt == null)
                .ExecuteUpdateAsync(u => u.SetProperty(x => x.ReminderSentAt, now));
            if (claimed == 0) continue;
            var friend = await FriendNameAsync(r.ReferredUserId);
            await SafeNotifyAsync(r.ReferrerUserId, $"{Rs(r.RewardRupees)} is waiting for you",
                $"{friend ?? "Your friend"} hasn't placed an order yet. Remind them: your {Rs(r.RewardRupees)} is released " +
                $"after their first order of {Rs(rules.ReferralMinOrderRupees)} or more.");
            sent++;
        }
        return sent;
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
            .Select(o => new { o.Id, o.OrderNumber, o.DeliveredAt, o.TotalAmount, o.WalletDiscount, o.Status })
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
                flags,
                RewardRupees: r.RewardRupees,
                FriendRewardRupees: r.FriendRewardRupees,
                OrderAmount: order == null ? null : order.TotalAmount + order.WalletDiscount,
                OrderStatus: order?.Status.ToString(),
                CreditedAt: r.CreditedAt));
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
        ReferralStatus.Pending => "still waiting for a qualifying order",
        ReferralStatus.Expired => "expired",
        _ => s.ToString(),
    };

    /// <summary>
    /// Credits the reward once: claims the referral atomically
    /// (<paramref name="from"/> -> Completed in one UPDATE) so two deliveries or
    /// two admins at the same time can't both pay it. False if someone else
    /// claimed it first. Referrals from before rewards moved to rupees that
    /// carry no amount get today's referral_reward_rupees.
    /// </summary>
    private async Task<bool> PayAsync(Referral referral, ReferralStatus from, Guid? checkedBy, Guid? orderId)
    {
        var rules = await RewardConfig.LoadAsync(_dbContext);
        var reward = referral.RewardRupees > 0 ? Math.Floor(referral.RewardRupees) : 0m;
        var friendReward = referral.FriendRewardRupees > 0 ? Math.Floor(referral.FriendRewardRupees) : 0m;

        var now = DateTime.UtcNow;
        var claimed = await _dbContext.Referrals
            .Where(r => r.Id == referral.Id && r.Status == from)
            .ExecuteUpdateAsync(u => u
                .SetProperty(r => r.Status, ReferralStatus.Completed)
                .SetProperty(r => r.RewardRupees, reward)
                .SetProperty(r => r.FriendRewardRupees, friendReward)
                .SetProperty(r => r.FirstOrderId, referral.FirstOrderId ?? orderId)
                .SetProperty(r => r.CreditedAt, now)
                .SetProperty(r => r.CheckedAt, checkedBy == null ? (DateTime?)null : now)
                .SetProperty(r => r.CheckedByUserId, checkedBy)
                .SetProperty(r => r.UpdatedAt, now));
        if (claimed == 0) return false;
        // Keep the tracked copy in step with the row so SaveChanges below doesn't
        // write the old status back.
        _dbContext.Entry(referral).State = EntityState.Detached;

        var friendName = await FriendNameAsync(referral.ReferredUserId);
        try
        {
            if (reward > 0)
                await _wallet.AddTransactionAsync(referral.ReferrerUserId, reward, WalletTxnType.Referral,
                    $"Referral reward · {friendName ?? "your friend"}'s first order", orderId);
            if (friendReward > 0)
                await _wallet.AddTransactionAsync(referral.ReferredUserId, friendReward, WalletTxnType.Referral,
                    "Referral welcome bonus", orderId);
            await _dbContext.SaveChangesAsync();
        }
        catch
        {
            // Money didn't land: put the referral back where it was so it can be
            // retried (next order event, or the admin approves again).
            await _dbContext.Referrals
                .Where(r => r.Id == referral.Id)
                .ExecuteUpdateAsync(u => u
                    .SetProperty(r => r.Status, from)
                    .SetProperty(r => r.CreditedAt, (DateTime?)null)
                    .SetProperty(r => r.CheckedAt, (DateTime?)null)
                    .SetProperty(r => r.CheckedByUserId, (Guid?)null));
            throw;
        }

        _logger.LogInformation("Referral reward ₹{Reward} credited to {ReferrerId} (friend {ReferredId})",
            reward, referral.ReferrerUserId, referral.ReferredUserId);

        if (reward > 0)
            await SafeNotifyAsync(referral.ReferrerUserId, "Referral reward added",
                $"{friendName ?? "Your friend"}'s order is done. {Rs(reward)} added to your Pezvo Cash.");
        if (friendReward > 0)
            await SafeNotifyAsync(referral.ReferredUserId, "Referral bonus added",
                $"Thanks for joining with a friend's code. {Rs(friendReward)} added to your Pezvo Cash.");
        return true;
    }

    private async Task<string?> FriendNameAsync(Guid userId) =>
        FirstName(await _dbContext.Users.AsNoTracking().Where(u => u.Id == userId).Select(u => u.Name).FirstOrDefaultAsync());

    /// <summary>A notification failure never fails the referral step that sent it.</summary>
    private async Task SafeNotifyAsync(Guid userId, string title, string body)
    {
        try { await _notifications.SendNotificationAsync(userId, title, body, NotificationType.Referral); }
        catch (Exception ex) { _logger.LogWarning(ex, "Referral notification to {UserId} failed", userId); }
    }

    private static string? FirstName(string? name)
    {
        var first = name?.Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return string.IsNullOrEmpty(first) ? null : first;
    }
}
