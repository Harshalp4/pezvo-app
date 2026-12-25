namespace Pezvo.API.Application.Services.Marketing;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Marketing;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Tracked links (/go/{slug}), install + "how did you hear" signals, final
/// attribution and the admin Marketing → Sources report.
/// </summary>
public class MarketingService
{
    public const string AppleProviderTokenKey = "apple_provider_token";
    public const string HeardFromOptionsKey = "heard_from_options";
    public static readonly TimeSpan LikelyWindow = TimeSpan.FromHours(48);
    private static readonly TimeSpan Ist = TimeSpan.FromHours(5.5);

    private readonly AppDbContext _db;
    private readonly string _ipSecret;

    public MarketingService(AppDbContext db, string ipSecret)
    {
        _db = db;
        _ipSecret = string.IsNullOrWhiteSpace(ipSecret) ? "pezvo-marketing" : ipSecret;
    }

    public static string TrackedLink(string slug) => $"{MarketingLinks.Website}/go/{slug}";

    // ── /go/{slug} ──────────────────────────────────────────────────────────

    /// <summary>Records the click (people only, deduped for 30s) and returns where to send them.</summary>
    public async Task<string> ResolveGoAsync(string? slug, string? userAgent, string? ip, DateTime nowUtc)
    {
        var key = (slug ?? string.Empty).Trim().ToLowerInvariant();
        MarketingChannel? channel = null;
        if (MarketingLinks.IsValidSlug(key))
            channel = await _db.MarketingChannels.AsNoTracking().FirstOrDefaultAsync(c => c.Slug == key && c.IsActive);
        if (channel == null) return MarketingLinks.Website;

        var platform = MarketingLinks.Platform(userAgent);
        if (!MarketingLinks.IsBot(userAgent) && !string.IsNullOrWhiteSpace(ip))
        {
            var hash = MarketingLinks.HashIp(ip, nowUtc, _ipSecret);
            // Same person again within 30s = one click; >20 a minute from one
            // network is a script, not a poster.
            var minuteAgo = nowUtc.AddSeconds(-60);
            var recent = await _db.MarketingClicks.AsNoTracking()
                .Where(c => c.IpHash == hash && c.At >= minuteAgo)
                .Select(c => new { c.ChannelId, c.At }).ToListAsync();
            var dup = recent.Count >= 20 || recent.Any(c => c.ChannelId == channel.Id && c.At >= nowUtc.AddSeconds(-30));
            if (!dup)
            {
                _db.MarketingClicks.Add(new MarketingClick
                {
                    Id = Guid.NewGuid(), ChannelId = channel.Id, At = nowUtc, Platform = platform, IpHash = hash,
                });
                await _db.SaveChangesAsync();
            }
        }

        string? pt = null;
        if (platform == "ios")
            pt = await _db.AppConfigs.AsNoTracking()
                .Where(c => c.Key == AppleProviderTokenKey && c.IsActive).Select(c => c.Value).FirstOrDefaultAsync();
        return MarketingLinks.RedirectUrl(channel.Slug, channel.Type, platform, pt);
    }

    // ── Customer signals ────────────────────────────────────────────────────

    /// <summary>
    /// Install signals reported once by the app after sign-in. Android: exact
    /// Play referrer. iOS (no referrer): a tracked-link click from an iPhone on
    /// the same network in the last 48h counts as a "likely" match.
    /// </summary>
    public async Task<InstallAttributionResultDto?> RecordInstallAsync(Guid userId, InstallAttributionRequest req, string? ip, DateTime nowUtc)
    {
        var user = await _db.Users.FirstOrDefaultAsync(u => u.Id == userId && !u.IsDeleted);
        if (user == null) return null;

        if (user.InstallAt == null)
        {
            var platform = (req.Platform ?? string.Empty).Trim().ToLowerInvariant() is "ios" ? "ios" : "android";
            var raw = MarketingLinks.Truncate(req.InstallReferrer?.Trim(), 500);
            var parsed = MarketingLinks.ParseReferrer(raw);
            var source = MarketingLinks.CleanUtm(req.UtmSource) ?? parsed.Source;
            var campaign = MarketingLinks.CleanUtm(req.UtmCampaign) ?? parsed.Campaign;
            var medium = MarketingLinks.CleanUtm(req.UtmMedium) ?? parsed.Medium;

            user.InstallAt = nowUtc;
            user.InstallReferrerRaw = raw;
            user.InstallUtmSource = source;
            user.InstallUtmCampaign = campaign;
            user.InstallUtmMedium = medium;

            if (campaign != null && source != "referral")
            {
                var slug = campaign.ToLowerInvariant();
                var channelId = await _db.MarketingChannels.Where(c => c.Slug == slug).Select(c => (Guid?)c.Id).FirstOrDefaultAsync();
                if (channelId != null) { user.InstallChannelId = channelId; user.InstallMatch = "referrer"; }
            }
            else if (platform == "ios" && campaign == null && !string.IsNullOrWhiteSpace(ip)
                     && user.CreatedAt >= nowUtc.AddDays(-7))
            {
                var hashes = MarketingLinks.HashesForWindow(ip, nowUtc, LikelyWindow, _ipSecret);
                var since = nowUtc - LikelyWindow;
                var click = await _db.MarketingClicks.AsNoTracking()
                    .Where(c => c.Platform == "ios" && c.At >= since && c.At <= nowUtc && hashes.Contains(c.IpHash))
                    .OrderByDescending(c => c.At)
                    .FirstOrDefaultAsync();
                if (click != null) { user.InstallChannelId = click.ChannelId; user.InstallMatch = "likely"; }
            }
            await _db.SaveChangesAsync();
        }

        var decision = await RecomputeAsync(user.Id);
        var chSlug = user.InstallChannelId == null ? null
            : await _db.MarketingChannels.Where(c => c.Id == user.InstallChannelId).Select(c => c.Slug).FirstOrDefaultAsync();
        return new InstallAttributionResultDto(user.InstallMatch, chSlug, decision?.Method ?? AcquisitionAttributionPolicy.Unknown);
    }

    public async Task<List<string>> HeardFromOptionsAsync()
    {
        var raw = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == HeardFromOptionsKey && c.IsActive).Select(c => c.Value).FirstOrDefaultAsync();
        var list = (raw ?? string.Empty)
            .Split(new[] { '\n', '|' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(s => s.Length is > 0 and <= 60)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(15)
            .ToList();
        return list.Count > 0 ? list : MarketingLinks.DefaultHeardFromOptions.ToList();
    }

    public async Task<HeardFromOptionsDto?> GetHeardFromAsync(Guid userId)
    {
        var me = await _db.Users.AsNoTracking().Where(u => u.Id == userId)
            .Select(u => new { u.HeardFromAskedAt, u.HeardFrom }).FirstOrDefaultAsync();
        if (me == null) return null;
        var asked = me.HeardFromAskedAt ?? (me.HeardFrom != null ? DateTime.UtcNow : null);
        var people = await _db.MarketingChannels.AsNoTracking()
            .Where(c => c.IsActive && c.Type == "Salesperson")
            .OrderBy(c => c.SalespersonName ?? c.Name)
            .Select(c => new SalespersonOptionDto(c.Id, c.SalespersonName ?? c.Name))
            .ToListAsync();
        return new HeardFromOptionsDto(await HeardFromOptionsAsync(), people, asked != null);
    }

    /// <summary>Saves the one-tap answer (or a skip). Returns an error message, or null on success.</summary>
    public async Task<string?> SaveHeardFromAsync(Guid userId, HeardFromRequest req, DateTime nowUtc)
    {
        var user = await _db.Users.FirstOrDefaultAsync(u => u.Id == userId && !u.IsDeleted);
        if (user == null) return "User not found";
        if (user.HeardFrom != null) return null; // answered already: keep the first answer

        if (req.Skipped || string.IsNullOrWhiteSpace(req.Answer))
        {
            user.HeardFromAskedAt ??= nowUtc;
            await _db.SaveChangesAsync();
            return null;
        }

        var answer = req.Answer.Trim();
        if (answer.Length > 60) return "Answer is too long";
        var options = await HeardFromOptionsAsync();
        var known = options.FirstOrDefault(o => string.Equals(o, answer, StringComparison.OrdinalIgnoreCase));
        answer = known ?? answer;

        Guid? channelId = null;
        if (req.ChannelId is Guid cid)
        {
            var ok = await _db.MarketingChannels.AnyAsync(c => c.Id == cid && c.IsActive && c.Type == "Salesperson");
            if (!ok) return "Unknown salesperson";
            channelId = cid;
        }

        var detail = MarketingLinks.Truncate(req.Detail?.Trim(), 100);
        user.HeardFrom = answer;
        user.HeardFromDetail = string.IsNullOrWhiteSpace(detail) ? null : detail;
        user.HeardFromChannelId = channelId;
        user.HeardFromAskedAt = nowUtc;
        await _db.SaveChangesAsync();
        await RecomputeAsync(userId);
        return null;
    }

    // ── Attribution ─────────────────────────────────────────────────────────

    /// <summary>Re-runs the priority rule for one customer and stores the result.</summary>
    public async Task<AcquisitionAttributionPolicy.Decision?> RecomputeAsync(Guid userId)
    {
        var user = await _db.Users.FirstOrDefaultAsync(u => u.Id == userId);
        if (user == null) return null;
        var decisions = await DecideAsync(new List<User> { user });
        var d = decisions[user.Id];
        if (user.AttributedChannelId != d.ChannelId || user.AttributionMethod != d.Method)
        {
            user.AttributedChannelId = d.ChannelId;
            user.AttributionMethod = d.Method;
            await _db.SaveChangesAsync();
        }
        return d;
    }

    /// <summary>Signals for many customers at once (a few queries, no N+1).</summary>
    private async Task<Dictionary<Guid, AcquisitionAttributionPolicy.Decision>> DecideAsync(List<User> users)
    {
        var ids = users.Select(u => u.Id).ToList();
        var promoChannel = await _db.PromoCodes.AsNoTracking()
            .Where(p => p.MarketingChannelId != null)
            .ToDictionaryAsync(p => p.Code, p => p.MarketingChannelId!.Value);
        var referred = (await _db.Referrals.AsNoTracking()
            .Where(r => ids.Contains(r.ReferredUserId)).Select(r => r.ReferredUserId).ToListAsync()).ToHashSet();
        var orderInstall = await OrderInstallChannelsAsync(ids);

        var result = new Dictionary<Guid, AcquisitionAttributionPolicy.Decision>();
        foreach (var u in users)
        {
            Guid? promoCh = u.AcquisitionSourceCode != null && promoChannel.TryGetValue(u.AcquisitionSourceCode, out var pc) ? pc : null;
            var installCh = u.InstallChannelId;
            var match = u.InstallMatch;
            if (installCh == null && orderInstall.TryGetValue(u.Id, out var oc)) { installCh = oc; match = "referrer"; }
            result[u.Id] = AcquisitionAttributionPolicy.Decide(new AcquisitionAttributionPolicy.Signals(
                PromoChannelId: promoCh,
                IsReferral: referred.Contains(u.Id),
                InstallChannelId: installCh,
                InstallMatch: match,
                HeardFromChannelId: u.HeardFromChannelId,
                HeardFrom: u.HeardFrom,
                CurrentChannelId: u.AttributedChannelId,
                CurrentMethod: u.AttributionMethod));
        }
        return result;
    }

    /// <summary>
    /// Older app builds already send the Play install campaign with each order
    /// (Order.CampaignUtm). A pezvo_go campaign there is the same exact signal.
    /// </summary>
    private async Task<Dictionary<Guid, Guid>> OrderInstallChannelsAsync(List<Guid> userIds)
    {
        var rows = await _db.Orders.AsNoTracking()
            .Where(o => userIds.Contains(o.UserId) && o.CampaignUtm != null && o.CampaignUtm.Contains(MarketingLinks.GoSource))
            .OrderBy(o => o.CreatedAt)
            .Select(o => new { o.UserId, o.CampaignUtm })
            .ToListAsync();
        if (rows.Count == 0) return new();
        var slugs = await SlugMapAsync();
        var map = new Dictionary<Guid, Guid>();
        foreach (var r in rows)
        {
            if (map.ContainsKey(r.UserId)) continue;
            var (src, campaign, _) = MarketingLinks.ParseReferrer(r.CampaignUtm);
            if (src == MarketingLinks.GoSource && campaign != null && slugs.TryGetValue(campaign.ToLowerInvariant(), out var ch))
                map[r.UserId] = ch;
        }
        return map;
    }

    private async Task<Dictionary<string, Guid>> SlugMapAsync() =>
        await _db.MarketingChannels.AsNoTracking().ToDictionaryAsync(c => c.Slug, c => c.Id);

    public async Task<CustomerAttributionDto?> GetCustomerAttributionAsync(Guid userId)
    {
        var user = await _db.Users.AsNoTracking().FirstOrDefaultAsync(u => u.Id == userId);
        if (user == null) return null;
        var d = (await DecideAsync(new List<User> { user }))[user.Id];
        var channelIds = new[] { d.ChannelId, user.HeardFromChannelId }.Where(x => x != null).Select(x => x!.Value).ToList();
        var channels = await _db.MarketingChannels.AsNoTracking().Where(c => channelIds.Contains(c.Id)).ToDictionaryAsync(c => c.Id);
        var ch = d.ChannelId != null && channels.TryGetValue(d.ChannelId.Value, out var c1) ? c1 : null;
        var hf = user.HeardFromChannelId != null && channels.TryGetValue(user.HeardFromChannelId.Value, out var c2) ? c2 : null;
        return new CustomerAttributionDto(
            ch?.Id, ch?.Name, ch?.Type, d.Method, AcquisitionAttributionPolicy.Label(d.Method),
            user.HeardFrom, user.HeardFromDetail, hf == null ? null : (hf.SalespersonName ?? hf.Name),
            user.InstallUtmSource, user.InstallUtmCampaign, user.InstallUtmMedium, user.InstallMatch, user.InstallAt,
            user.AcquisitionSourceCode, user.AcquisitionSourceName);
    }

    // ── Report ──────────────────────────────────────────────────────────────

    public static DateTime IstDayStartUtc(DateOnly day) =>
        DateTime.SpecifyKind(day.ToDateTime(TimeOnly.MinValue) - Ist, DateTimeKind.Utc);

    public static DateOnly IstToday(DateTime nowUtc) => DateOnly.FromDateTime(nowUtc + Ist);

    /// <summary>Spend of one month row that falls inside [from, to] (inclusive days), prorated by day.</summary>
    public static decimal ProratedSpend(DateOnly month, decimal amount, DateOnly from, DateOnly to)
    {
        var first = new DateOnly(month.Year, month.Month, 1);
        var last = first.AddMonths(1).AddDays(-1);
        var start = first > from ? first : from;
        var end = last < to ? last : to;
        if (end < start) return 0m;
        var days = end.DayNumber - start.DayNumber + 1;
        var inMonth = last.DayNumber - first.DayNumber + 1;
        return Math.Round(amount * days / inMonth, 2);
    }

    private sealed class Acc
    {
        public string Key = "";
        public string Label = "";
        public Guid? ChannelId;
        public string Type = "";
        public bool IsActive = true;
        public int Clicks, Installs, Signups, FirstOrders, Repeat;
        public decimal Revenue, Discount, Spend;

        public void Add(Acc o)
        {
            Clicks += o.Clicks; Installs += o.Installs; Signups += o.Signups; FirstOrders += o.FirstOrders;
            Repeat += o.Repeat; Revenue += o.Revenue; Discount += o.Discount; Spend += o.Spend;
        }

        public SourceRowDto ToDto() => new(
            Key, Label, ChannelId, Type, IsActive, Clicks, Installs, Signups, FirstOrders, Repeat,
            Revenue, Discount, Spend,
            FirstOrders > 0 && Spend > 0 ? Math.Round(Spend / FirstOrders, 2) : null,
            FirstOrders > 0 ? Math.Round(Revenue / FirstOrders, 2) : null,
            FirstOrders > 0 ? Math.Round(100.0 * Repeat / FirstOrders, 1) : null);
    }

    /// <summary>
    /// Cohort = customers who signed up between <paramref name="from"/> and
    /// <paramref name="to"/> (IST days, inclusive). Their orders count up to now.
    /// Clicks, installs and spend are the activity inside the range.
    /// </summary>
    public async Task<SourcesReportDto> GetSourcesReportAsync(DateOnly from, DateOnly to, DateTime nowUtc, bool showFullPhone = false)
    {
        if (to < from) (from, to) = (to, from);
        var fromUtc = IstDayStartUtc(from);
        var toUtc = IstDayStartUtc(to.AddDays(1));

        var channels = await _db.MarketingChannels.AsNoTracking().OrderBy(c => c.Name).ToListAsync();
        var bySlug = channels.ToDictionary(c => c.Slug, c => c.Id);

        // Cohort: real customers who joined in range. Customers created by the
        // historical-order import are pre-app customers, not acquisitions.
        var users = await _db.Users.AsNoTracking()
            .Where(u => u.Role == UserRole.Customer && !u.IsDeleted && !u.IsTestCustomer && u.CreatedAt >= fromUtc && u.CreatedAt < toUtc)
            .Where(u => !_db.Orders.Any(o => o.UserId == u.Id && o.Source == "import"))
            .ToListAsync();
        var decisions = await DecideAsync(users);
        var ids = users.Select(u => u.Id).ToList();

        var orders = await _db.Orders.AsNoTracking()
            .Where(o => ids.Contains(o.UserId) && o.Status != OrderStatus.Cancelled && !o.IsTest && o.CreatedAt <= nowUtc)
            .Select(o => new
            {
                o.UserId, o.Status, o.PaymentStatus, o.TotalAmount,
                Discount = o.CouponDiscount + o.StudentDiscount + o.CoinDiscount + o.WalletDiscount + o.AdminDiscount,
            })
            .ToListAsync();
        var perUser = orders.GroupBy(o => o.UserId).ToDictionary(g => g.Key, g =>
        {
            var counted = g.Where(o => o.Status == OrderStatus.Delivered || o.PaymentStatus == PaymentStatus.Captured).ToList();
            return (Count: g.Count(), Revenue: counted.Sum(o => o.TotalAmount), Discount: counted.Sum(o => o.Discount));
        });

        var rows = new Dictionary<string, Acc>();
        foreach (var c in channels)
            rows[c.Id.ToString()] = new Acc { Key = c.Id.ToString(), Label = c.Name, ChannelId = c.Id, Type = c.Type, IsActive = c.IsActive };

        Acc Row(string key, string label, string type) =>
            rows.TryGetValue(key, out var a) ? a : rows[key] = new Acc { Key = key, Label = label, Type = type };

        string RowKey(User u, AcquisitionAttributionPolicy.Decision d) =>
            d.ChannelId != null && rows.ContainsKey(d.ChannelId.Value.ToString()) ? d.ChannelId.Value.ToString()
            : d.Method == AcquisitionAttributionPolicy.Referral ? Row("referral", "Referral (Refer & Earn)", "Referral").Key
            : d.Method == AcquisitionAttributionPolicy.SelfReported && u.HeardFrom != null
                ? Row("self:" + u.HeardFrom, "Self-reported: " + u.HeardFrom, "Self-reported").Key
            : Row("unknown", "Unknown", "Unknown").Key;

        var userRow = new Dictionary<Guid, string>();
        foreach (var u in users)
        {
            var key = RowKey(u, decisions[u.Id]);
            userRow[u.Id] = key;
            var acc = rows[key];
            acc.Signups++;
            if (perUser.TryGetValue(u.Id, out var s))
            {
                if (s.Count >= 1) acc.FirstOrders++;
                if (s.Count >= 2) acc.Repeat++;
                acc.Revenue += s.Revenue;
                acc.Discount += s.Discount;
            }
        }

        // Clicks / QR scans in range.
        var clicks = await _db.MarketingClicks.AsNoTracking()
            .Where(c => c.At >= fromUtc && c.At < toUtc)
            .GroupBy(c => c.ChannelId).Select(g => new { g.Key, Count = g.Count() }).ToListAsync();
        foreach (var c in clicks)
            if (rows.TryGetValue(c.Key.ToString(), out var a)) a.Clicks += c.Count;

        // Android installs that came through a tracked link (first app open, before sign-up).
        var installs = await _db.AppInstallations.AsNoTracking()
            .Where(i => i.FirstObservedAt >= fromUtc && i.FirstObservedAt < toUtc
                && i.CampaignUtm != null && i.CampaignUtm.Contains(MarketingLinks.GoSource))
            .Select(i => i.CampaignUtm).ToListAsync();
        foreach (var utm in installs)
        {
            var (src, campaign, _) = MarketingLinks.ParseReferrer(utm);
            if (src == MarketingLinks.GoSource && campaign != null && bySlug.TryGetValue(campaign.ToLowerInvariant(), out var cid))
                rows[cid.ToString()].Installs++;
        }

        // Spend overlapping the range, prorated by day.
        var firstMonth = new DateOnly(from.Year, from.Month, 1);
        var spends = await _db.MarketingSpends.AsNoTracking()
            .Where(s => s.Month >= firstMonth && s.Month <= to).ToListAsync();
        foreach (var s in spends)
            if (rows.TryGetValue(s.ChannelId.ToString(), out var a)) a.Spend += ProratedSpend(s.Month, s.Amount, from, to);

        // Keep inactive channels only when they have something to show.
        var list = rows.Values
            .Where(r => r.IsActive || r.ChannelId == null || r.Signups + r.Clicks + r.Installs > 0 || r.Spend > 0)
            .ToList();
        var ordered = list
            .OrderBy(r => r.ChannelId == null ? 1 : 0)
            .ThenByDescending(r => r.FirstOrders).ThenByDescending(r => r.Signups).ThenBy(r => r.Label)
            .Select(r => r.ToDto()).ToList();

        var byType = list.GroupBy(r => r.Type).Select(g =>
        {
            var t = new Acc { Key = "type:" + g.Key, Label = g.Key, Type = g.Key };
            foreach (var r in g) t.Add(r);
            return t;
        }).OrderByDescending(r => r.FirstOrders).ThenByDescending(r => r.Signups).ThenBy(r => r.Label)
          .Select(r => r.ToDto()).ToList();

        var totals = new Acc { Key = "total", Label = "Total", Type = "" };
        foreach (var r in list) totals.Add(r);

        // Weekly new customers by channel type (≤6 types + Other).
        var weekStart = from.AddDays(-(((int)from.DayOfWeek + 6) % 7)); // Monday
        var weeks = new List<DateOnly>();
        for (var w = weekStart; w <= to; w = w.AddDays(7)) weeks.Add(w);
        var typeOf = rows.ToDictionary(kv => kv.Key, kv => kv.Value.Type);
        var signupTypes = users.Select(u => (Type: typeOf[userRow[u.Id]], Day: IstToday(u.CreatedAt))).ToList();
        var topTypes = signupTypes.GroupBy(x => x.Type).OrderByDescending(g => g.Count()).Select(g => g.Key).ToList();
        var keep = topTypes.Count <= 7 ? topTypes : topTypes.Take(6).ToList();
        var series = new List<WeeklySeriesDto>();
        foreach (var t in keep)
            series.Add(new WeeklySeriesDto(t, weeks.Select(w => signupTypes.Count(x => x.Type == t && x.Day >= w && x.Day < w.AddDays(7))).ToList()));
        if (topTypes.Count > keep.Count)
            series.Add(new WeeklySeriesDto("Other", weeks.Select(w =>
                signupTypes.Count(x => !keep.Contains(x.Type) && x.Day >= w && x.Day < w.AddDays(7))).ToList()));

        var salespeople = channels.Where(c => c.Type == "Salesperson")
            .Select(c => rows[c.Id.ToString()])
            .Where(r => r.IsActive || r.Signups + r.Clicks > 0)
            .Select(r => new SalespersonRowDto(r.ChannelId!.Value, r.Label,
                channels.First(c => c.Id == r.ChannelId).SalespersonName, r.IsActive,
                r.Clicks, r.Signups, r.FirstOrders, r.Repeat, r.Revenue))
            .OrderByDescending(s => s.FirstOrders).ThenByDescending(s => s.Signups).ThenBy(s => s.Name)
            .ToList();

        var heard = users.Where(u => u.HeardFrom != null).GroupBy(u => u.HeardFrom!)
            .Select(g => new HeardFromRowDto(g.Key, g.Count(), g.Count(u =>
                decisions[u.Id].Method is not (AcquisitionAttributionPolicy.SelfReported or AcquisitionAttributionPolicy.Unknown))))
            .OrderByDescending(h => h.Count).ThenBy(h => h.Answer).ToList();

        var methods = AcquisitionAttributionPolicy.Methods
            .Select(m => new MethodCountDto(m, AcquisitionAttributionPolicy.Label(m), users.Count(u => decisions[u.Id].Method == m)))
            .ToList();

        return new SourcesReportDto(
            from.ToString("yyyy-MM-dd"), to.ToString("yyyy-MM-dd"), channels.Count > 0,
            ordered, byType, totals.ToDto(),
            new WeeklyChartDto(weeks.Select(w => w.ToString("yyyy-MM-dd")).ToList(), series),
            salespeople, heard, methods,
            await GetReferralInsightsAsync(from, to, nowUtc, showFullPhone));
    }

    /// <summary>
    /// Refer &amp; Earn for the Sources page: referrals created between
    /// <paramref name="from"/> and <paramref name="to"/> (IST days, inclusive).
    /// Test customers (either side) and test orders are left out; friends'
    /// orders count up to now, revenue as in the channel rows.
    /// </summary>
    public async Task<ReferralInsightsDto> GetReferralInsightsAsync(DateOnly from, DateOnly to, DateTime nowUtc, bool showFullPhone = false)
    {
        if (to < from) (from, to) = (to, from);
        var fromUtc = IstDayStartUtc(from);
        var toUtc = IstDayStartUtc(to.AddDays(1));

        var referrals = await _db.Referrals.AsNoTracking()
            .Where(r => r.CreatedAt >= fromUtc && r.CreatedAt < toUtc
                && !r.ReferredUser.IsTestCustomer && !r.ReferredUser.IsDeleted
                && !r.ReferrerUser.IsTestCustomer)
            .Select(r => new
            {
                r.ReferrerUserId, r.ReferredUserId, r.Status, r.CoinsEarned, r.RewardRupees, r.FriendRewardRupees,
                ReferrerName = r.ReferrerUser.Name, ReferrerPhone = r.ReferrerUser.Phone,
                ReferrerCode = r.ReferrerUser.ReferralCode, r.ReferralCode,
            })
            .ToListAsync();

        var friendIds = referrals.Select(r => r.ReferredUserId).Distinct().ToList();
        var orders = await _db.Orders.AsNoTracking()
            .Where(o => friendIds.Contains(o.UserId) && o.Status != OrderStatus.Cancelled && !o.IsTest && o.CreatedAt <= nowUtc)
            .Select(o => new { o.UserId, o.Status, o.PaymentStatus, o.TotalAmount })
            .ToListAsync();
        var perFriend = orders.GroupBy(o => o.UserId).ToDictionary(g => g.Key, g => (
            Count: g.Count(),
            Revenue: g.Where(o => o.Status == OrderStatus.Delivered || o.PaymentStatus == PaymentStatus.Captured).Sum(o => o.TotalAmount)));

        (int Count, decimal Revenue) Stats(Guid friend) => perFriend.TryGetValue(friend, out var s) ? s : (0, 0m);

        // Old coin referrals paid both sides the same coins (CoinsEarned = one side).
        var paidCoins = referrals.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.CoinsEarned);

        var top = referrals.GroupBy(r => r.ReferrerUserId).Select(g =>
        {
            var first = g.First();
            return new TopReferrerDto(
                g.Key, first.ReferrerName,
                showFullPhone ? first.ReferrerPhone : ReferralService.MaskPhone(first.ReferrerPhone),
                string.IsNullOrWhiteSpace(first.ReferrerCode) ? first.ReferralCode : first.ReferrerCode,
                g.Count(),
                g.Count(r => Stats(r.ReferredUserId).Count >= 1),
                g.Sum(r => Stats(r.ReferredUserId).Revenue),
                g.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.CoinsEarned),
                g.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.RewardRupees));
        })
        .OrderByDescending(t => t.FirstOrders).ThenByDescending(t => t.Signups).ThenBy(t => t.Name)
        .Take(20).ToList();

        return new ReferralInsightsDto(
            referrals.Count,
            referrals.Count(r => Stats(r.ReferredUserId).Count >= 1),
            referrals.Count(r => Stats(r.ReferredUserId).Count >= 2),
            referrals.Sum(r => Stats(r.ReferredUserId).Revenue),
            paidCoins, paidCoins,
            referrals.Count(r => r.Status == ReferralStatus.Completed),
            referrals.Count(r => r.Status == ReferralStatus.AwaitingCheck),
            referrals.Count(r => r.Status == ReferralStatus.Rejected),
            top,
            referrals.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.RewardRupees),
            referrals.Where(r => r.Status == ReferralStatus.Completed).Sum(r => r.FriendRewardRupees),
            referrals.Where(r => r.Status is ReferralStatus.Pending or ReferralStatus.AwaitingCheck).Sum(r => r.RewardRupees),
            referrals.Count(r => r.Status == ReferralStatus.Pending));
    }
}
