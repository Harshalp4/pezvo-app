namespace Pezvo.API.Domain.Entities;

/// <summary>
/// A customer testimonial shown on the marketing website.
///
/// Only real, attributable feedback belongs here. <see cref="Source"/> records
/// where it came from (e.g. "google", "whatsapp", "call") so a claim on the
/// site can always be traced back to something a customer actually said.
/// </summary>
public class Testimonial
{
    public Guid Id { get; set; } = Guid.NewGuid();

    /// <summary>Display name, e.g. "Priya M." — keep it to what the customer consented to.</summary>
    public string Author { get; set; } = string.Empty;

    /// <summary>Area shown alongside the name, e.g. "Kharghar".</summary>
    public string? Area { get; set; }

    /// <summary>Service the order related to, e.g. "Dry Clean".</summary>
    public string? Service { get; set; }

    public string Quote { get; set; } = string.Empty;

    /// <summary>1–5. Feeds the site's rating display only when it is genuinely sourced.</summary>
    public int Rating { get; set; } = 5;

    /// <summary>Where the feedback came from: google, whatsapp, call, app, email.</summary>
    public string? Source { get; set; }

    /// <summary>Link to the original review, when one exists publicly.</summary>
    public string? SourceUrl { get; set; }

    /// <summary>Only published testimonials are returned by the public endpoint.</summary>
    public bool IsPublished { get; set; }

    public int SortOrder { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}
