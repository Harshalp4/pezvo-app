namespace Pezvo.API.Domain.Entities;

public class Service
{
    public Guid Id { get; set; }
    public string Name { get; set; } = string.Empty;
    // Customer-facing name when it should differ from Name. Name stays the
    // internal key (garment routes, website photos and old app builds match
    // on it), e.g. Name "Steam Press", DisplayName "Ironing (Steam Press)".
    public string? DisplayName { get; set; }
    public string? Description { get; set; }
    public string Category { get; set; } = string.Empty;
    public decimal PricePerPiece { get; set; }
    public string? IconUrl { get; set; }
    public string? Emoji { get; set; }
    public bool IsActive { get; set; } = true;
    // When on, this service is sold in care levels (Regular / Premium /
    // Premium Express, rows in Treatments with a Code) instead of one price.
    public bool CareLevelsEnabled { get; set; }
    // How a level's badge is drawn in the apps and website:
    // "ribbon" (corner ribbon), "label" (small chip) or "none" (hidden).
    public string BadgeStyle { get; set; } = "ribbon";
    public int SortOrder { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public ICollection<GarmentType> GarmentTypes { get; set; } = new List<GarmentType>();
    public ICollection<ServiceTreatment> Treatments { get; set; } = new List<ServiceTreatment>();
}
