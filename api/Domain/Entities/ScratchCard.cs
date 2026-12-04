namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class ScratchCard
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public Guid? OrderId { get; set; }
    public RewardType RewardType { get; set; }
    public decimal RewardValue { get; set; }
    public bool IsRevealed { get; set; }
    public Guid? CouponId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? RevealedAt { get; set; }

    public User User { get; set; } = null!;
    public Order? Order { get; set; }
    public Coupon? Coupon { get; set; }
}
