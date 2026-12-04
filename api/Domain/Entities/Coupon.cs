namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class Coupon
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string Code { get; set; } = string.Empty;
    public RewardType Type { get; set; }
    public decimal Value { get; set; }
    public decimal MinOrderAmount { get; set; }
    public string Source { get; set; } = string.Empty; // "spin", "scratch", "milestone", "manual"
    public bool IsUsed { get; set; }
    public Guid? UsedOnOrderId { get; set; }
    public DateTime ExpiresAt { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
    public Order? UsedOnOrder { get; set; }
}
