namespace Pezvo.API.Domain.Entities;

// A reported first open, not a verified store download or customer enquiry.
public class AppInstallation
{
    public Guid Id { get; set; }
    public string? CampaignUtm { get; set; }
    public DateTime FirstObservedAt { get; set; } = DateTime.UtcNow;
}
