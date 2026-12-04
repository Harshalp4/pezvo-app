namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class WalletTransactionConfiguration : IEntityTypeConfiguration<WalletTransaction>
{
    public void Configure(EntityTypeBuilder<WalletTransaction> builder)
    {
        builder.HasKey(w => w.Id);
        builder.HasIndex(w => new { w.UserId, w.CreatedAt });
        builder.HasIndex(w => w.OrderId);
        builder.Property(w => w.Amount).HasPrecision(10, 2);
        builder.Property(w => w.Description).HasMaxLength(200).IsRequired();

        builder.HasOne(w => w.User)
            .WithMany()
            .HasForeignKey(w => w.UserId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(w => w.Order)
            .WithMany()
            .HasForeignKey(w => w.OrderId)
            .OnDelete(DeleteBehavior.SetNull);
    }
}
