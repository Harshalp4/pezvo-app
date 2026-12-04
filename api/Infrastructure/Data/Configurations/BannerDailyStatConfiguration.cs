namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class BannerDailyStatConfiguration : IEntityTypeConfiguration<BannerDailyStat>
{
    public void Configure(EntityTypeBuilder<BannerDailyStat> builder)
    {
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Surface).HasMaxLength(10).HasDefaultValue("app");
        builder.HasIndex(s => new { s.BannerId, s.Date, s.Surface }).IsUnique();
        builder.HasOne<Banner>()
            .WithMany()
            .HasForeignKey(s => s.BannerId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
