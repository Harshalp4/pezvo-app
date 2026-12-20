namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

/// <summary>
/// One physical garment inside an order. The billing line (OrderItem) keeps
/// the quantity and price; a line with Quantity 3 has exactly 3 active
/// top-level pieces. A set processed in parts (suit jacket + trousers) adds
/// component pieces under a parent; components don't count toward the line
/// quantity but each has its own tag.
///
/// MVP: one piece identity per order journey. A permanent, reusable garment
/// identity (same shirt across many orders) would be a separate entity that
/// pieces point at later; nothing here assumes it.
/// </summary>
public class GarmentPiece
{
    public Guid Id { get; set; }
    public Guid OrderId { get; set; }
    // Nullable + SET NULL: the existing items editor replaces billing lines
    // with new ids. Only voided pieces can ever lose their line (active pieces
    // block item edits), and they keep the snapshot below.
    public Guid? OrderItemId { get; set; }
    public Guid? ParentPieceId { get; set; }
    // 1..n within the line (top-level) or within the parent (components).
    public int Seq { get; set; }

    // Human-readable, globally unique, no customer data. E.g. "G-7KQ2M".
    public string PieceCode { get; set; } = string.Empty;

    // Snapshot of the billing line at creation.
    public string ServiceName { get; set; } = string.Empty;
    public string? GarmentTypeName { get; set; }
    public ServiceRoute Route { get; set; }
    // Care level of the line ("regular" | "premium" | "express"), printed on the tag.
    public string? CareLevelCode { get; set; }

    public string? Description { get; set; }
    public string? ComponentLabel { get; set; }
    public string? Colour { get; set; }
    public string? CareNotes { get; set; }
    public string? ConditionNotes { get; set; }
    public List<string> IntakePhotoUrls { get; set; } = new();

    public PieceStage Stage { get; set; } = PieceStage.Registered;
    public string? Location { get; set; }
    public bool IsOnHold { get; set; }
    public string? HoldReason { get; set; }
    public int ReworkCount { get; set; }

    public TagStatus TagStatus { get; set; } = TagStatus.NotPrinted;
    public int PrintCount { get; set; }
    public DateTime? TagVerifiedAt { get; set; }
    public Guid? TagVerifiedBy { get; set; }
    public DateTime? ReleasedAt { get; set; }
    // Outbound checks. Packed: scanned at the shop before the order is marked
    // Ready. HandedOver: scanned by the rider at the customer's door.
    public DateTime? PackedAt { get; set; }
    public Guid? PackedBy { get; set; }
    public DateTime? HandedOverAt { get; set; }
    public Guid? HandedOverBy { get; set; }
    // Checked by hand (tag couldn't be scanned): counts as packed / handed
    // over, but stays visible to the admin as "not scanned".
    public bool PackedManually { get; set; }
    public string? PackedManualReason { get; set; }
    public bool HandedOverManually { get; set; }
    public string? HandedOverManualReason { get; set; }

    // Missing: the garment can't be found. Open while MissingAt is set and
    // LostConfirmedAt is null; it no longer blocks packing or handover.
    // Found clears MissingAt (history stays in PieceEvents). An admin can
    // close it as lost with a resolution note (no money moves).
    public DateTime? MissingAt { get; set; }
    public Guid? MissingBy { get; set; }
    public string? MissingReason { get; set; }   // cant_find | damaged | customer_took | other
    public string? MissingNote { get; set; }
    public string? MissingPhotoUrl { get; set; }
    public DateTime? FoundAt { get; set; }
    public Guid? FoundBy { get; set; }
    public DateTime? LostConfirmedAt { get; set; }
    public Guid? LostConfirmedBy { get; set; }
    public string? LostResolution { get; set; }
    // Found after the order was delivered: keep it aside for a return trip.
    public bool ReturnPending { get; set; }

    public string? VoidReason { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public Guid? CreatedBy { get; set; }
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? LastEventAt { get; set; }
    public Guid? LastActorId { get; set; }

    // Postgres xmin — optimistic concurrency for every piece update.
    public uint Version { get; set; }

    public Order Order { get; set; } = null!;
    public OrderItem? OrderItem { get; set; }
    public GarmentPiece? ParentPiece { get; set; }
    public ICollection<GarmentPiece> Components { get; set; } = new List<GarmentPiece>();
}
