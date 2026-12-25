namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class ReferralConfiguration : IEntityTypeConfiguration<Referral>
{
    public void Configure(EntityTypeBuilder<Referral> builder)
    {
        builder.HasKey(r => r.Id);
        builder.HasIndex(r => new { r.ReferrerUserId, r.ReferredUserId }).IsUnique();
        builder.Property(r => r.ReferralCode).HasMaxLength(8).IsRequired();
        builder.Property(r => r.RejectionReason).HasMaxLength(300);
        builder.Property(r => r.RewardRupees).HasPrecision(10, 2);
        builder.Property(r => r.FriendRewardRupees).HasPrecision(10, 2);
        builder.HasIndex(r => r.Status);

        builder.HasOne(r => r.ReferrerUser)
            .WithMany()
            .HasForeignKey(r => r.ReferrerUserId)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasOne(r => r.ReferredUser)
            .WithMany()
            .HasForeignKey(r => r.ReferredUserId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
