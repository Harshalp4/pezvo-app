namespace Pezvo.API.Application.DTOs.Marketing;

// ── Channels ────────────────────────────────────────────────────────────────

public record LinkedPromoDto(Guid Id, string Code);

public record MarketingChannelDto(
    Guid Id,
    string Slug,
    string Name,
    string Type,
    string? SalespersonName,
    string? Note,
    bool IsActive,
    DateTime CreatedAt,
    string TrackedLink,
    List<LinkedPromoDto> PromoCodes,
    int ClicksLast30Days);

/// <summary>Create/update a channel. Slug is optional on create (derived from the name) and immutable after.</summary>
public record SaveMarketingChannelRequest(
    string Name,
    string Type,
    string? Slug = null,
    string? SalespersonName = null,
    string? Note = null,
    Guid? PromoCodeId = null,
    bool IsActive = true);

public record MarketingSpendDto(Guid Id, Guid ChannelId, string Month, decimal Amount, string? Note);

/// <summary>Month as "yyyy-MM". Amount 0 removes the month.</summary>
public record SaveMarketingSpendRequest(string Month, decimal Amount, string? Note = null);

// ── Customer-side ───────────────────────────────────────────────────────────

public record InstallAttributionRequest(
    string? InstallReferrer,
    string? UtmSource,
    string? UtmCampaign,
    string? UtmMedium,
    string? Platform);

public record InstallAttributionResultDto(string? InstallMatch, string? ChannelSlug, string Method);

public record SalespersonOptionDto(Guid Id, string Name);

public record HeardFromOptionsDto(List<string> Options, List<SalespersonOptionDto> Salespeople, bool AlreadyAsked);

/// <summary>Skipped = true records "asked" without an answer.</summary>
public record HeardFromRequest(string? Answer, string? Detail = null, Guid? ChannelId = null, bool Skipped = false);

// ── Admin: customer detail ──────────────────────────────────────────────────

public record CustomerAttributionDto(
    Guid? ChannelId,
    string? ChannelName,
    string? ChannelType,
    string Method,
    string MethodLabel,
    string? HeardFrom,
    string? HeardFromDetail,
    string? HeardFromChannelName,
    string? InstallSource,
    string? InstallCampaign,
    string? InstallMedium,
    string? InstallMatch,
    DateTime? InstallAt,
    string? FirstPromoCode,
    string? FirstPromoSource);

// ── Admin: Marketing → Sources report ───────────────────────────────────────

public record SourceRowDto(
    string Key,
    string Label,
    Guid? ChannelId,
    string Type,
    bool IsActive,
    int Clicks,
    int AndroidInstalls,
    int Signups,
    int FirstOrders,
    int RepeatCustomers,
    decimal Revenue,
    decimal Discount,
    decimal Spend,
    decimal? CostPerCustomer,
    decimal? RevenuePerCustomer,
    double? RepeatRate);

public record WeeklySeriesDto(string Type, List<int> Counts);

public record WeeklyChartDto(List<string> Weeks, List<WeeklySeriesDto> Series);

public record SalespersonRowDto(
    Guid ChannelId,
    string Name,
    string? SalespersonName,
    bool IsActive,
    int Clicks,
    int Signups,
    int FirstOrders,
    int RepeatCustomers,
    decimal Revenue);

public record HeardFromRowDto(string Answer, int Count, int AlsoTracked);

public record MethodCountDto(string Method, string Label, int Count);

public record SourcesReportDto(
    string From,
    string To,
    bool HasChannels,
    List<SourceRowDto> Rows,
    List<SourceRowDto> ByType,
    SourceRowDto Totals,
    WeeklyChartDto Weekly,
    List<SalespersonRowDto> Salespeople,
    List<HeardFromRowDto> HeardFrom,
    List<MethodCountDto> Methods,
    ReferralInsightsDto Referrals);

// ── Sources report: Refer & Earn ────────────────────────────────────────────

/// <summary>
/// Referrals created in the range (a friend signed up with a code). Friends'
/// orders count up to now; revenue = delivered or paid, after discounts,
/// cancelled and test orders excluded (same as the channel rows).
/// </summary>
public record ReferralInsightsDto(
    int Signups,
    int FirstOrders,
    int RepeatCustomers,
    decimal Revenue,
    int CoinsToReferrers,
    int CoinsToFriends,
    int Rewarded,
    int AwaitingCheck,
    int Rejected,
    List<TopReferrerDto> TopReferrers,
    // Pezvo Cash (₹): credited to referrers / friends, and still on hold
    // (friend joined, no qualifying order yet, or waiting for a check).
    // CoinsToReferrers / CoinsToFriends are historic coin referrals.
    decimal RupeesToReferrers = 0,
    decimal RupeesToFriends = 0,
    decimal RupeesOnHold = 0,
    int Pending = 0);

public record TopReferrerDto(
    Guid CustomerId,
    string? Name,
    string? Phone,
    string? ReferralCode,
    int Signups,
    int FirstOrders,
    decimal Revenue,
    int CoinsEarned,
    decimal RupeesEarned = 0);
