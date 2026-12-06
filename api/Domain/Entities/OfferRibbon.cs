namespace Pezvo.API.Domain.Entities;

/// <summary>
/// An admin-managed text offer shown by the customer app on several screens
/// (top ribbon / home ticket, ticker, side OFFERS tab, corner sashes, unlock
/// bar, next-order card). Every placement reads the same record through the
/// public GET /api/offer-ribbons, which applies the live window, the audience
/// and the linked promo's own validity.
/// </summary>
public class OfferRibbon
{
    public Guid Id { get; set; }

    /// <summary>The ribbon line, max 90 characters.</summary>
    public string Text { get; set; } = string.Empty;

    /// <summary>Linked promo; its code is exposed only while the promo is live and not used up.</summary>
    public Guid? PromoCodeId { get; set; }

    /// <summary>"apply_code" (default) | "route" | "url" | "none".</summary>
    public string ActionType { get; set; } = "apply_code";
    public string? ActionValue { get; set; }

    /// <summary>"gold" (default) | "teal" | "cream".</summary>
    public string Style { get; set; } = "gold";

    /// <summary>Home placement: "ribbon" (default) | "ticket".</summary>
    public string HomeStyle { get; set; } = "ribbon";
    public string? TicketTitle { get; set; }
    public string? TicketSubtitle { get; set; }

    /// <summary>CSV of home,services,summary,orders,order_card,profile,rewards. At least one.</summary>
    public string Screens { get; set; } = "home";

    public bool ShowSideTab { get; set; }

    /// <summary>Sash text, e.g. "SAVE 20%". Null = no sashes.</summary>
    public string? CornerLabel { get; set; }

    /// <summary>CSV of service Guids, or "all".</summary>
    public string? CornerServiceIds { get; set; }
    public bool CornerOnBookCard { get; set; }
    public bool CornerOnRewardsCard { get; set; }

    /// <summary>"everyone" (default) | "new" (no delivered/active orders) | "returning".</summary>
    public string Audience { get; set; } = "everyone";

    public DateTime? StartsAt { get; set; }
    public DateTime? EndsAt { get; set; }
    public bool ShowCountdown { get; set; }
    public bool Dismissible { get; set; } = true;
    public int DisplayOrder { get; set; }

    /// <summary>False = draft or paused. Never shown to customers.</summary>
    public bool IsActive { get; set; } = true;

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? UpdatedAt { get; set; }
    public Guid? CreatedByAdminId { get; set; }
    public Guid? UpdatedByAdminId { get; set; }

    /// <summary>Free-text change log, newest line last, like Banner.</summary>
    public string? AuditLog { get; set; }
}
