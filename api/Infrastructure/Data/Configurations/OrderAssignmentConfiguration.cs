namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class OrderAssignmentConfiguration : IEntityTypeConfiguration<OrderAssignment>
{
    public void Configure(EntityTypeBuilder<OrderAssignment> builder)
    {
        builder.HasKey(oa => oa.Id);
        builder.HasIndex(oa => new { oa.OrderId, oa.Type });
        builder.HasIndex(oa => new { oa.RiderId, oa.Status });

        // Race guard: at most ONE "active" assignment per (Order, Type). Two
        // riders polling /jobs at the same instant (or facility dispatch racing
        // auto-offer) could both insert an Offered row for the same order —
        // this partial unique index makes the second insert fail with a
        // unique-violation, which callers catch and treat as "someone else got
        // it". Type is part of the key because Pickup + Delivery legitimately
        // coexist for one order. Filter values are AssignmentStatus ints:
        // Accepted=1, InProgress=2, Offered=5, InTransitToFacility=8.
        // Dead statuses (Cancelled/Expired/Declined/Completed/Received) stay
        // out of the index so re-offering remains possible.
        builder.HasIndex(
                oa => new { oa.OrderId, oa.Type },
                "IX_OrderAssignments_OrderId_Type_ActiveUnique")
            .IsUnique()
            .HasFilter("\"Status\" IN (1, 2, 5, 8)");

        // Postgres xmin system column as concurrency token — first Accept wins.
        builder.Property<uint>("xmin")
            .HasColumnName("xmin")
            .HasColumnType("xid")
            .ValueGeneratedOnAddOrUpdate()
            .IsConcurrencyToken();

        builder.HasOne(oa => oa.Order)
            .WithMany(o => o.Assignments)
            .HasForeignKey(oa => oa.OrderId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(oa => oa.Rider)
            .WithMany(r => r.Assignments)
            .HasForeignKey(oa => oa.RiderId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
