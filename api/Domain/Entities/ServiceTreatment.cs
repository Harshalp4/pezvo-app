namespace Pezvo.API.Domain.Entities;

public class ServiceTreatment
{
    public Guid Id { get; set; }
    public Guid ServiceId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string? Description { get; set; }
    public decimal PriceMultiplier { get; set; } = 1.0m;
    public int SortOrder { get; set; }
    public bool IsActive { get; set; } = true;

    // ── Care level (Regular / Premium / Premium Express) ────────────────────
    // A treatment with a Code is a care level of its service; treatments
    // without a Code are the older free-form options (bags, shoes) and keep
    // their old behaviour. Codes: "regular" | "premium" | "express".
    public string? Code { get; set; }
    // What the customer gets at this level, shown on the level card.
    public string? Benefits { get; set; }
    // Promised turnaround for this level, in hours (null = standard hours).
    public int? TurnaroundHours { get; set; }
    // Coins multiplier on delivery (1 = normal, 2 = double coins).
    public decimal CoinMultiplier { get; set; } = 1.0m;
    // Pre-selected level in the apps (one per service).
    public bool IsDefault { get; set; }
    // Small badge on the level card ("Most chosen"); hidden when ShowBadge is off.
    public string? BadgeText { get; set; }
    public bool ShowBadge { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public Service Service { get; set; } = null!;
    public ICollection<GarmentTypeTreatmentPrice> ItemPrices { get; set; } = new List<GarmentTypeTreatmentPrice>();
}
