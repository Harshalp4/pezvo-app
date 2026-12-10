namespace Pezvo.API.Domain.Entities;

public class OrderItem
{
    public Guid Id { get; set; }
    public Guid OrderId { get; set; }
    public Guid ServiceId { get; set; }
    public Guid? GarmentTypeId { get; set; }
    public string ServiceName { get; set; } = string.Empty;
    public string? GarmentTypeName { get; set; }
    public Guid? ServiceTreatmentId { get; set; }
    public string? TreatmentName { get; set; }
    public decimal TreatmentMultiplier { get; set; } = 1.0m;
    // Care level booked for this line ("regular" | "premium" | "express"),
    // null for lines without a level (older orders / services without levels;
    // charged the plain item price). TreatmentName holds the level's name and
    // PricePerPiece the level price at booking.
    public string? CareLevelCode { get; set; }
    // Coins multiplier of the level at booking (1 = normal).
    public decimal CoinMultiplier { get; set; } = 1.0m;
    public int Quantity { get; set; }
    public decimal PricePerPiece { get; set; }
    public decimal Subtotal { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    public Order Order { get; set; } = null!;
    public Service Service { get; set; } = null!;
    public GarmentType? GarmentType { get; set; }
    public ServiceTreatment? ServiceTreatment { get; set; }
}
