namespace Pezvo.API.Domain.Entities;

/// <summary>
/// One place a customer can come from: a Meta ad set, a YouTube video, a
/// salesperson, a poster run, a society… Each channel gets a tracked link
/// (https://pezvo.in/go/&lt;slug&gt;) and QR code. Promo codes can point at a
/// channel (<see cref="PromoCode.MarketingChannelId"/>) so their redemptions
/// roll up here too.
/// </summary>
public class MarketingChannel
{
    public Guid Id { get; set; }

    /// <summary>URL part of the tracked link. Unique, lowercase a-z 0-9 and '-'.</summary>
    public string Slug { get; set; } = string.Empty;

    public string Name { get; set; } = string.Empty;

    /// <summary>One of <c>MarketingChannelTypes.All</c> (stored as text).</summary>
    public string Type { get; set; } = "Other";

    /// <summary>Salesperson channels only: the name customers recognise.</summary>
    public string? SalespersonName { get; set; }

    /// <summary>Free-text note (e.g. salesperson's phone, poster location).</summary>
    public string? Note { get; set; }

    public bool IsActive { get; set; } = true;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Money spent on a channel in one calendar month (₹).</summary>
public class MarketingSpend
{
    public Guid Id { get; set; }
    public Guid ChannelId { get; set; }
    /// <summary>First day of the month.</summary>
    public DateOnly Month { get; set; }
    public decimal Amount { get; set; }
    public string? Note { get; set; }
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>
/// One open of a tracked link / QR scan. No personal data: the IP is only kept
/// as a SHA-256 hash with a salt that changes every day.
/// </summary>
public class MarketingClick
{
    public Guid Id { get; set; }
    public Guid ChannelId { get; set; }
    public DateTime At { get; set; } = DateTime.UtcNow;
    /// <summary>"android" | "ios" | "desktop".</summary>
    public string Platform { get; set; } = "desktop";
    public string IpHash { get; set; } = string.Empty;
}
