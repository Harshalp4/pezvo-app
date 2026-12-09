namespace Pezvo.API.Domain.Entities;

public class Address
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string Label { get; set; } = string.Empty;
    // Typed by the customer: the map pin can't know these.
    public string? FlatNumber { get; set; }
    public string? Wing { get; set; }
    public string? BuildingName { get; set; }
    public string AddressLine1 { get; set; } = string.Empty;
    public string? AddressLine2 { get; set; }
    public string City { get; set; } = string.Empty;
    public string Pincode { get; set; } = string.Empty;
    public double Lat { get; set; }
    public double Lng { get; set; }
    public bool IsDefault { get; set; }
    public bool IsDeleted { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;

    /// "Flat 302, B Wing, Sai Heights, Sector 19, Nerul" — what riders and
    /// staff should read. Falls back to AddressLine1 for older addresses.
    public string FullLine1 => Compose(FlatNumber, Wing, BuildingName, AddressLine1);

    public static string Compose(string? flat, string? wing, string? building, string? line1)
    {
        var parts = new List<string>();
        if (!string.IsNullOrWhiteSpace(flat))
        {
            var f = flat.Trim();
            parts.Add(char.IsDigit(f[0]) ? $"Flat {f}" : f);
        }
        if (!string.IsNullOrWhiteSpace(wing))
        {
            var w = wing.Trim();
            parts.Add(w.Contains("wing", StringComparison.OrdinalIgnoreCase) ? w : $"{w} Wing");
        }
        if (!string.IsNullOrWhiteSpace(building)) parts.Add(building.Trim());
        if (!string.IsNullOrWhiteSpace(line1)) parts.Add(line1.Trim());
        return string.Join(", ", parts);
    }
}
