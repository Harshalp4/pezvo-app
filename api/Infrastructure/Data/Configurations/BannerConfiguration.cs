namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class BannerConfiguration : IEntityTypeConfiguration<Banner>
{
    public void Configure(EntityTypeBuilder<Banner> builder)
    {
        builder.HasKey(b => b.Id);
        builder.Property(b => b.Title).HasMaxLength(200).IsRequired();
        builder.Property(b => b.Subtitle).HasMaxLength(500);
        builder.Property(b => b.ImageUrl).HasMaxLength(1000);
        builder.Property(b => b.Emoji).HasMaxLength(20);
        builder.Property(b => b.GradientStart).HasMaxLength(20);
        builder.Property(b => b.GradientEnd).HasMaxLength(20);
        builder.Property(b => b.ActionType).HasMaxLength(20).HasDefaultValue("none");
        builder.Property(b => b.ActionValue).HasMaxLength(500);
        builder.Property(b => b.WideImageUrl).HasMaxLength(1000);
        builder.Property(b => b.VideoUrl).HasMaxLength(1000);
        builder.Property(b => b.MediaType).HasMaxLength(10).HasDefaultValue("image");
        builder.Property(b => b.AppSlot).HasMaxLength(10).HasDefaultValue("top");
        builder.Property(b => b.ShowOnApp).HasDefaultValue(true);
        builder.Property(b => b.ShowOnWebsite).HasDefaultValue(false);
        builder.Property(b => b.AuditLog).HasMaxLength(8000);
        builder.HasIndex(b => new { b.IsActive, b.DisplayOrder });

        var ts = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        builder.HasData(
            new Banner
            {
                Id = new Guid("a1000000-0000-0000-0000-000000000001"),
                Title = "Wash + Iron",
                Subtitle = "Crisp, fresh & ready to wear",
                Emoji = "\uD83D\uDC55",
                GradientStart = "#1B4D3E",
                GradientEnd = "#2D7A5F",
                ActionType = "route",
                ActionValue = "/order/services",
                DisplayOrder = 1,
                IsActive = true,
                CreatedAt = ts,
            },
            new Banner
            {
                Id = new Guid("a1000000-0000-0000-0000-000000000002"),
                Title = "Dry Cleaning",
                Subtitle = "Premium care for delicate fabrics",
                Emoji = "\u2728",
                GradientStart = "#4C1D95",
                GradientEnd = "#7C3AED",
                ActionType = "route",
                ActionValue = "/order/services",
                DisplayOrder = 2,
                IsActive = true,
                CreatedAt = ts,
            },
            new Banner
            {
                Id = new Guid("a1000000-0000-0000-0000-000000000003"),
                Title = "Express Delivery",
                Subtitle = "Get it back in 24 hours",
                Emoji = "\u26A1",
                GradientStart = "#B45309",
                GradientEnd = "#F59E0B",
                ActionType = "route",
                ActionValue = "/order/services",
                DisplayOrder = 3,
                IsActive = true,
                CreatedAt = ts,
            },
            new Banner
            {
                Id = new Guid("a1000000-0000-0000-0000-000000000004"),
                Title = "Home Linen",
                Subtitle = "Bedsheets, curtains & more",
                Emoji = "\uD83D\uDECF\uFE0F",
                GradientStart = "#0E7490",
                GradientEnd = "#06B6D4",
                ActionType = "route",
                ActionValue = "/order/services",
                DisplayOrder = 4,
                IsActive = true,
                CreatedAt = ts,
            }
        );
    }
}
