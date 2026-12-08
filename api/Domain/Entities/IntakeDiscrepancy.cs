namespace Pezvo.API.Domain.Entities;

/// <summary>
/// A difference between what the bill says and what arrived at the facility,
/// found during the garment count check. Never changes the bill by itself:
/// staff fix the bill through the existing items editor (which re-prices
/// with the usual rules) or record why the difference is acceptable.
/// </summary>
public class IntakeDiscrepancy
{
    public Guid Id { get; set; }
    public Guid OrderId { get; set; }
    public Guid? OrderItemId { get; set; }
    public string ItemLabel { get; set; } = string.Empty;
    public int Booked { get; set; }
    public int Received { get; set; }
    public string? Note { get; set; }
    public bool IsResolved { get; set; }
    // bill_updated | set_aside | recount_matched | other
    public string? Resolution { get; set; }
    public string? ResolutionNote { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public Guid? CreatedBy { get; set; }
    public DateTime? ResolvedAt { get; set; }
    public Guid? ResolvedBy { get; set; }
}
