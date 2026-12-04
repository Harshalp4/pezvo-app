namespace Pezvo.API.Application.Services;

using System.Text.RegularExpressions;

public static class CampaignLabels
{
    public static string? Sanitize(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw) || raw.Length > 2000) return null;
        var allowed = new[] { "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content" };
        var values = new Dictionary<string, string>();
        foreach (var pair in raw.TrimStart('?').Split('&'))
        {
            var parts = pair.Split('=', 2);
            if (parts.Length != 2 || !allowed.Contains(parts[0]) || values.ContainsKey(parts[0])) continue;
            var value = Uri.UnescapeDataString(parts[1].Replace('+', ' ')).Trim();
            if (value.Length is > 0 and <= 120 && Regex.IsMatch(value, @"\A[a-zA-Z0-9_ .-]+\z") && !Regex.IsMatch(value, @"\d{8,}"))
                values[parts[0]] = value;
        }
        var result = string.Join("&", allowed.Where(values.ContainsKey).Select(k => k + "=" + Uri.EscapeDataString(values[k])));
        return result.Length == 0 ? null : result;
    }
}
