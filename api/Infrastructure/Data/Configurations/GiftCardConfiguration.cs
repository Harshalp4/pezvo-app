namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class GiftCardConfiguration : IEntityTypeConfiguration<GiftCard>
{
    public void Configure(EntityTypeBuilder<GiftCard> builder)
    {
        builder.HasKey(g => g.Id);
        builder.Property(g => g.Code).HasMaxLength(20).IsRequired();
        builder.HasIndex(g => g.Code).IsUnique();
        builder.Property(g => g.Amount).HasPrecision(10, 2);
        builder.Property(g => g.Note).HasMaxLength(200);
        builder.HasIndex(g => g.CreatedAt);

        builder.HasOne(g => g.RedeemedByUser)
            .WithMany()
            .HasForeignKey(g => g.RedeemedByUserId)
            .OnDelete(DeleteBehavior.SetNull);
    }
}
