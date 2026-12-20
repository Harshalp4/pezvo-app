namespace Pezvo.API.Application.Services.Marketing;

/// <summary>
/// Decides which marketing channel gets credit for a customer. One rule, used
/// everywhere (stored attribution, the Sources report, the customer page):
///
///   1. promo code linked to a channel (first-touch, never overwritten)
///   2. Refer &amp; Earn referral
///   3. install link (exact Android Play referrer)
///   4. likely click match (iOS, same network within 48h)
///   5. self-reported "How did you hear about Pezvo?" answer
///   6. unknown
/// </summary>
public static class AcquisitionAttributionPolicy
{
    public const string PromoCode = "promo_code";
    public const string Referral = "referral";
    public const string InstallLink = "install_link";
    public const string LikelyClick = "likely_click";
    public const string SelfReported = "self_reported";
    public const string Unknown = "unknown";

    public static readonly IReadOnlyList<string> Methods =
        [PromoCode, Referral, InstallLink, LikelyClick, SelfReported, Unknown];

    /// <summary>Everything we know about how one customer arrived.</summary>
    public record Signals(
        Guid? PromoChannelId = null,
        bool IsReferral = false,
        Guid? InstallChannelId = null,
        string? InstallMatch = null,
        Guid? HeardFromChannelId = null,
        string? HeardFrom = null,
        Guid? CurrentChannelId = null,
        string? CurrentMethod = null);

    public record Decision(Guid? ChannelId, string Method);

    public static Decision Decide(Signals s)
    {
        // A promo-code attribution is final, even if the code is later unlinked.
        if (s.CurrentMethod == PromoCode && s.CurrentChannelId != null)
            return new(s.CurrentChannelId, PromoCode);
        if (s.PromoChannelId != null) return new(s.PromoChannelId, PromoCode);
        if (s.IsReferral) return new(null, Referral);
        if (s.InstallChannelId != null && s.InstallMatch == "referrer") return new(s.InstallChannelId, InstallLink);
        if (s.InstallChannelId != null && s.InstallMatch == "likely") return new(s.InstallChannelId, LikelyClick);
        if (s.HeardFromChannelId != null) return new(s.HeardFromChannelId, SelfReported);
        if (!string.IsNullOrWhiteSpace(s.HeardFrom)) return new(null, SelfReported);
        return new(null, Unknown);
    }

    public static string Label(string? method) => method switch
    {
        PromoCode => "promo code",
        Referral => "Refer & Earn",
        InstallLink => "install link",
        LikelyClick => "likely link click (iPhone)",
        SelfReported => "customer's answer",
        _ => "unknown",
    };
}
