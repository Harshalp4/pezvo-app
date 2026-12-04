namespace Pezvo.API.Domain.Entities;

/// <summary>
/// Aggregated views/clicks per banner per IST calendar day, reported by the
/// clients in small batches. Views count card impressions, not bookings.
/// </summary>
public class BannerDailyStat
{
    public Guid Id { get; set; }
    public Guid BannerId { get; set; }

    /// <summary>IST calendar day (date only, stored as UTC midnight).</summary>
    public DateTime Date { get; set; }

    /// <summary>"app" or "web".</summary>
    public string Surface { get; set; } = "app";

    public int Views { get; set; }
    public int Clicks { get; set; }
}
