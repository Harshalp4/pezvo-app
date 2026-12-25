namespace Pezvo.API.Domain.Entities;

public class UserStreak
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public int CurrentStreak { get; set; }
    public int LongestStreak { get; set; }
    /// <summary>Legacy: coins earned from check-ins before rewards moved to rupees.</summary>
    public int TotalCoinsEarned { get; set; }
    /// <summary>Pezvo Cash (₹) earned from check-ins.</summary>
    public decimal TotalRupeesEarned { get; set; }
    public DateTime? LastCheckIn { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
}
