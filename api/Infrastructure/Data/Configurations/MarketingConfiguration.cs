namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class MarketingChannelConfiguration : IEntityTypeConfiguration<MarketingChannel>
{
    public void Configure(EntityTypeBuilder<MarketingChannel> b)
    {
        b.HasKey(x => x.Id);
        b.HasIndex(x => x.Slug).IsUnique();
        b.Property(x => x.Slug).HasMaxLength(60).IsRequired();
        b.Property(x => x.Name).HasMaxLength(100).IsRequired();
        b.Property(x => x.Type).HasMaxLength(40).IsRequired();
        b.Property(x => x.SalespersonName).HasMaxLength(100);
        b.Property(x => x.Note).HasMaxLength(300);
    }
}

public class MarketingSpendConfiguration : IEntityTypeConfiguration<MarketingSpend>
{
    public void Configure(EntityTypeBuilder<MarketingSpend> b)
    {
        b.HasKey(x => x.Id);
        b.HasIndex(x => new { x.ChannelId, x.Month }).IsUnique();
        b.Property(x => x.Amount).HasPrecision(12, 2);
        b.Property(x => x.Note).HasMaxLength(200);
        b.HasOne<MarketingChannel>().WithMany().HasForeignKey(x => x.ChannelId).OnDelete(DeleteBehavior.Cascade);
    }
}

public class MarketingClickConfiguration : IEntityTypeConfiguration<MarketingClick>
{
    public void Configure(EntityTypeBuilder<MarketingClick> b)
    {
        b.HasKey(x => x.Id);
        b.HasIndex(x => new { x.ChannelId, x.At });
        b.HasIndex(x => new { x.Platform, x.At });
        b.Property(x => x.Platform).HasMaxLength(10).IsRequired();
        b.Property(x => x.IpHash).HasMaxLength(64).IsRequired();
        b.HasOne<MarketingChannel>().WithMany().HasForeignKey(x => x.ChannelId).OnDelete(DeleteBehavior.Cascade);
    }
}
