namespace Pezvo.API.Domain.Entities;

/// <summary>
/// Admin override of one item's price at one care level (e.g. Shirt at
/// Premium = ₹25 instead of the computed ₹22). Without a row the price is
/// the item's normal price × the level's multiplier, rounded to rupees.
/// </summary>
public class GarmentTypeTreatmentPrice
{
    public Guid Id { get; set; }
    public Guid GarmentTypeId { get; set; }
    public Guid ServiceTreatmentId { get; set; }
    public decimal Price { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public GarmentType GarmentType { get; set; } = null!;
    public ServiceTreatment ServiceTreatment { get; set; } = null!;
}
