namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class GarmentPieceConfiguration : IEntityTypeConfiguration<GarmentPiece>
{
    public void Configure(EntityTypeBuilder<GarmentPiece> b)
    {
        b.HasKey(p => p.Id);
        b.Property(p => p.PieceCode).HasMaxLength(16).IsRequired();
        b.HasIndex(p => p.PieceCode).IsUnique();
        b.Property(p => p.ServiceName).HasMaxLength(100).IsRequired();
        b.Property(p => p.CareLevelCode).HasMaxLength(20);
        b.Property(p => p.GarmentTypeName).HasMaxLength(100);
        b.Property(p => p.Description).HasMaxLength(120);
        b.Property(p => p.ComponentLabel).HasMaxLength(60);
        b.Property(p => p.Colour).HasMaxLength(40);
        b.Property(p => p.CareNotes).HasMaxLength(500);
        b.Property(p => p.ConditionNotes).HasMaxLength(500);
        b.Property(p => p.Location).HasMaxLength(80);
        b.Property(p => p.HoldReason).HasMaxLength(300);
        b.Property(p => p.VoidReason).HasMaxLength(300);
        b.Property(p => p.PackedManualReason).HasMaxLength(200);
        b.Property(p => p.HandedOverManualReason).HasMaxLength(200);
        b.Property(p => p.MissingReason).HasMaxLength(30);
        b.Property(p => p.MissingNote).HasMaxLength(500);
        b.Property(p => p.MissingPhotoUrl).HasMaxLength(1000);
        b.Property(p => p.LostResolution).HasMaxLength(500);
        // Open missing items for the admin list.
        b.HasIndex(p => p.MissingAt).HasFilter("\"MissingAt\" IS NOT NULL");
        b.Property(p => p.Version).IsRowVersion();

        // Exactly one piece per (line, seq) and per (parent, seq). This is
        // what makes concurrent or repeated "generate" calls unable to create
        // duplicates: the second insert fails and the service re-reads.
        b.HasIndex(p => new { p.OrderItemId, p.Seq })
            .IsUnique()
            .HasFilter("\"ParentPieceId\" IS NULL AND \"OrderItemId\" IS NOT NULL")
            .HasDatabaseName("IX_GarmentPieces_Line_Seq");
        b.HasIndex(p => new { p.ParentPieceId, p.Seq })
            .IsUnique()
            .HasFilter("\"ParentPieceId\" IS NOT NULL")
            .HasDatabaseName("IX_GarmentPieces_Parent_Seq");
        b.HasIndex(p => p.OrderId);

        b.HasOne(p => p.Order).WithMany().HasForeignKey(p => p.OrderId).OnDelete(DeleteBehavior.Restrict);
        b.HasOne(p => p.OrderItem).WithMany().HasForeignKey(p => p.OrderItemId).OnDelete(DeleteBehavior.SetNull);
        b.HasOne(p => p.ParentPiece).WithMany(p => p.Components).HasForeignKey(p => p.ParentPieceId).OnDelete(DeleteBehavior.Restrict);
    }
}

public class PieceEventConfiguration : IEntityTypeConfiguration<PieceEvent>
{
    public void Configure(EntityTypeBuilder<PieceEvent> b)
    {
        b.HasKey(e => e.Id);
        b.Property(e => e.Type).HasMaxLength(40).IsRequired();
        b.Property(e => e.Station).HasMaxLength(80);
        b.Property(e => e.Location).HasMaxLength(80);
        b.Property(e => e.Reason).HasMaxLength(500);
        b.Property(e => e.Details).HasMaxLength(2000);
        b.Property(e => e.EvidenceUrl).HasMaxLength(1000);
        b.Property(e => e.IdempotencyKey).HasMaxLength(100);
        b.HasIndex(e => e.IdempotencyKey).IsUnique().HasFilter("\"IdempotencyKey\" IS NOT NULL");
        b.HasIndex(e => new { e.PieceId, e.CreatedAt });
        b.HasIndex(e => e.OrderId);
        b.HasOne<GarmentPiece>().WithMany().HasForeignKey(e => e.PieceId).OnDelete(DeleteBehavior.Restrict);
    }
}

public class IntakeDiscrepancyConfiguration : IEntityTypeConfiguration<IntakeDiscrepancy>
{
    public void Configure(EntityTypeBuilder<IntakeDiscrepancy> b)
    {
        b.HasKey(d => d.Id);
        b.Property(d => d.ItemLabel).HasMaxLength(200).IsRequired();
        b.Property(d => d.Note).HasMaxLength(500);
        b.Property(d => d.Resolution).HasMaxLength(40);
        b.Property(d => d.ResolutionNote).HasMaxLength(500);
        b.HasIndex(d => new { d.OrderId, d.IsResolved });
        b.HasOne<Order>().WithMany().HasForeignKey(d => d.OrderId).OnDelete(DeleteBehavior.Restrict);
        b.HasOne<OrderItem>().WithMany().HasForeignKey(d => d.OrderItemId).OnDelete(DeleteBehavior.SetNull);
    }
}
