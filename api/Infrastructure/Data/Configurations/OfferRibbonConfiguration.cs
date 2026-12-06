namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class OfferRibbonConfiguration : IEntityTypeConfiguration<OfferRibbon>
{
    public void Configure(EntityTypeBuilder<OfferRibbon> builder)
    {
        builder.HasKey(r => r.Id);
        builder.Property(r => r.Text).HasMaxLength(90).IsRequired();
        builder.Property(r => r.ActionType).HasMaxLength(10).HasDefaultValue("apply_code");
        builder.Property(r => r.ActionValue).HasMaxLength(300);
        builder.Property(r => r.Style).HasMaxLength(10).HasDefaultValue("gold");
        builder.Property(r => r.HomeStyle).HasMaxLength(10).HasDefaultValue("ribbon");
        builder.Property(r => r.TicketTitle).HasMaxLength(30);
        builder.Property(r => r.TicketSubtitle).HasMaxLength(70);
        builder.Property(r => r.Screens).HasMaxLength(120).IsRequired();
        builder.Property(r => r.CornerLabel).HasMaxLength(14);
        builder.Property(r => r.CornerServiceIds).HasMaxLength(2000);
        builder.Property(r => r.Audience).HasMaxLength(10).HasDefaultValue("everyone");
        builder.Property(r => r.AuditLog).HasMaxLength(8000);

        builder.HasOne<PromoCode>()
            .WithMany()
            .HasForeignKey(r => r.PromoCodeId)
            .OnDelete(DeleteBehavior.SetNull);

        builder.HasIndex(r => new { r.IsActive, r.DisplayOrder });
    }
}
