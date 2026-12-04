namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class SpinReward
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public RewardType RewardType { get; set; }
    public decimal RewardValue { get; set; }
    public Guid? CouponId { get; set; }
    public DateTime SpunAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
    public Coupon? Coupon { get; set; }
}
