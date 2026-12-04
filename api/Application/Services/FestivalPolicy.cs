namespace Pezvo.API.Application.Services;

using System.Globalization;
using System.Text.Json;

/// <summary>
/// Pure rules for the website's festive mode. Admin sets a handful of config
/// keys (festival_*); this class decides whether the festival is on and turns
/// the festival date plus the real turnaround hours into "book by" instants.
/// Nothing here is typed by hand at render time, so the countdown and the
/// planner can never promise a date checkout would not honour.
/// </summary>
public static class FestivalPolicy
{
    public static readonly string[] Skins = { "none", "ganeshotsav", "navratri", "diwali", "christmas", "holi", "generic" };

    public static readonly string[] ConfigKeys =
    {
        "festival_skin", "festival_name", "festival_date", "festival_start_date", "festival_slug",
        "festival_ribbon_text", "festival_headline", "festival_subline", "festival_tips",
        "festival_hero_image_url", "festival_hero_image_mobile_url", "festival_hero_video_url",
    };

    private static readonly TimeZoneInfo Ist = TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata");

    /// <summary>Hour of the festival day by which clothes must be back ("before the first aarti").</summary>
    public const int ReadyByHourIst = 8;

    public record ReadyBy(string Key, string Label, int Hours, DateTime BookByUtc, string BookByIst, bool Passed);

    public record Festival(
        bool Active,
        string Skin,
        string Name,
        string? Date,
        string? StartDate,
        string Slug,
        string RibbonText,
        string Headline,
        string Subline,
        IReadOnlyList<string> Tips,
        IReadOnlyList<ReadyBy> ReadyBy,
        DateTime? LastPickupUtc,
        string? HeroImageUrl,
        string? HeroImageMobileUrl,
        string? HeroVideoUrl);

    public static string NormalizeSkin(string? s)
    {
        var v = (s ?? "none").Trim().ToLowerInvariant();
        return Skins.Contains(v) ? v : "none";
    }

    public static DateOnly? ParseDate(string? s) =>
        DateOnly.TryParseExact((s ?? string.Empty).Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : null;

    public static DateOnly TodayIst(DateTime nowUtc) => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(nowUtc, Ist));

    public static DateTime IstInstant(DateOnly day, int hour, int minute = 0) =>
        TimeZoneInfo.ConvertTimeToUtc(new DateTime(day.Year, day.Month, day.Day, hour, minute, 0, DateTimeKind.Unspecified), Ist);

    public static string FormatIst(DateTime utc)
    {
        var l = TimeZoneInfo.ConvertTimeFromUtc(utc, Ist);
        var h = l.Hour % 12 == 0 ? 12 : l.Hour % 12;
        var ampm = l.Hour < 12 ? "am" : "pm";
        return $"{l:ddd d MMM}, {h}:{l:mm} {ampm}";
    }

    /// <summary>
    /// The festival is on from festival_start_date (or 14 days before the
    /// festival) until the day after the festival, and only when a skin is set.
    /// </summary>
    public static bool IsActive(string skin, DateOnly? date, DateOnly? start, DateOnly todayIst)
    {
        if (skin == "none" || date == null) return false;
        var from = start ?? date.Value.AddDays(-14);
        return todayIst >= from && todayIst <= date.Value.AddDays(1);
    }

    public static List<string> ParseTips(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return new();
        try
        {
            var arr = JsonSerializer.Deserialize<List<string>>(json) ?? new();
            return arr.Where(t => !string.IsNullOrWhiteSpace(t)).Select(t => t.Trim()).Take(6).ToList();
        }
        catch { return new(); }
    }

    private static int Hours(IReadOnlyDictionary<string, string> cfg, string key, int fallback) =>
        cfg.TryGetValue(key, out var v) && int.TryParse(v, out var n) && n > 0 ? n : fallback;

    public static Festival Build(IReadOnlyDictionary<string, string> cfg, DateTime nowUtc)
    {
        string Get(string k) => cfg.TryGetValue(k, out var v) ? v.Trim() : string.Empty;

        var skin = NormalizeSkin(Get("festival_skin"));
        var date = ParseDate(Get("festival_date"));
        var start = ParseDate(Get("festival_start_date"));
        var today = TodayIst(nowUtc);
        var active = IsActive(skin, date, start, today);
        var name = string.IsNullOrEmpty(Get("festival_name")) ? "Festive season" : Get("festival_name");
        var slugRaw = Get("festival_slug").ToLowerInvariant();
        var slug = new string(slugRaw.Where(c => char.IsLetterOrDigit(c) || c == '-').ToArray());
        if (slug.Length == 0) slug = skin == "none" ? "festival" : skin;

        var readyBy = new List<ReadyBy>();
        DateTime? lastPickup = null;
        if (date != null)
        {
            var target = IstInstant(date.Value, ReadyByHourIst);
            var std = Hours(cfg, "delivery_hours_standard", 48);
            var spc = Hours(cfg, "delivery_hours_specialty", 72);
            var exp = Hours(cfg, "delivery_hours_express", 24);
            var rows = new (string Key, string Label, int H)[]
            {
                ("standard", "Dry clean, steam press & home linen", std),
                ("specialty", "Shoes, leather, carpets & soft toys", spc),
                ("express", "Express (where available)", exp),
            };
            foreach (var r in rows)
            {
                var by = target.AddHours(-r.H);
                readyBy.Add(new ReadyBy(r.Key, r.Label, r.H, by, FormatIst(by), by <= nowUtc));
            }
            lastPickup = readyBy[0].BookByUtc;
        }

        return new Festival(
            active, skin, name,
            date?.ToString("yyyy-MM-dd"), start?.ToString("yyyy-MM-dd"), slug,
            Get("festival_ribbon_text"), Get("festival_headline"), Get("festival_subline"),
            ParseTips(Get("festival_tips")), readyBy, lastPickup,
            string.IsNullOrEmpty(Get("festival_hero_image_url")) ? null : Get("festival_hero_image_url"),
            string.IsNullOrEmpty(Get("festival_hero_image_mobile_url")) ? null : Get("festival_hero_image_mobile_url"),
            string.IsNullOrEmpty(Get("festival_hero_video_url")) ? null : Get("festival_hero_video_url"));
    }
}
