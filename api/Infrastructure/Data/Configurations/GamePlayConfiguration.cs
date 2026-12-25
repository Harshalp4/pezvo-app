namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class GamePlayConfiguration : IEntityTypeConfiguration<GamePlay>
{
    public void Configure(EntityTypeBuilder<GamePlay> builder)
    {
        builder.HasKey(g => g.Id);
        builder.HasIndex(g => new { g.UserId, g.GameType, g.PlayedAt });
        builder.Property(g => g.GameType).HasMaxLength(40).IsRequired();
        builder.Property(g => g.RupeesAwarded).HasPrecision(10, 2);

        builder.HasOne(g => g.User)
            .WithMany()
            .HasForeignKey(g => g.UserId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
