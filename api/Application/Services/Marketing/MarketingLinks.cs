namespace Pezvo.API.Application.Services.Marketing;

using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

/// <summary>Pure helpers for tracked links: slugs, platforms, store redirects, IP hashing.</summary>
public static partial class MarketingLinks
{
    public const string AndroidPackage = "com.pezvo.customer";
    public const string IosAppId = "6845356802";
    public const string Website = "https://pezvo.in";
    public const string GoSource = "pezvo_go";

    public static readonly IReadOnlyList<string> Types =
    [
        "Meta", "YouTube", "Google", "Instagram influencer", "Salesperson", "Poster",
        "Leaflet", "Society/Building", "WhatsApp", "Referral", "Other",
    ];

    public static readonly IReadOnlyList<string> DefaultHeardFromOptions =
    [
        "Instagram / Facebook", "YouTube", "Google search", "Friend or family", "Pezvo salesperson",
        "Poster or leaflet", "In my society / building", "WhatsApp", "Other",
    ];

    public const string SalespersonAnswer = "Pezvo salesperson";
    public const string OtherAnswer = "Other";

    [GeneratedRegex("^[a-z0-9](?:[a-z0-9-]{0,58}[a-z0-9])?$")]
    private static partial Regex SlugRegex();

    /// <summary>
    /// Lowercase a-z, 0-9, '-'; max 60. No run of 8+ digits: campaign sanitizers
    /// (app, website, API) drop such values as possible phone numbers.
    /// </summary>
    public static bool IsValidSlug(string? slug) =>
        slug != null && SlugRegex().IsMatch(slug) && !Regex.IsMatch(slug, @"\d{8,}");

    /// <summary>"Diwali Meta ad #2" → "diwali-meta-ad-2".</summary>
    public static string Slugify(string? text)
    {
        var s = Regex.Replace((text ?? string.Empty).ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');
        return s.Length > 60 ? s[..60].Trim('-') : s;
    }

    public static string? NormalizeType(string? type) =>
        Types.FirstOrDefault(t => string.Equals(t, type?.Trim(), StringComparison.OrdinalIgnoreCase));

    /// <summary>"Society/Building" → "society_building" (safe inside utm values).</summary>
    public static string Medium(string type) =>
        Regex.Replace(type.ToLowerInvariant(), "[^a-z0-9]+", "_").Trim('_');

    /// <summary>Link previews (WhatsApp, Facebook, crawlers) open the URL but are not people.</summary>
    public static bool IsBot(string? userAgent)
    {
        if (string.IsNullOrWhiteSpace(userAgent)) return true;
        var ua = userAgent.ToLowerInvariant();
        return ua.Contains("bot") || ua.Contains("crawler") || ua.Contains("spider")
            || ua.Contains("facebookexternalhit") || ua.Contains("whatsapp") || ua.Contains("preview")
            || ua.Contains("slurp") || ua.Contains("curl/") || ua.Contains("wget");
    }

    public static string Platform(string? userAgent)
    {
        var ua = userAgent ?? string.Empty;
        if (ua.Contains("Android", StringComparison.OrdinalIgnoreCase)) return "android";
        if (ua.Contains("iPhone", StringComparison.OrdinalIgnoreCase)
            || ua.Contains("iPad", StringComparison.OrdinalIgnoreCase)
            || ua.Contains("iPod", StringComparison.OrdinalIgnoreCase)) return "ios";
        return "desktop";
    }

    /// <summary>Where /go/{slug} sends the visitor. <paramref name="slug"/> null = unknown/inactive link.</summary>
    public static string RedirectUrl(string? slug, string? type, string platform, string? appleProviderToken)
    {
        if (slug == null || type == null) return Website;
        var medium = Medium(type);
        switch (platform)
        {
            case "android":
                var referrer = $"utm_source={GoSource}&utm_campaign={slug}&utm_medium={medium}";
                return $"https://play.google.com/store/apps/details?id={AndroidPackage}&referrer={Uri.EscapeDataString(referrer)}";
            case "ios":
                var pt = (appleProviderToken ?? string.Empty).Trim();
                var ptPart = pt.Length > 0 && pt.All(char.IsDigit) ? $"pt={pt}&" : string.Empty;
                return $"https://apps.apple.com/app/id{IosAppId}?{ptPart}ct={slug}&mt=8";
            default:
                return $"{Website}/?utm_source={medium}&utm_campaign={slug}";
        }
    }

    /// <summary>SHA-256 of (secret, UTC day, IP). The salt changes daily, raw IPs are never stored.</summary>
    public static string HashIp(string ip, DateTime utc, string secret)
    {
        var input = $"{secret}|{utc:yyyy-MM-dd}|{ip.Trim()}";
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(input))).ToLowerInvariant();
    }

    /// <summary>Hashes of one IP for every day a 48h window touches (salts rotate daily).</summary>
    public static IReadOnlyList<string> HashesForWindow(string ip, DateTime nowUtc, TimeSpan window, string secret)
    {
        var list = new List<string>();
        for (var d = (nowUtc - window).Date; d <= nowUtc.Date; d = d.AddDays(1))
            list.Add(HashIp(ip, d, secret));
        return list;
    }

    /// <summary>utm_* values from a Play install referrer ("utm_source=x&amp;utm_campaign=y…").</summary>
    public static (string? Source, string? Campaign, string? Medium) ParseReferrer(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw) || raw.Length > 2000) return (null, null, null);
        string? source = null, campaign = null, medium = null;
        foreach (var pair in raw.TrimStart('?').Split('&'))
        {
            var parts = pair.Split('=', 2);
            if (parts.Length != 2) continue;
            string value;
            try { value = Uri.UnescapeDataString(parts[1].Replace('+', ' ')).Trim(); }
            catch { continue; }
            value = CleanUtm(value) ?? string.Empty;
            if (value.Length == 0) continue;
            switch (parts[0])
            {
                case "utm_source": source ??= value; break;
                case "utm_campaign": campaign ??= value; break;
                case "utm_medium": medium ??= value; break;
            }
        }
        return (source, campaign, medium);
    }

    /// <summary>Campaign labels only (no e-mails, phone numbers or URLs), ≤120 chars.</summary>
    public static string? CleanUtm(string? value)
    {
        var v = value?.Trim();
        if (string.IsNullOrEmpty(v) || v.Length > 120) return null;
        if (!Regex.IsMatch(v, @"\A[a-zA-Z0-9_ .-]+\z") || Regex.IsMatch(v, @"\d{8,}")) return null;
        return v;
    }

    public static string? Truncate(string? s, int max) =>
        string.IsNullOrEmpty(s) ? null : (s.Length <= max ? s : s[..max]);
}
