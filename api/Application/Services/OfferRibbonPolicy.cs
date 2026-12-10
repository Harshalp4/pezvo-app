namespace Pezvo.API.Application.Services;

using Pezvo.API.Domain.Entities;

/// <summary>
/// Pure rules for offer ribbons: allowed enum values, CSV helpers, field
/// validation and lifecycle status. EF-free so it can be unit-tested.
/// </summary>
public static class OfferRibbonPolicy
{
    public const string ActionApplyCode = "apply_code";
    public const string ActionRoute = "route";
    public const string ActionUrl = "url";
    public const string ActionNone = "none";
    public static readonly IReadOnlyList<string> ActionTypes = new[] { ActionApplyCode, ActionRoute, ActionUrl, ActionNone };

    public static readonly IReadOnlyList<string> Styles = new[] { "gold", "teal", "cream" };
    public static readonly IReadOnlyList<string> HomeStyles = new[] { "ribbon", "ticket" };

    public const string AudienceEveryone = "everyone";
    public const string AudienceNew = "new";
    public const string AudienceReturning = "returning";
    public static readonly IReadOnlyList<string> Audiences = new[] { AudienceEveryone, AudienceNew, AudienceReturning };

    public static readonly IReadOnlyList<string> Screens =
        new[] { "home", "services", "summary", "orders", "order_card", "profile", "rewards" };

    public const string AllServices = "all";

    public static List<string> SplitCsv(string? csv) => string.IsNullOrWhiteSpace(csv)
        ? new List<string>()
        : csv.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList();

    public static List<string> NormalizeScreens(IEnumerable<string>? screens) =>
        (screens ?? Enumerable.Empty<string>())
            .Select(s => s.Trim().ToLowerInvariant())
            .Where(s => s.Length > 0)
            .Distinct()
            .OrderBy(ScreenRank)
            .ToList();

    private static int ScreenRank(string screen)
    {
        for (var i = 0; i < Screens.Count; i++)
            if (Screens[i] == screen) return i;
        return int.MaxValue;
    }

    /// <summary>Normalised service list: ["all"] when "all" is present, otherwise distinct lowercase Guid strings.</summary>
    public static List<string> NormalizeServiceIds(IEnumerable<string>? ids)
    {
        var list = (ids ?? Enumerable.Empty<string>())
            .Select(s => s.Trim().ToLowerInvariant())
            .Where(s => s.Length > 0)
            .Distinct()
            .ToList();
        return list.Contains(AllServices) ? new List<string> { AllServices } : list;
    }

    /// <summary>Validates everything that needs no database; returns an error or null.</summary>
    public static string? Validate(
        string? text, string actionType, string? actionValue, Guid? promoCodeId,
        string style, string homeStyle, string? ticketTitle, string? ticketSubtitle,
        IReadOnlyList<string> screens, string? cornerLabel, IReadOnlyList<string> cornerServiceIds,
        string audience, DateTime? startsAt, DateTime? endsAt)
    {
        if (string.IsNullOrWhiteSpace(text) || text.Trim().Length > 90)
            return "Ribbon text is required (max 90 characters)";
        if (!ActionTypes.Contains(actionType))
            return "On tap must be apply_code, route, url or none";
        switch (actionType)
        {
            case ActionApplyCode:
                if (promoCodeId == null) return "Apply code needs a coupon";
                break;
            case ActionRoute:
                if (string.IsNullOrWhiteSpace(actionValue) || !BannerPolicy.AppRoutes.ContainsKey(actionValue.Trim()))
                    return "Route must be one of the approved app screens";
                break;
            case ActionUrl:
                if (string.IsNullOrWhiteSpace(actionValue)
                    || actionValue.Trim().Length > 300
                    || !Uri.TryCreate(actionValue.Trim(), UriKind.Absolute, out var uri)
                    || uri.Scheme != Uri.UriSchemeHttps)
                    return "Link must be an https URL under 300 characters";
                break;
        }
        if (!Styles.Contains(style)) return "Colour must be gold, teal or cream";
        if (!HomeStyles.Contains(homeStyle)) return "Home style must be ribbon or ticket";
        if (ticketTitle?.Trim().Length > 30) return "Ticket title must be 30 characters or fewer";
        if (ticketSubtitle?.Trim().Length > 70) return "Ticket subtitle must be 70 characters or fewer";
        if (screens.Count == 0) return "Choose at least one screen";
        var unknown = screens.FirstOrDefault(s => !Screens.Contains(s));
        if (unknown != null) return $"Unknown screen '{unknown}'";
        if (string.Join(',', screens).Length > 120) return "Too many screens";
        if (cornerLabel?.Trim().Length > 14) return "Corner sash label must be 14 characters or fewer";
        if (cornerServiceIds.Any(s => s != AllServices && !Guid.TryParse(s, out _)))
            return "Corner services must be service ids or 'all'";
        if (string.Join(',', cornerServiceIds).Length > 2000) return "Too many corner services";
        if (!Audiences.Contains(audience)) return "Audience must be everyone, new or returning";
        if (startsAt.HasValue && endsAt.HasValue && endsAt <= startsAt)
            return "End date must be after start date";
        return null;
    }

    /// <summary>
    /// Placeholders filled from the linked coupon so ribbon wording can't drift
    /// from the real offer: {discount} (20% / ₹50), {cap} (₹150), {min} (₹199),
    /// {code}, {offer} (full sentence, e.g. "20% off up to ₹150 on your first order").
    /// </summary>
    public static readonly IReadOnlyList<string> PromoPlaceholders =
        new[] { "{discount}", "{cap}", "{min}", "{code}", "{offer}" };

    public static bool HasPromoPlaceholders(string? s) =>
        !string.IsNullOrEmpty(s) && PromoPlaceholders.Any(s.Contains);

    public static string? FillFromPromo(string? s, PromoCode p)
    {
        if (!HasPromoPlaceholders(s)) return s;
        static string Rs(decimal v) => "₹" + v.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);
        var discount = p.Type == Domain.Enums.RewardType.PercentDiscount
            ? p.Value.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture) + "%"
            : Rs(p.Value);
        return s!
            .Replace("{discount}", discount)
            .Replace("{cap}", p.MaxDiscountAmount is > 0 ? Rs(p.MaxDiscountAmount.Value) : "")
            .Replace("{min}", p.MinOrderAmount > 0 ? Rs(p.MinOrderAmount) : "")
            .Replace("{code}", p.Code)
            .Replace("{offer}", WelcomePopupContent.DescribePromo(p))
            .Trim();
    }

    /// <summary>"paused" (inactive), "scheduled", "ended" or "live".</summary>
    public static string StatusOf(OfferRibbon r, DateTime nowUtc)
    {
        if (!r.IsActive) return "paused";
        if (r.StartsAt.HasValue && r.StartsAt > nowUtc) return "scheduled";
        if (r.EndsAt.HasValue && r.EndsAt < nowUtc) return "ended";
        return "live";
    }

    public static bool AudienceMatches(string audience, bool isNewCustomer) => audience switch
    {
        AudienceNew => isNewCustomer,
        AudienceReturning => !isNewCustomer,
        _ => true,
    };
}
