namespace Pezvo.API.Infrastructure.Data.Configurations;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;
public class AppInstallationConfiguration : IEntityTypeConfiguration<AppInstallation>
{
    public void Configure(EntityTypeBuilder<AppInstallation> b)
    {
        b.HasKey(x => x.Id);
        b.Property(x => x.CampaignUtm).HasMaxLength(2000);
    }
}
