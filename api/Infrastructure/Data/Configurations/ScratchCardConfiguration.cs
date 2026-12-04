namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class ScratchCardConfiguration : IEntityTypeConfiguration<ScratchCard>
{
    public void Configure(EntityTypeBuilder<ScratchCard> builder)
    {
        builder.HasKey(s => s.Id);
        builder.HasIndex(s => s.UserId);
        builder.Property(s => s.RewardValue).HasPrecision(10, 2);

        builder.HasOne(s => s.User)
            .WithMany()
            .HasForeignKey(s => s.UserId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(s => s.Order)
            .WithMany()
            .HasForeignKey(s => s.OrderId)
            .OnDelete(DeleteBehavior.SetNull);

        builder.HasOne(s => s.Coupon)
            .WithMany()
            .HasForeignKey(s => s.CouponId)
            .OnDelete(DeleteBehavior.SetNull);
    }
}
