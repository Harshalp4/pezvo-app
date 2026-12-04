namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class AppEventConfiguration : IEntityTypeConfiguration<AppEvent>
{
    public void Configure(EntityTypeBuilder<AppEvent> builder)
    {
        builder.HasKey(e => e.Id);
        builder.Property(e => e.Name).HasMaxLength(64).IsRequired();
        builder.Property(e => e.AnonymousId).HasMaxLength(64).IsRequired();
        builder.Property(e => e.SessionId).HasMaxLength(64);
        builder.Property(e => e.Platform).HasMaxLength(16).IsRequired();
        builder.Property(e => e.AppVersion).HasMaxLength(32);
        builder.Property(e => e.Screen).HasMaxLength(64);
        builder.Property(e => e.PropertiesJson).HasColumnType("jsonb").IsRequired().HasDefaultValueSql("'{}'::jsonb");
        builder.HasIndex(e => new { e.Name, e.OccurredAt });
        builder.HasIndex(e => new { e.UserId, e.OccurredAt });
        builder.HasIndex(e => e.AnonymousId);
    }
}
