namespace Pezvo.API.Application.Services;

using Pezvo.API.Domain.Entities;

/// <summary>
/// Pure rules for banners: which destinations the clients may open, which
/// media is accepted, and how a banner's lifecycle status is derived from its
/// dates. Kept free of EF so it can be unit-tested and mirrored by clients.
/// </summary>
public static class BannerPolicy
{
    public const string SlotTop = "top";
    public const string SlotMid = "mid";
    public const string SlotStrip = "strip";
    public static readonly IReadOnlyList<string> Slots = new[] { SlotTop, SlotMid, SlotStrip };

    public const string MediaImage = "image";
    public const string MediaVideo = "video";

    /// <summary>Maximum simultaneously live banners per app slot.</summary>
    public static int MaxLivePerSlot(string slot) => slot == SlotTop ? 5 : 1;

    /// <summary>
    /// App screens a banner may open. Keys are what admin stores in ActionValue;
    /// the customer app keeps the same list and ignores anything else.
    /// </summary>
    public static readonly IReadOnlyDictionary<string, string> AppRoutes = new Dictionary<string, string>
    {
        ["/order/services"] = "Book a pickup",
        ["/home/services"] = "Services",
        ["/home/orders"] = "My orders",
        ["/home/rewards"] = "Rewards & Pezvo Cash",
        ["/home/savings"] = "Savings",
        ["/profile/refer"] = "Refer a friend",
        ["/profile/student-verify"] = "Student verification",
        ["/profile/support"] = "Help & support",
    };

    public static readonly IReadOnlyList<string> ActionTypes = new[] { "route", "url", "none" };

    public const long MaxImageBytes = 2 * 1024 * 1024;   // 2 MB, recommended ≤ 300 KB
    public const long MaxVideoBytes = 8 * 1024 * 1024;   // 8 MB, recommended ≤ 2 MB
    public const int MaxImageWidth = 1920;

    public static readonly IReadOnlySet<string> ImageContentTypes =
        new HashSet<string> { "image/jpeg", "image/png", "image/webp" };
    public static readonly IReadOnlySet<string> VideoContentTypes =
        new HashSet<string> { "video/mp4", "video/webm" };

    /// <summary>Validates an action; returns an error message or null when OK.</summary>
    public static string? ValidateAction(string? actionType, string? actionValue)
    {
        var type = (actionType ?? "none").Trim().ToLowerInvariant();
        if (!ActionTypes.Contains(type))
            return "Action must be route, url or none";

        switch (type)
        {
            case "none":
                return null;
            case "route":
                if (string.IsNullOrWhiteSpace(actionValue) || !AppRoutes.ContainsKey(actionValue.Trim()))
                    return "Route must be one of the approved app screens";
                return null;
            case "url":
                if (string.IsNullOrWhiteSpace(actionValue)
                    || !Uri.TryCreate(actionValue.Trim(), UriKind.Absolute, out var uri)
                    || uri.Scheme != Uri.UriSchemeHttps
                    || actionValue.Length > 500)
                    return "Link must be an https URL under 500 characters";
                return null;
        }
        return null;
    }

    public static string? ValidateSlot(string? slot) =>
        slot != null && Slots.Contains(slot) ? null : "App slot must be top, mid or strip";

    public static string? ValidateDates(DateTime? start, DateTime? end)
    {
        if (start.HasValue && end.HasValue && end <= start)
            return "Live until must be after live from";
        return null;
    }

    public static string? ValidateMedia(string mediaType, string? imageUrl, string? videoUrl)
    {
        if (mediaType != MediaImage && mediaType != MediaVideo)
            return "Media type must be image or video";
        if (mediaType == MediaVideo && string.IsNullOrWhiteSpace(videoUrl))
            return "A video banner needs a video file";
        if (mediaType == MediaVideo && string.IsNullOrWhiteSpace(imageUrl))
            return "A video banner needs a poster image (2:1) that shows before the clip plays";
        return null;
    }

    /// <summary>
    /// Lifecycle status derived from the record. "inactive" covers both drafts
    /// and paused banners: neither is ever shown to customers.
    /// </summary>
    public static string StatusOf(Banner b, DateTime nowUtc)
    {
        if (!b.IsActive) return "inactive";
        if (b.StartDate.HasValue && b.StartDate > nowUtc) return "scheduled";
        if (b.EndDate.HasValue && b.EndDate < nowUtc) return "expired";
        return "live";
    }

    public static bool IsLive(Banner b, DateTime nowUtc) => StatusOf(b, nowUtc) == "live";

    private static readonly TimeZoneInfo Ist = TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata");

    /// <summary>IST calendar day for an instant, returned as a UTC-kind midnight for storage.</summary>
    public static DateTime IstDay(DateTime utc)
    {
        var local = TimeZoneInfo.ConvertTimeFromUtc(utc, Ist);
        return DateTime.SpecifyKind(local.Date, DateTimeKind.Utc);
    }
}
