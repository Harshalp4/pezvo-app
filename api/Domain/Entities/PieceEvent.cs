namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

/// <summary>
/// Append-only history of everything that happened to a garment. Rows are
/// never updated or deleted; a correction is a new event. The piece's current
/// state is the result of these events (each mutation writes the event and
/// the new state in the same transaction).
/// </summary>
public class PieceEvent
{
    public Guid Id { get; set; }
    public Guid PieceId { get; set; }
    public Guid OrderId { get; set; }
    // Created, DetailsUpdated, PhotoAdded, ComponentAdded, TagPrinted,
    // TagPrintFailed, TagReprinted, TagVerified, Released, Voided, …
    public string Type { get; set; } = string.Empty;
    public PieceStage? FromStage { get; set; }
    public PieceStage? ToStage { get; set; }
    public Guid? ActorUserId { get; set; }
    public string? Station { get; set; }
    public string? Location { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow; // server time
    public DateTime? ClientAt { get; set; }
    public string? Reason { get; set; }
    public string? Details { get; set; }
    public string? EvidenceUrl { get; set; }
    // Unique when set: a retried request with the same key is a no-op.
    public string? IdempotencyKey { get; set; }
    public int? ReworkCycle { get; set; }
    // Reserved for process batches (next increment).
    public Guid? BatchId { get; set; }
}
