namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class GarmentTypeTreatmentPriceConfiguration : IEntityTypeConfiguration<GarmentTypeTreatmentPrice>
{
    public void Configure(EntityTypeBuilder<GarmentTypeTreatmentPrice> builder)
    {
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Price).HasPrecision(10, 2);
        builder.HasIndex(p => new { p.GarmentTypeId, p.ServiceTreatmentId }).IsUnique();

        builder.HasOne(p => p.GarmentType)
            .WithMany()
            .HasForeignKey(p => p.GarmentTypeId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(p => p.ServiceTreatment)
            .WithMany(t => t.ItemPrices)
            .HasForeignKey(p => p.ServiceTreatmentId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
