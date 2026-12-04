namespace Pezvo.API.Domain.Entities;

/// <summary>
/// A callback request from the marketing website. Not an order — the site has no
/// checkout; an agent calls the number back and books the pickup by phone.
/// </summary>
public class Lead
{
    public Guid Id { get; set; } = Guid.NewGuid();

    public string Name { get; set; } = string.Empty;

    /// <summary>10 digits, India, stored without the +91 prefix.</summary>
    public string Phone { get; set; } = string.Empty;

    public string? Pincode { get; set; }
    public string? Area { get; set; }
    public string? Service { get; set; }

    /// <summary>Morning / Afternoon / Evening — indicative only; the agent confirms the real slot.</summary>
    public string? PreferredSlot { get; set; }

    public string? Notes { get; set; }

    /// <summary>Which control on the site produced this lead, e.g. "hero", "welcome", "pricing-cta".</summary>
    public string? Source { get; set; }

    /// <summary>Raw UTM query captured at submit time, for channel attribution.</summary>
    public string? Utm { get; set; }

    /// <summary>New / Contacted / Converted / Rejected. Free text so ops can adapt without a migration.</summary>
    public string Status { get; set; } = "New";

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
