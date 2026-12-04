namespace Pezvo.API.Application.Services;

public static class MarketingRevenuePolicy
{
    public static bool IsTestCampaign(string? campaign)
    {
        var normalized = CampaignLabels.Sanitize(campaign);
        if (normalized == null) return false;
        return normalized.Split('&').Select(p => Uri.UnescapeDataString(p.Split('=', 2)[1]))
            .Any(v => v.Equals("qa", StringComparison.OrdinalIgnoreCase)
                || v.Equals("test", StringComparison.OrdinalIgnoreCase)
                || v.StartsWith("internal_", StringComparison.OrdinalIgnoreCase)
                || v.StartsWith("test_", StringComparison.OrdinalIgnoreCase));
    }
}
