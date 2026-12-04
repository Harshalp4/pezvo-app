namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class CouponConfiguration : IEntityTypeConfiguration<Coupon>
{
    public void Configure(EntityTypeBuilder<Coupon> builder)
    {
        builder.HasKey(c => c.Id);
        builder.HasIndex(c => c.UserId);
        builder.HasIndex(c => c.Code);
        builder.Property(c => c.Code).HasMaxLength(20).IsRequired();
        builder.Property(c => c.Source).HasMaxLength(20).IsRequired();
        builder.Property(c => c.Value).HasPrecision(10, 2);
        builder.Property(c => c.MinOrderAmount).HasPrecision(10, 2);

        builder.HasOne(c => c.User)
            .WithMany()
            .HasForeignKey(c => c.UserId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(c => c.UsedOnOrder)
            .WithMany()
            .HasForeignKey(c => c.UsedOnOrderId)
            .OnDelete(DeleteBehavior.SetNull);
    }
}
