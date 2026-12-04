namespace Pezvo.API.Domain.Entities;

/// <summary>
/// A promotional banner managed from the admin portal and rendered by the
/// customer app (home screen slots) and the website (promo strip). Visibility
/// is decided purely by <see cref="IsActive"/> plus the UTC date window, so a
/// banner switches itself off at <see cref="EndDate"/> without a release.
/// </summary>
public class Banner
{
    public Guid Id { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Subtitle { get; set; } = string.Empty;

    /// <summary>2:1 image (app carousel / mobile web). For videos this is the poster frame.</summary>
    public string? ImageUrl { get; set; }

    /// <summary>Optional 3:1 image for the website desktop strip and the app mid-page card.</summary>
    public string? WideImageUrl { get; set; }

    /// <summary>"image" (default) or "video". Videos are short, silent, looping MP4/WebM clips.</summary>
    public string MediaType { get; set; } = "image";

    /// <summary>Video URL when <see cref="MediaType"/> is "video".</summary>
    public string? VideoUrl { get; set; }

    public string? Emoji { get; set; }
    public string GradientStart { get; set; } = "#1B4D3E";
    public string GradientEnd { get; set; } = "#2D7A5F";

    /// <summary>"route" (app screen from the allow-list), "url" (https link) or "none".</summary>
    public string ActionType { get; set; } = "route";
    public string? ActionValue { get; set; }

    public int DisplayOrder { get; set; }

    /// <summary>False = draft or paused. Never shown to customers.</summary>
    public bool IsActive { get; set; } = true;

    public DateTime? StartDate { get; set; }
    public DateTime? EndDate { get; set; }

    /// <summary>Show in the customer app.</summary>
    public bool ShowOnApp { get; set; } = true;

    /// <summary>Show on the website promo strip.</summary>
    public bool ShowOnWebsite { get; set; } = false;

    /// <summary>App home slot: "top" (carousel), "mid" (wide card) or "strip" (slim bar).</summary>
    public string AppSlot { get; set; } = "top";

    /// <summary>Optional link to the promo code this banner advertises (informational for now).</summary>
    public Guid? PromoCodeId { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? UpdatedAt { get; set; }
    public Guid? CreatedByAdminId { get; set; }
    public Guid? UpdatedByAdminId { get; set; }

    /// <summary>Free-text change log, newest line last. "2026-09-11T10:00Z admin@x paused".</summary>
    public string? AuditLog { get; set; }
}
