namespace Pezvo.API.Application.Services.Garments;

using Microsoft.EntityFrameworkCore;
using Npgsql;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Garment-level tracking: piece generation at intake, tag printing records,
/// tag verification by scan, release into processing, typed scan lookup, and
/// the gates every legacy order-status path must pass for enrolled orders.
///
/// Rules live here (not in the app) and every mutation writes its event and
/// the new piece state in one SaveChanges, so the event history and the
/// current state can't drift apart.
/// </summary>
public interface IGarmentService
{
    Task<string> GetModeAsync();
    Task<Result<GarmentOrderDto>> GetOrderAsync(Guid orderId);
    Task<Result<GarmentOrderDto>> RecordCountAsync(Guid orderId, Guid actor, CountCheckRequest req);
    Task<Result<GarmentOrderDto>> ResolveDiscrepancyAsync(Guid discrepancyId, Guid actor, ResolveDiscrepancyRequest req);
    Task<Result<GarmentOrderDto>> GenerateAsync(Guid orderId, Guid actor);
    Task<Result<PieceDto>> UpdateDetailsAsync(Guid pieceId, Guid actor, UpdatePieceRequest req);
    Task<Result<PieceDto>> AddComponentAsync(Guid pieceId, Guid actor, AddComponentRequest req);
    Task<Result<PieceDto>> VoidAsync(Guid pieceId, Guid actor, VoidPieceRequest req);
    Task<Result<PieceDto>> AddPhotoAsync(Guid pieceId, Guid actor, string url);
    Task<Result<List<PieceDto>>> RecordPrintAsync(Guid actor, RecordPrintRequest req, string? idempotencyKey);
    Task<Result<VerifyTagResultDto>> VerifyTagAsync(Guid orderId, Guid actor, VerifyTagRequest req, string? idempotencyKey);
    Task<Result<(GarmentOrderDto Order, bool OrderMovedToFacility)>> ReleaseAsync(Guid orderId, Guid actor);
    Task<Result<ScanResultDto>> ScanAsync(string? code, Guid? actor = null);
    Task<Result<PieceDetailDto>> GetPieceAsync(Guid pieceId);
    Task<Guid> OrderOwnerAsync(Guid orderId);

    /// <summary>Block legacy accept-intake for enrolled (or must-enrol) orders.</summary>
    Task<string?> IntakeBlockAsync(Order order);
    /// <summary>Block Washing/Ironing stage moves until every piece is released.</summary>
    Task<string?> ProcessingBlockAsync(Order order);
    /// <summary>Block Ready / dispatch / out-for-delivery until the garment rules pass.</summary>
    Task<string?> ReadyBlockAsync(Order order);
    /// <summary>Block replacing billing lines once active tags exist.</summary>
    Task<string?> ItemsEditBlockAsync(Guid orderId);

    // ── Outbound checks ────────────────────────────────────────────────────
    /// <summary>Rider handover check: off | optional | required.</summary>
    Task<string> GetHandoverModeAsync();
    /// <summary>Garments to scan for the pack (shop) or handover (rider) check.</summary>
    Task<CheckListDto?> GetCheckListAsync(Guid orderId, bool handover);
    /// <summary>Scan one tag for the pack (shop) or handover (rider) check.</summary>
    Task<Result<CheckScanResultDto>> CheckScanAsync(Guid orderId, Guid actor, string? code, bool handover);
    /// <summary>Block moving into Ready until every garment was pack-scanned.</summary>
    Task<string?> PackBlockAsync(Order order);
    /// <summary>Block closing a delivery when the handover check is required and incomplete.</summary>
    Task<string?> HandoverBlockAsync(Order order);

    // ── Can't scan / missing / found ───────────────────────────────────────
    /// <summary>Pack (shop) or hand over (rider) one garment without a scan; reason required.</summary>
    Task<Result<CheckScanResultDto>> ManualCheckAsync(Guid orderId, Guid pieceId, Guid actor, string? reason, bool handover);
    /// <summary>Mark a garment missing. It stops blocking Ready / handover; operators and admins get a loud alert.</summary>
    Task<Result<PieceDto>> MarkMissingAsync(Guid pieceId, Guid actor, MarkMissingRequest req);
    Task<Result<PieceDto>> SetMissingPhotoAsync(Guid pieceId, Guid actor, string url);
    /// <summary>A missing garment turned up (button or scan of its tag).</summary>
    Task<Result<FoundResultDto>> MarkFoundAsync(Guid pieceId, Guid actor, string? note, string? where = null);
    /// <summary>Admin only: close a missing garment as lost, with a resolution note (no money moves).</summary>
    Task<Result<PieceDto>> ConfirmLostAsync(Guid pieceId, Guid actor, string? resolution);
    /// <summary>A garment found after delivery went back to the customer.</summary>
    Task<Result<PieceDto>> MarkReturnedAsync(Guid pieceId, Guid actor);
    Task<Result<BagLabelDto>> GetBagLabelAsync(Guid orderId);
    Task<List<MissingItemDto>> GetMissingItemsAsync();
}

public class GarmentService : IGarmentService
{
    public const string ModeKey = "garment_tracking_mode";
    private readonly AppDbContext _db;
    private readonly Application.Interfaces.INotificationService? _notify;

    public GarmentService(AppDbContext db, Application.Interfaces.INotificationService? notify = null)
    {
        _db = db;
        _notify = notify;
    }

    /// <summary>Source of new human piece codes. Replaceable in tests to
    /// force clashes.</summary>
    public Func<string> CodeGenerator { get; init; } = PieceCodes.NewPieceCode;

    /// <summary>Fresh codes tried per clashing piece before giving up.</summary>
    internal const int MaxCodeAttempts = 20;
    internal const string CodeClashMessage =
        "Could not make unique tag codes right now. Nothing was created; please try again.";

    // ── Config ──────────────────────────────────────────────────────────────
    public async Task<string> GetModeAsync()
    {
        var v = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == ModeKey && c.IsActive)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        v = (v ?? "").Trim().ToLowerInvariant();
        return v is "optional" or "required" ? v : "off";
    }

    private static string? EnrolBlock(Order o, string mode)
    {
        if (o.GarmentTrackingEnabled) return null;
        if (mode == "off") return "Garment tags are switched off (Admin → Settings → Garment barcode tags).";
        if (o.Status == OrderStatus.PickedUp) return null;
        if (o.Status == OrderStatus.InProcess &&
            (string.IsNullOrEmpty(o.FacilityStage) || o.FacilityStage == "AtFacility")) return null;
        return $"This order is already past intake ({o.Status}). It stays on the normal flow.";
    }

    // ── Read ────────────────────────────────────────────────────────────────
    public async Task<Result<GarmentOrderDto>> GetOrderAsync(Guid orderId)
    {
        var order = await _db.Orders.AsNoTracking().Include(o => o.Items)
            .FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<GarmentOrderDto>.NotFound("Order not found");
        return Result<GarmentOrderDto>.Success(await BuildOrderDtoAsync(order));
    }

    private async Task<GarmentOrderDto> BuildOrderDtoAsync(Order order)
    {
        var mode = await GetModeAsync();
        var pieces = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == order.Id)
            .OrderBy(p => p.CreatedAt).ThenBy(p => p.Seq)
            .ToListAsync();
        var discrepancies = await _db.IntakeDiscrepancies.AsNoTracking()
            .Where(d => d.OrderId == order.Id)
            .OrderBy(d => d.CreatedAt)
            .ToListAsync();
        var categories = await ServiceCategoriesAsync(order.Items.Select(i => i.ServiceId));
        var names = await ActorNamesAsync(pieces.SelectMany(p => new[] { p.LastActorId, p.PackedBy, p.HandedOverBy, p.MissingBy, p.FoundBy }));

        var lines = order.Items.OrderBy(i => i.CreatedAt).Select(i => new GarmentLineDto(
            i.Id, LineLabel(i), i.ServiceName,
            ServiceRoutes.Label(ServiceRoutes.RouteFor(i.ServiceName, categories.GetValueOrDefault(i.ServiceId))),
            i.Quantity,
            pieces.Count(p => p.OrderItemId == i.Id && p.ParentPieceId == null && p.Stage != PieceStage.Voided),
            i.ServiceId, i.GarmentTypeId, i.ServiceTreatmentId, i.GarmentTypeName, i.PricePerPiece,
            i.CareLevelCode))
            .ToList();

        var active = pieces.Where(p => p.Stage != PieceStage.Voided).ToList();
        var summary = new GarmentSummaryDto(
            order.Items.Sum(i => i.Quantity),
            active.Count,
            active.Count(p => p.TagStatus != TagStatus.NotPrinted),
            active.Count(p => p.TagStatus == TagStatus.Verified),
            active.Count(p => p.Stage != PieceStage.Registered),
            active.Count(p => p.IsOnHold),
            pieces.Count - active.Count,
            active.Count(p => p.PackedAt != null),
            active.Count(p => p.HandedOverAt != null),
            active.Count(IsOpenMissing),
            active.Count(p => p.LostConfirmedAt != null),
            active.Count(p => p.ReturnPending),
            active.Count(p => p.PackedManually && p.PackedAt != null));

        var enrolBlock = EnrolBlock(order, mode);
        var blockers = ReleaseBlockers(order, lines, active, discrepancies);

        return new GarmentOrderDto(
            order.Id, order.OrderNumber, order.Status.ToString(), order.FacilityStage,
            mode, order.GarmentTrackingEnabled, enrolBlock == null, enrolBlock,
            order.IsAwaitingCount, order.GarmentCountCheckedAt,
            lines,
            discrepancies.Select(ToDto).ToList(),
            pieces.Select(p => ToDto(p, order.OrderNumber, names)).ToList(),
            summary,
            blockers,
            blockers.Count == 0);
    }

    private static List<string> ReleaseBlockers(Order order, List<GarmentLineDto> lines,
        List<GarmentPiece> active, List<IntakeDiscrepancy> discrepancies)
    {
        var b = new List<string>();
        if (!order.GarmentTrackingEnabled) { b.Add("Generate garment tags first."); return b; }
        if (order.GarmentCountCheckedAt == null) b.Add("Confirm the received counts.");
        var open = discrepancies.Count(d => !d.IsResolved);
        if (open > 0) b.Add($"{open} count difference{(open == 1 ? "" : "s")} to resolve.");
        foreach (var l in lines.Where(l => l.ActivePieces != l.Quantity))
            b.Add($"{l.Label}: {l.ActivePieces} tag{(l.ActivePieces == 1 ? "" : "s")} for quantity {l.Quantity}.");
        var registered = active.Where(p => p.Stage == PieceStage.Registered).ToList();
        if (active.Count > 0 && registered.Count == 0) { b.Add("Already released into processing."); return b; }
        var unverified = registered.Count(p => p.TagStatus != TagStatus.Verified && !HeldBack(p));
        if (unverified > 0) b.Add($"{unverified} tag{(unverified == 1 ? "" : "s")} not scanned yet.");
        var held = active.Count(p => p.IsOnHold && !HeldBack(p));
        if (held > 0) b.Add($"{held} garment{(held == 1 ? " is" : "s are")} on hold.");
        return b;
    }

    // ── Count check ─────────────────────────────────────────────────────────
    public async Task<Result<GarmentOrderDto>> RecordCountAsync(Guid orderId, Guid actor, CountCheckRequest req)
    {
        var order = await _db.Orders.Include(o => o.Items).FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<GarmentOrderDto>.NotFound("Order not found");
        var block = EnrolBlock(order, await GetModeAsync());
        if (block != null) return Result<GarmentOrderDto>.Failure(block);
        if (order.IsAwaitingCount || order.Items.Count == 0)
            return Result<GarmentOrderDto>.Failure("Add the items to the order first (Count and add items).");
        if (await _db.GarmentPieces.AnyAsync(p => p.OrderId == orderId && p.Stage != PieceStage.Registered && p.Stage != PieceStage.Voided))
            return Result<GarmentOrderDto>.Failure("Garments are already in processing; the intake count is closed.");

        var byItem = (req.Lines ?? new()).GroupBy(l => l.OrderItemId).ToDictionary(g => g.Key, g => g.Last().Received);
        if (order.Items.Any(i => !byItem.ContainsKey(i.Id)) || byItem.Keys.Any(k => order.Items.All(i => i.Id != k)))
            return Result<GarmentOrderDto>.Failure("Enter a received count for every item line.");
        if (byItem.Values.Any(v => v < 0 || v > 500))
            return Result<GarmentOrderDto>.Failure("Received counts must be between 0 and 500.");

        var now = DateTime.UtcNow;
        var open = await _db.IntakeDiscrepancies.Where(d => d.OrderId == orderId && !d.IsResolved).ToListAsync();
        var mismatched = order.Items.Where(i => byItem[i.Id] != i.Quantity).ToList();
        if (mismatched.Count == 0)
        {
            foreach (var d in open)
            {
                d.IsResolved = true; d.Resolution = "recount_matched"; d.ResolvedAt = now; d.ResolvedBy = actor;
                d.ResolutionNote ??= "Recount matched the bill.";
            }
        }
        else
        {
            foreach (var i in mismatched)
            {
                // Same difference already open → don't log it twice.
                if (open.Any(d => d.OrderItemId == i.Id && d.Booked == i.Quantity && d.Received == byItem[i.Id])) continue;
                _db.IntakeDiscrepancies.Add(new IntakeDiscrepancy
                {
                    Id = Guid.NewGuid(), OrderId = orderId, OrderItemId = i.Id, ItemLabel = LineLabel(i),
                    Booked = i.Quantity, Received = byItem[i.Id], Note = Trim(req.Note, 500),
                    CreatedAt = now, CreatedBy = actor,
                });
            }
        }
        order.GarmentCountCheckedAt = now;
        order.GarmentCountCheckedBy = actor;
        await _db.SaveChangesAsync();
        return await GetOrderAsync(orderId);
    }

    public async Task<Result<GarmentOrderDto>> ResolveDiscrepancyAsync(Guid discrepancyId, Guid actor, ResolveDiscrepancyRequest req)
    {
        var d = await _db.IntakeDiscrepancies.FirstOrDefaultAsync(x => x.Id == discrepancyId);
        if (d == null) return Result<GarmentOrderDto>.NotFound("Difference not found");
        var resolution = (req.Resolution ?? "").Trim().ToLowerInvariant();
        if (resolution is not ("bill_updated" or "set_aside" or "other"))
            return Result<GarmentOrderDto>.Failure("Choose how it was resolved: bill_updated, set_aside or other.");
        var note = Trim(req.Note, 500);
        if (string.IsNullOrWhiteSpace(note)) return Result<GarmentOrderDto>.Failure("A note is required.");
        if (!d.IsResolved)
        {
            d.IsResolved = true; d.Resolution = resolution; d.ResolutionNote = note;
            d.ResolvedAt = DateTime.UtcNow; d.ResolvedBy = actor;
            await _db.SaveChangesAsync();
        }
        return await GetOrderAsync(d.OrderId);
    }

    // ── Generate ────────────────────────────────────────────────────────────
    public async Task<Result<GarmentOrderDto>> GenerateAsync(Guid orderId, Guid actor)
    {
        var order = await _db.Orders.Include(o => o.Items).FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<GarmentOrderDto>.NotFound("Order not found");
        var block = EnrolBlock(order, await GetModeAsync());
        if (block != null) return Result<GarmentOrderDto>.Failure(block);
        if (order.IsAwaitingCount || order.Items.Count == 0)
            return Result<GarmentOrderDto>.Failure("Add the items to the order first (Count and add items).");
        if (order.GarmentCountCheckedAt == null)
            return Result<GarmentOrderDto>.Failure("Confirm the received counts before generating tags.");
        if (await _db.IntakeDiscrepancies.AnyAsync(d => d.OrderId == orderId && !d.IsResolved))
            return Result<GarmentOrderDto>.Failure("Resolve the count differences before generating tags.");

        var categories = await ServiceCategoriesAsync(order.Items.Select(i => i.ServiceId));
        var existing = await _db.GarmentPieces
            .Where(p => p.OrderId == orderId && p.ParentPieceId == null)
            .Select(p => new { p.OrderItemId, p.Seq, p.Stage })
            .ToListAsync();

        var now = DateTime.UtcNow;
        var created = new List<GarmentPiece>();
        foreach (var item in order.Items.OrderBy(i => i.CreatedAt))
        {
            var mine = existing.Where(e => e.OrderItemId == item.Id).ToList();
            var activeCount = mine.Count(e => e.Stage != PieceStage.Voided);
            if (activeCount > item.Quantity)
                return Result<GarmentOrderDto>.Failure(
                    $"{LineLabel(item)} has {activeCount} tags for quantity {item.Quantity}. Void the extra tag first.");
            var seq = mine.Count == 0 ? 0 : mine.Max(e => e.Seq);
            var route = ServiceRoutes.RouteFor(item.ServiceName, categories.GetValueOrDefault(item.ServiceId));
            for (var n = activeCount; n < item.Quantity; n++)
            {
                created.Add(new GarmentPiece
                {
                    Id = Guid.NewGuid(), OrderId = order.Id, OrderItemId = item.Id, Seq = ++seq,
                    PieceCode = CodeGenerator(),
                    ServiceName = item.ServiceName, GarmentTypeName = item.GarmentTypeName, Route = route,
                    CareLevelCode = item.CareLevelCode,
                    Description = item.GarmentTypeName ?? item.ServiceName,
                    Stage = PieceStage.Registered, Location = "Facility intake",
                    CreatedAt = now, CreatedBy = actor, UpdatedAt = now, LastEventAt = now, LastActorId = actor,
                });
            }
        }

        if (created.Count == 0 && order.GarmentTrackingEnabled)
            return Result<GarmentOrderDto>.Success(await BuildOrderDtoAsync(order)); // nothing to do: idempotent

        if (!await EnsureUniqueCodesAsync(created))
            return Result<GarmentOrderDto>.Failure(CodeClashMessage, 409);
        order.GarmentTrackingEnabled = true;
        order.UpdatedAt = now;
        foreach (var p in created)
        {
            _db.GarmentPieces.Add(p);
            _db.PieceEvents.Add(NewEvent(p, "Created", actor, now, null, PieceStage.Registered,
                details: $"{p.Description} · {ServiceRoutes.Label(p.Route)}"));
        }

        try
        {
            await _db.SaveChangesAsync();
        }
        catch (DbUpdateException ex) when (IsUniqueViolation(ex))
        {
            // Either a concurrent/retried request created these pieces first
            // (unique line+seq index), or a code was taken between our check
            // and the insert (unique code index). Success only if every line
            // really has its tags now; never report tags that don't exist.
            _db.ChangeTracker.Clear();
            var now2 = await GetOrderAsync(orderId);
            if (now2.IsSuccess && now2.Value!.Enrolled && now2.Value.Lines.All(l => l.ActivePieces >= l.Quantity))
                return now2;
            return Result<GarmentOrderDto>.Failure(CodeClashMessage, 409);
        }
        return await GetOrderAsync(orderId);
    }

    /// <summary>
    /// Gives every new piece a code that is unused in the DB and unique in
    /// the batch. False if clashes remain after <see cref="MaxCodeAttempts"/>
    /// rounds — the caller must fail rather than save (the unique index would
    /// reject it anyway).
    /// </summary>
    private async Task<bool> EnsureUniqueCodesAsync(List<GarmentPiece> pieces)
    {
        for (var attempt = 0; attempt < MaxCodeAttempts; attempt++)
        {
            var codes = pieces.Select(p => p.PieceCode).ToList();
            var taken = await _db.GarmentPieces.Where(p => codes.Contains(p.PieceCode)).Select(p => p.PieceCode).ToListAsync();
            var clash = taken.ToHashSet();
            // Keep the first of any in-batch duplicate, regenerate the rest.
            var seen = new HashSet<string>();
            var toFix = pieces.Where(p => clash.Contains(p.PieceCode) || !seen.Add(p.PieceCode)).ToList();
            if (toFix.Count == 0) return true;
            foreach (var p in toFix) p.PieceCode = CodeGenerator();
        }
        return false;
    }

    // ── Piece edits ─────────────────────────────────────────────────────────
    public async Task<Result<PieceDto>> UpdateDetailsAsync(Guid pieceId, Guid actor, UpdatePieceRequest req)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.Stage == PieceStage.Voided) return Result<PieceDto>.Failure("This tag was voided.");
        var changes = new List<string>();
        void Set(string label, string? value, int max, Func<string?> get, Action<string?> set)
        {
            if (value == null) return; // not sent → unchanged
            var v = Trim(value, max);
            if (string.IsNullOrWhiteSpace(v)) v = null;
            if (v == get()) return;
            set(v); changes.Add($"{label}: {v ?? "—"}");
        }
        Set("Description", req.Description, 120, () => p.Description, v => p.Description = v);
        Set("Colour", req.Colour, 40, () => p.Colour, v => p.Colour = v);
        Set("Care", req.CareNotes, 500, () => p.CareNotes, v => p.CareNotes = v);
        Set("Condition", req.ConditionNotes, 500, () => p.ConditionNotes, v => p.ConditionNotes = v);
        if (changes.Count > 0)
        {
            var now = DateTime.UtcNow;
            Touch(p, actor, now);
            _db.PieceEvents.Add(NewEvent(p, "DetailsUpdated", actor, now, null, null, details: string.Join("; ", changes)));
            var r = await SaveWithConcurrencyAsync<PieceDto>();
            if (r != null) return r;
        }
        return Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<PieceDto>> AddPhotoAsync(Guid pieceId, Guid actor, string url)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.Stage == PieceStage.Voided) return Result<PieceDto>.Failure("This tag was voided.");
        if (p.IntakePhotoUrls.Count >= 6) return Result<PieceDto>.Failure("A garment can have up to 6 photos.");
        var now = DateTime.UtcNow;
        p.IntakePhotoUrls = p.IntakePhotoUrls.Append(url).ToList();
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "PhotoAdded", actor, now, null, null, evidence: url));
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        return r ?? Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<PieceDto>> AddComponentAsync(Guid pieceId, Guid actor, AddComponentRequest req)
    {
        var parent = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (parent == null) return Result<PieceDto>.NotFound("Garment not found");
        if (parent.ParentPieceId != null) return Result<PieceDto>.Failure("Add parts to the main garment, not to a part.");
        if (parent.Stage != PieceStage.Registered)
            return Result<PieceDto>.Failure("Parts can only be added at intake, before release.");
        var label = Trim(req.Label, 60);
        if (string.IsNullOrWhiteSpace(label)) return Result<PieceDto>.Failure("Name the part, e.g. Trousers.");

        var maxSeq = await _db.GarmentPieces.Where(c => c.ParentPieceId == parent.Id).Select(c => (int?)c.Seq).MaxAsync() ?? 0;
        var now = DateTime.UtcNow;
        var child = new GarmentPiece
        {
            Id = Guid.NewGuid(), OrderId = parent.OrderId, OrderItemId = parent.OrderItemId, ParentPieceId = parent.Id,
            Seq = maxSeq + 1, PieceCode = CodeGenerator(),
            ServiceName = parent.ServiceName, GarmentTypeName = parent.GarmentTypeName, Route = parent.Route,
            CareLevelCode = parent.CareLevelCode,
            Description = $"{parent.Description} – {label}", ComponentLabel = label, Colour = parent.Colour,
            Stage = PieceStage.Registered, Location = parent.Location,
            CreatedAt = now, CreatedBy = actor, UpdatedAt = now, LastEventAt = now, LastActorId = actor,
        };
        if (!await EnsureUniqueCodesAsync(new List<GarmentPiece> { child }))
            return Result<PieceDto>.Failure(CodeClashMessage, 409);
        _db.GarmentPieces.Add(child);
        _db.PieceEvents.Add(NewEvent(child, "Created", actor, now, null, PieceStage.Registered, details: $"Part of {parent.PieceCode}: {label}"));
        _db.PieceEvents.Add(NewEvent(parent, "ComponentAdded", actor, now, null, null, details: $"{child.PieceCode} {label}"));
        Touch(parent, actor, now);
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateException ex) when (IsUniqueViolation(ex))
        {
            return Result<PieceDto>.Failure("Someone added a part at the same moment. Refresh and try again.", 409);
        }
        return Result<PieceDto>.Success(await PieceDtoAsync(child.Id));
    }

    public async Task<Result<PieceDto>> VoidAsync(Guid pieceId, Guid actor, VoidPieceRequest req)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.Stage == PieceStage.Voided) return Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
        if (p.Stage != PieceStage.Registered)
            return Result<PieceDto>.Failure("Garments already in processing can't be voided. Use a hold instead.");
        var reason = Trim(req.Reason, 300);
        if (string.IsNullOrWhiteSpace(reason)) return Result<PieceDto>.Failure("A reason is required.");

        var now = DateTime.UtcNow;
        var targets = new List<GarmentPiece> { p };
        targets.AddRange(await _db.GarmentPieces.Where(c => c.ParentPieceId == p.Id && c.Stage != PieceStage.Voided).ToListAsync());
        foreach (var t in targets)
        {
            var from = t.Stage;
            t.Stage = PieceStage.Voided; t.VoidReason = reason;
            Touch(t, actor, now);
            _db.PieceEvents.Add(NewEvent(t, "Voided", actor, now, from, PieceStage.Voided, reason: reason));
        }
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        return r ?? Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    // ── Printing ────────────────────────────────────────────────────────────
    public async Task<Result<List<PieceDto>>> RecordPrintAsync(Guid actor, RecordPrintRequest req, string? idempotencyKey)
    {
        var ids = (req.PieceIds ?? new()).Distinct().ToList();
        if (ids.Count == 0) return Result<List<PieceDto>>.Failure("Choose at least one garment.");
        if (ids.Count > 200) return Result<List<PieceDto>>.Failure("Print at most 200 tags at a time.");
        var outcome = (req.Outcome ?? "").Trim().ToLowerInvariant();
        if (outcome is not ("submitted" or "failed"))
            return Result<List<PieceDto>>.Failure("Outcome must be 'submitted' or 'failed'.");
        var adapter = Trim(req.Adapter, 40) ?? "unknown";

        var pieces = await _db.GarmentPieces.Where(p => ids.Contains(p.Id)).ToListAsync();
        if (pieces.Count != ids.Count) return Result<List<PieceDto>>.NotFound("Some garments were not found.");
        if (pieces.Any(p => p.Stage == PieceStage.Voided)) return Result<List<PieceDto>>.Failure("A voided tag can't be printed.");
        // Keys already recorded = a retried request; those pieces are skipped
        // before any other rule, so a retry is never mistaken for a reprint.
        var keys = idempotencyKey == null ? new HashSet<string>() :
            (await _db.PieceEvents.Where(e => e.IdempotencyKey != null && e.IdempotencyKey.StartsWith(idempotencyKey + ":"))
                .Select(e => e.IdempotencyKey!).ToListAsync()).ToHashSet();
        bool Done(GarmentPiece p) => idempotencyKey != null && keys.Contains($"{idempotencyKey}:{p.Id:N}");

        var reason = Trim(req.Reason, 300);
        if (outcome == "submitted" && pieces.Any(p => !Done(p) && p.PrintCount > 0) && string.IsNullOrWhiteSpace(reason))
            return Result<List<PieceDto>>.Failure("Give a reason for the reprint (lost, damaged, unreadable…).");

        var now = DateTime.UtcNow;
        foreach (var p in pieces)
        {
            if (Done(p)) continue; // retried request: already recorded
            var key = idempotencyKey == null ? null : $"{idempotencyKey}:{p.Id:N}";
            if (outcome == "failed")
            {
                _db.PieceEvents.Add(NewEvent(p, "TagPrintFailed", actor, now, null, null,
                    details: $"{adapter}: {Trim(req.Error, 400) ?? "print failed"}", key: key));
                continue;
            }
            var reprint = p.PrintCount > 0;
            p.PrintCount++;
            // A reprinted label replaces a lost/damaged one: it must be scanned
            // again once attached before the garment can be Ready.
            if (reprint || p.TagStatus == TagStatus.NotPrinted) p.TagStatus = TagStatus.Printed;
            Touch(p, actor, now);
            _db.PieceEvents.Add(NewEvent(p, reprint ? "TagReprinted" : "TagPrinted", actor, now, null, null,
                reason: reprint ? reason : null, details: $"Sent to {adapter}. Not proof of a physical label.", key: key));
        }
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateException ex) when (IsUniqueViolation(ex)) { _db.ChangeTracker.Clear(); }
        catch (DbUpdateConcurrencyException) { return Result<List<PieceDto>>.Failure("A garment changed meanwhile. Refresh and try again.", 409); }

        var list = new List<PieceDto>();
        foreach (var id in ids) list.Add(await PieceDtoAsync(id));
        return Result<List<PieceDto>>.Success(list);
    }

    // ── Verify attached tag ─────────────────────────────────────────────────
    public async Task<Result<VerifyTagResultDto>> VerifyTagAsync(Guid orderId, Guid actor, VerifyTagRequest req, string? idempotencyKey)
    {
        var order = await _db.Orders.AsNoTracking().FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<VerifyTagResultDto>.NotFound("Order not found");

        var target = PieceCodes.Parse(req.Code);
        if (target.Kind != ScanKind.Piece)
            return await Ok(target.Kind == ScanKind.Order ? "not_a_tag" : "invalid",
                target.IsBagLabel ? PieceCodes.BagLabelMessage
                : target.Kind == ScanKind.Order ? "That's an order number, not a garment tag." : target.Message!);

        var p = await FindPieceAsync(target);
        if (p == null) return await Ok("not_found", "No garment has this tag. Check the code or reprint.");
        // A missing garment turned up: restore it wherever it was scanned.
        var foundMsg = await RecoverIfMissingAsync(p, actor, "intake scan");
        if (p.OrderId != orderId)
        {
            if (foundMsg != null) return await Ok("wrong_order", foundMsg + " Keep it out of this order.", p.Id);
            var other = await _db.Orders.AsNoTracking().Where(o => o.Id == p.OrderId).Select(o => o.OrderNumber).FirstOrDefaultAsync();
            return await Ok("wrong_order", $"Wrong order: tag {p.PieceCode} belongs to #{other}.", p.Id);
        }
        if (p.Stage == PieceStage.Voided) return await Ok("voided", $"Tag {p.PieceCode} was voided. Remove it from the garment.", p.Id);
        if (p.TagStatus == TagStatus.Verified)
            return await Ok("already", foundMsg ?? $"{p.PieceCode} was already verified.", p.Id, withOrder: true);
        if (idempotencyKey != null && await _db.PieceEvents.AnyAsync(e => e.IdempotencyKey == idempotencyKey))
            return await Ok("already", $"{p.PieceCode} was already verified.", p.Id, withOrder: true);

        var now = DateTime.UtcNow;
        p.TagStatus = TagStatus.Verified;
        p.TagVerifiedAt = now;
        p.TagVerifiedBy = actor;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "TagVerified", actor, now, null, null, key: idempotencyKey, clientAt: req.ClientAt,
            details: "Attached tag scanned."));
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateException ex) when (IsUniqueViolation(ex) || ex is DbUpdateConcurrencyException)
        {
            _db.ChangeTracker.Clear();
            return await Ok("already", "This tag was verified at the same moment on another device.", p.Id, withOrder: true);
        }
        return await Ok("verified", foundMsg != null ? $"{foundMsg} {p.PieceCode} verified." : $"{p.PieceCode} verified.", p.Id, withOrder: true);

        async Task<Result<VerifyTagResultDto>> Ok(string outcome, string message, Guid? pieceId = null, bool withOrder = false)
        {
            var piece = pieceId == null ? null : await PieceDtoAsync(pieceId.Value);
            GarmentOrderDto? o = null;
            if (withOrder) { var r = await GetOrderAsync(orderId); o = r.Value; }
            return Result<VerifyTagResultDto>.Success(new VerifyTagResultDto(outcome, message, piece, o));
        }
    }

    // ── Release into processing ─────────────────────────────────────────────
    public async Task<Result<(GarmentOrderDto Order, bool OrderMovedToFacility)>> ReleaseAsync(Guid orderId, Guid actor)
    {
        await using var tx = await _db.Database.BeginTransactionAsync();
        var order = await _db.Orders.Include(o => o.Items).FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<(GarmentOrderDto, bool)>.NotFound("Order not found");
        var dto = await BuildOrderDtoAsync(order);
        if (!dto.CanRelease) return Result<(GarmentOrderDto, bool)>.Failure(string.Join(" ", dto.ReleaseBlockers));

        var moveOrder = order.Status == OrderStatus.PickedUp;
        if (moveOrder)
        {
            // Same precondition as the legacy accept-intake: the rider drop
            // handshake must be done before the facility owns the bag.
            var dropped = await _db.OrderAssignments.AnyAsync(a => a.OrderId == order.Id
                && a.Type == AssignmentType.Pickup && a.Status == AssignmentStatus.ReceivedAtFacility);
            if (!dropped) return Result<(GarmentOrderDto, bool)>.Failure("Verify the rider drop code before releasing.");
        }

        var now = DateTime.UtcNow;
        var pieces = await _db.GarmentPieces.Where(p => p.OrderId == orderId && p.Stage == PieceStage.Registered).ToListAsync();
        foreach (var p in pieces)
        {
            p.Stage = PieceStage.Received; p.ReleasedAt = now; p.Location = "Facility · received";
            Touch(p, actor, now);
            _db.PieceEvents.Add(NewEvent(p, "Released", actor, now, PieceStage.Registered, PieceStage.Received,
                details: "Identity verified; released into processing."));
        }
        if (moveOrder)
        {
            order.Status = OrderStatus.InProcess;
            order.FacilityStage = "AtFacility";
            order.FacilityReceivedAt ??= now;
        }
        order.UpdatedAt = now;
        try { await _db.SaveChangesAsync(); await tx.CommitAsync(); }
        catch (DbUpdateConcurrencyException)
        {
            await tx.RollbackAsync();
            return Result<(GarmentOrderDto, bool)>.Failure("Garments changed meanwhile. Refresh and try again.", 409);
        }
        _db.ChangeTracker.Clear();
        var after = await GetOrderAsync(orderId);
        return Result<(GarmentOrderDto, bool)>.Success((after.Value!, moveOrder));
    }

    // ── Scan lookup ─────────────────────────────────────────────────────────
    public async Task<Result<ScanResultDto>> ScanAsync(string? code, Guid? actor = null)
    {
        var t = PieceCodes.Parse(code);
        switch (t.Kind)
        {
            case ScanKind.Invalid: return Result<ScanResultDto>.Success(new("invalid", t.Message!));
            case ScanKind.Unsupported: return Result<ScanResultDto>.Success(new("unsupported", t.Message!));
            case ScanKind.Piece:
                var p = await FindPieceAsync(t);
                if (p == null) return Result<ScanResultDto>.Success(new("not_found", "No garment has this tag."));
                var found = actor is Guid a ? await RecoverIfMissingAsync(p, a, "scan") : null;
                return Result<ScanResultDto>.Success(
                    new("piece", found ?? p.PieceCode, await PieceDtoAsync(p.Id), p.OrderId));
            case ScanKind.Order when t.OrderId is Guid bagOrderId:
                var bag = await _db.Orders.AsNoTracking().Where(x => x.Id == bagOrderId)
                    .Select(x => new { x.Id, x.OrderNumber }).FirstOrDefaultAsync();
                return Result<ScanResultDto>.Success(bag == null
                    ? new("not_found", "No order has this bag label.")
                    : new("order", bag.OrderNumber, null, bag.Id, bag.OrderNumber));
            default:
                var o = await _db.Orders.AsNoTracking().Where(x => x.OrderNumber.ToUpper() == t.OrderNumber)
                    .Select(x => new { x.Id, x.OrderNumber }).FirstOrDefaultAsync();
                return Result<ScanResultDto>.Success(o == null
                    ? new("not_found", $"No order {t.OrderNumber}.")
                    : new("order", o.OrderNumber, null, o.Id, o.OrderNumber));
        }
    }

    public async Task<Result<PieceDetailDto>> GetPieceAsync(Guid pieceId)
    {
        if (!await _db.GarmentPieces.AnyAsync(p => p.Id == pieceId)) return Result<PieceDetailDto>.NotFound("Garment not found");
        var events = await _db.PieceEvents.AsNoTracking().Where(e => e.PieceId == pieceId)
            .OrderByDescending(e => e.CreatedAt).Take(200).ToListAsync();
        var names = await ActorNamesAsync(events.Select(e => e.ActorUserId));
        var componentIds = await _db.GarmentPieces.Where(c => c.ParentPieceId == pieceId).OrderBy(c => c.Seq).Select(c => c.Id).ToListAsync();
        var components = new List<PieceDto>();
        foreach (var id in componentIds) components.Add(await PieceDtoAsync(id));
        return Result<PieceDetailDto>.Success(new PieceDetailDto(
            await PieceDtoAsync(pieceId),
            events.Select(e => new PieceEventDto(e.Id, e.Type, e.FromStage?.ToString(), e.ToStage?.ToString(),
                e.ActorUserId is Guid a ? names.GetValueOrDefault(a) : null, e.Station, e.Location, e.CreatedAt,
                e.ClientAt, e.Reason, e.Details, e.ReworkCycle)).ToList(),
            components));
    }

    public Task<Guid> OrderOwnerAsync(Guid orderId) =>
        _db.Orders.AsNoTracking().Where(o => o.Id == orderId).Select(o => o.UserId).FirstAsync();

    // ── Gates for legacy order paths ────────────────────────────────────────
    public async Task<string?> IntakeBlockAsync(Order order)
    {
        if (order.GarmentTrackingEnabled)
            return "This order uses garment tags. Finish and release it on the Garment tags screen.";
        if (await GetModeAsync() == "required" && EnrolBlock(order, "required") == null)
            return "Garment tagging is required. Tag this order's garments first.";
        return null;
    }

    public async Task<string?> ProcessingBlockAsync(Order order)
    {
        if (!order.GarmentTrackingEnabled)
        {
            if (order.Status == OrderStatus.InProcess && await GetModeAsync() == "required"
                && (string.IsNullOrEmpty(order.FacilityStage) || order.FacilityStage == "AtFacility"))
                return "Garment tagging is required. Tag this order's garments first.";
            return null;
        }
        var unreleased = await _db.GarmentPieces.CountAsync(p => p.OrderId == order.Id && p.Stage == PieceStage.Registered);
        return unreleased > 0
            ? $"{unreleased} garment{(unreleased == 1 ? " is" : "s are")} not released into processing yet. Finish them on the Garment tags screen."
            : null;
    }

    public async Task<string?> ReadyBlockAsync(Order order)
    {
        if (!order.GarmentTrackingEnabled) return null;
        var items = await _db.OrderItems.AsNoTracking().Where(i => i.OrderId == order.Id).ToListAsync();
        var pieces = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == order.Id && p.Stage != PieceStage.Voided).ToListAsync();
        var problems = new List<string>();
        foreach (var i in items)
        {
            var n = pieces.Count(p => p.OrderItemId == i.Id && p.ParentPieceId == null);
            if (n != i.Quantity) problems.Add($"{LineLabel(i)} has {n} tagged for quantity {i.Quantity}");
        }
        // Missing (or lost) garments are held back: the rest of the order can go out.
        var inBag = pieces.Where(p => !HeldBack(p)).ToList();
        var unreleased = inBag.Count(p => p.Stage == PieceStage.Registered);
        if (unreleased > 0) problems.Add($"{unreleased} not released into processing");
        // A packed garment was checked at the bag (scanned, or by hand with a
        // reason), which covers a tag reprinted after intake.
        var unverified = inBag.Count(p => p.TagStatus != TagStatus.Verified && p.PackedAt == null);
        if (unverified > 0) problems.Add($"{unverified} tag{(unverified == 1 ? "" : "s")} not scanned");
        var held = inBag.Count(p => p.IsOnHold);
        if (held > 0) problems.Add($"{held} on hold");
        // Next increment adds: every piece has a valid QC pass and sits in a
        // sealed package.
        return problems.Count == 0 ? null : "Garment check failed: " + string.Join("; ", problems) + ".";
    }

    // ── Outbound checks: pack at the shop, handover at the door ─────────────
    public const string HandoverModeKey = "garment_handover_check";

    public async Task<string> GetHandoverModeAsync()
    {
        var v = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == HandoverModeKey && c.IsActive)
            .Select(c => c.Value)
            .FirstOrDefaultAsync();
        v = (v ?? "").Trim().ToLowerInvariant();
        return v is "off" or "required" ? v : "optional";
    }

    private static string CheckLabel(GarmentPiece p)
    {
        var name = string.IsNullOrWhiteSpace(p.GarmentTypeName) ? p.ServiceName : $"{p.GarmentTypeName} · {p.ServiceName}";
        return string.IsNullOrWhiteSpace(p.ComponentLabel) ? name : $"{name} ({p.ComponentLabel})";
    }

    private static List<CheckPieceDto> CheckPieces(IEnumerable<GarmentPiece> active, bool handover) =>
        active.OrderBy(p => p.CreatedAt).ThenBy(p => p.Seq)
            .Select(p => new CheckPieceDto(p.Id, p.PieceCode, CheckLabel(p), p.Colour,
                !HeldBack(p) && (handover ? p.HandedOverAt : p.PackedAt) != null,
                handover ? p.HandedOverAt : p.PackedAt,
                Manual: handover ? p.HandedOverManually : p.PackedManually,
                Missing: HeldBack(p),
                Lost: p.LostConfirmedAt != null,
                Description: p.Description,
                PhotoUrl: p.IntakePhotoUrls.FirstOrDefault(),
                CareLevel: p.CareLevelCode))
            .ToList();

    /// <summary>Held back from the bag: missing (open) or confirmed lost.</summary>
    private static bool HeldBack(GarmentPiece p) => p.MissingAt != null;
    private static bool IsOpenMissing(GarmentPiece p) => p.MissingAt != null && p.LostConfirmedAt == null;

    private static string HeldBackNote(int n) =>
        $"{n} item{(n == 1 ? "" : "s")} held back (missing) — tell the customer we're looking for {(n == 1 ? "it" : "them")}.";

    public async Task<CheckListDto?> GetCheckListAsync(Guid orderId, bool handover)
    {
        var order = await _db.Orders.AsNoTracking().FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return null;
        var active = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == orderId && p.Stage != PieceStage.Voided).ToListAsync();
        var list = CheckPieces(active, handover);
        var mode = handover ? await GetHandoverModeAsync() : "required";
        var expected = list.Where(p => !p.Missing).ToList();
        var missing = list.Count(p => p.Missing);
        string? note = missing == 0 ? null
            : handover ? HeldBackNote(missing)
            : $"{missing} item{(missing == 1 ? "" : "s")} missing — {(missing == 1 ? "it doesn't" : "they don't")} block packing.";
        return new CheckListDto(order.Id, order.OrderNumber, order.GarmentTrackingEnabled && list.Count > 0, mode,
            expected.Count(p => p.Done), expected.Count, list, missing, note);
    }

    public async Task<Result<CheckScanResultDto>> CheckScanAsync(Guid orderId, Guid actor, string? code, bool handover)
    {
        var order = await _db.Orders.AsNoTracking().FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<CheckScanResultDto>.NotFound("Order not found");

        var target = PieceCodes.Parse(code);
        if (target.IsBagLabel) return await CheckReplyAsync(orderId, handover, "bag_label", PieceCodes.BagLabelMessage, null);
        if (target.Kind != ScanKind.Piece)
            return await CheckReplyAsync(orderId, handover, target.Kind == ScanKind.Order ? "not_a_tag" : "invalid",
                target.Kind == ScanKind.Order ? "That's an order number, not a garment tag." : target.Message!, null);

        var p = await FindPieceAsync(target);
        if (p == null) return await CheckReplyAsync(orderId, handover, "not_found", "No garment has this tag. Check the code.", null);
        var foundMsg = await RecoverIfMissingAsync(p, actor, handover ? "handover check" : "pack check");
        if (p.OrderId != orderId)
        {
            if (foundMsg != null)
                return await CheckReplyAsync(orderId, handover, "found_other_order", foundMsg + " Keep it out of this bag.", p.PieceCode);
            var other = await _db.Orders.AsNoTracking().Where(o => o.Id == p.OrderId).Select(o => o.OrderNumber).FirstOrDefaultAsync();
            return await CheckReplyAsync(orderId, handover, "wrong_order", $"Wrong order! Tag {p.PieceCode} belongs to #{other}. Keep it out of this bag.", p.PieceCode);
        }
        if (p.Stage == PieceStage.Voided)
            return await CheckReplyAsync(orderId, handover, "voided", $"Tag {p.PieceCode} was voided. Remove it from the garment.", p.PieceCode);
        if ((handover ? p.HandedOverAt : p.PackedAt) != null)
            return await CheckReplyAsync(orderId, handover, foundMsg != null ? "found" : "already",
                foundMsg ?? $"{p.PieceCode} was already scanned.", p.PieceCode);

        var now = DateTime.UtcNow;
        if (handover) { p.HandedOverAt = now; p.HandedOverBy = actor; p.HandedOverManually = false; p.HandedOverManualReason = null; }
        else
        {
            p.PackedAt = now; p.PackedBy = actor; p.PackedManually = false; p.PackedManualReason = null;
            // Scanning the tag on the garment proves the label (covers a tag
            // reprinted after intake).
            if (p.TagStatus != TagStatus.Verified) { p.TagStatus = TagStatus.Verified; p.TagVerifiedAt ??= now; p.TagVerifiedBy ??= actor; }
        }
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, handover ? "HandedOver" : "PackScanned", actor, now, null, null,
            details: handover ? "Tag scanned by the rider at handover." : "Tag scanned while packing."));
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateConcurrencyException)
        {
            _db.ChangeTracker.Clear();
            return await CheckReplyAsync(orderId, handover, "already", $"{p.PieceCode} was scanned at the same moment on another device.", p.PieceCode);
        }
        return foundMsg != null
            ? await CheckReplyAsync(orderId, handover, "found", $"Found {p.PieceCode} ✓ {CheckLabel(p)} — back in this order.", p.PieceCode)
            : await CheckReplyAsync(orderId, handover, "ok", $"{p.PieceCode} ✓ {CheckLabel(p)}", p.PieceCode);
    }

    private async Task<Result<CheckScanResultDto>> CheckReplyAsync(Guid orderId, bool handover, string outcome, string message, string? pieceCode)
    {
        var list = (await GetCheckListAsync(orderId, handover))!;
        return Result<CheckScanResultDto>.Success(
            new CheckScanResultDto(outcome, message, pieceCode, list.Done, list.Total, list.Pieces, list.Missing, list.Note));
    }

    public async Task<string?> PackBlockAsync(Order order)
    {
        if (!order.GarmentTrackingEnabled) return null;
        var missing = await _db.GarmentPieces.CountAsync(p =>
            p.OrderId == order.Id && p.Stage != PieceStage.Voided && p.MissingAt == null && p.PackedAt == null);
        return missing > 0
            ? $"Pack check: scan every garment tag before marking Ready ({missing} not scanned yet)."
            : null;
    }

    public async Task<string?> HandoverBlockAsync(Order order)
    {
        if (!order.GarmentTrackingEnabled || await GetHandoverModeAsync() != "required") return null;
        var missing = await _db.GarmentPieces.CountAsync(p =>
            p.OrderId == order.Id && p.Stage != PieceStage.Voided && p.MissingAt == null && p.HandedOverAt == null);
        return missing > 0
            ? $"Scan every garment tag at handover before completing delivery ({missing} not scanned yet)."
            : null;
    }

    // ── Can't scan / missing / found / lost ─────────────────────────────────
    public static readonly IReadOnlyDictionary<string, string> MissingReasons = new Dictionary<string, string>
    {
        ["cant_find"] = "Can't find",
        ["damaged"] = "Damaged in process",
        ["customer_took"] = "Customer took it back",
        ["other"] = "Other",
    };

    public static string? MissingReasonLabel(string? code) =>
        code == null ? null : MissingReasons.TryGetValue(code, out var l) ? l : code;

    public async Task<Result<CheckScanResultDto>> ManualCheckAsync(Guid orderId, Guid pieceId, Guid actor, string? reason, bool handover)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null || p.OrderId != orderId) return Result<CheckScanResultDto>.NotFound("This garment isn't in this order.");
        if (p.Stage == PieceStage.Voided) return Result<CheckScanResultDto>.Failure("This tag was voided.");
        if (HeldBack(p)) return Result<CheckScanResultDto>.Failure("This garment is marked missing. Tap Found it first.");
        var why = Trim(reason, 200);
        if (string.IsNullOrWhiteSpace(why)) return Result<CheckScanResultDto>.Failure("Write a short reason, e.g. Tag unreadable.");
        if ((handover ? p.HandedOverAt : p.PackedAt) != null)
            return await CheckReplyAsync(orderId, handover, "already", $"{p.PieceCode} is already checked.", p.PieceCode);

        var now = DateTime.UtcNow;
        if (handover)
        {
            p.HandedOverAt = now; p.HandedOverBy = actor; p.HandedOverManually = true; p.HandedOverManualReason = why;
        }
        else
        {
            p.PackedAt = now; p.PackedBy = actor; p.PackedManually = true; p.PackedManualReason = why;
        }
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, handover ? "HandedOverManually" : "PackedManually", actor, now, null, null,
            reason: why, details: "Checked by hand — tag not scanned."));
        var r = await SaveWithConcurrencyAsync<CheckScanResultDto>();
        if (r != null) return r;
        return await CheckReplyAsync(orderId, handover, "manual_ok", $"{p.PieceCode} ✓ {CheckLabel(p)} (by hand)", p.PieceCode);
    }

    public async Task<Result<PieceDto>> MarkMissingAsync(Guid pieceId, Guid actor, MarkMissingRequest req)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.Stage == PieceStage.Voided) return Result<PieceDto>.Failure("This tag was voided.");
        if (p.MissingAt != null) return Result<PieceDto>.Success(await PieceDtoAsync(p.Id)); // already missing
        if (p.HandedOverAt != null) return Result<PieceDto>.Failure("This garment was already handed to the customer.");
        var code = (req.Reason ?? "").Trim().ToLowerInvariant();
        if (!MissingReasons.ContainsKey(code))
            return Result<PieceDto>.Failure("Choose a reason: Can't find, Damaged in process, Customer took it back or Other.");
        var note = Trim(req.Note, 500);
        if (string.IsNullOrWhiteSpace(note)) note = null;

        var now = DateTime.UtcNow;
        p.MissingAt = now; p.MissingBy = actor; p.MissingReason = code; p.MissingNote = note;
        p.MissingPhotoUrl = null; p.FoundAt = null; p.FoundBy = null;
        p.LostConfirmedAt = null; p.LostConfirmedBy = null; p.LostResolution = null;
        // It isn't in the bag any more.
        p.PackedAt = null; p.PackedBy = null; p.PackedManually = false; p.PackedManualReason = null;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "MarkedMissing", actor, now, null, null,
            reason: MissingReasonLabel(code), details: note));
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        if (r != null) return r;

        if (_notify != null)
        {
            var orderNumber = await _db.Orders.AsNoTracking().Where(o => o.Id == p.OrderId).Select(o => o.OrderNumber).FirstAsync();
            var reporter = await _db.Users.AsNoTracking().Where(u => u.Id == actor).Select(u => u.Name).FirstOrDefaultAsync();
            var (title, body) = JobAlertText.GarmentMissing(orderNumber, CheckLabel(p), p.Colour,
                MissingReasonLabel(code), note, reporter);
            await _notify.NotifyStaffAlertAsync(p.OrderId, orderNumber, "garment_missing", title, body,
                new Dictionary<string, string>
                {
                    ["garment"] = CheckLabel(p),
                    ["colour"] = p.Colour ?? "",
                    ["reason"] = MissingReasonLabel(code),
                    ["reportedBy"] = JobAlertText.FirstName(reporter) ?? "",
                });
        }
        return Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<PieceDto>> SetMissingPhotoAsync(Guid pieceId, Guid actor, string url)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.MissingAt == null) return Result<PieceDto>.Failure("Mark the garment missing first.");
        var now = DateTime.UtcNow;
        p.MissingPhotoUrl = url;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "MissingPhotoAdded", actor, now, null, null, evidence: url));
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        return r ?? Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<FoundResultDto>> MarkFoundAsync(Guid pieceId, Guid actor, string? note, string? where = null)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<FoundResultDto>.NotFound("Garment not found");
        if (p.MissingAt == null) return Result<FoundResultDto>.Failure("This garment isn't marked missing.");
        var message = await RecoverIfMissingAsync(p, actor, where ?? "Found it button", Trim(note, 300));
        var o = await _db.Orders.AsNoTracking().Where(x => x.Id == p.OrderId)
            .Select(x => new { x.OrderNumber, x.Status, x.FacilityStage }).FirstAsync();
        return Result<FoundResultDto>.Success(new FoundResultDto(await PieceDtoAsync(p.Id), p.OrderId, o.OrderNumber,
            LookupService.StatusLabel(o.Status, o.FacilityStage), o.Status == OrderStatus.Delivered,
            message ?? "Found."));
    }

    /// <summary>
    /// Restores a missing garment (clears missing, records found) and returns
    /// what to tell the person who found it; null when it wasn't missing.
    /// Found after delivery → flagged "to return".
    /// </summary>
    internal async Task<string?> RecoverIfMissingAsync(GarmentPiece p, Guid actor, string where, string? note = null)
    {
        if (p.MissingAt == null) return null;
        var o = await _db.Orders.AsNoTracking().Where(x => x.Id == p.OrderId)
            .Select(x => new { x.OrderNumber, x.Status, x.FacilityStage }).FirstAsync();
        var delivered = o.Status == OrderStatus.Delivered;
        var wasLost = p.LostConfirmedAt != null;
        var now = DateTime.UtcNow;
        p.MissingAt = null; p.MissingBy = null; p.MissingReason = null; p.MissingNote = null;
        p.LostConfirmedAt = null; p.LostConfirmedBy = null;
        p.FoundAt = now; p.FoundBy = actor;
        if (delivered) p.ReturnPending = true;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "Found", actor, now, null, null, reason: note,
            details: $"Found ({where}).{(wasLost ? $" Was closed as lost: {p.LostResolution}" : "")}{(delivered ? " Order already delivered — to return." : "")}"));
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateConcurrencyException)
        {
            _db.ChangeTracker.Clear();
            return $"Found — this belongs to {o.OrderNumber}.";
        }
        return delivered
            ? $"Found — this belongs to {o.OrderNumber}. Order already delivered — keep it aside for a return trip."
            : $"Found — this belongs to {o.OrderNumber}, order status {LookupService.StatusLabel(o.Status, o.FacilityStage)}.";
    }

    public async Task<Result<PieceDto>> ConfirmLostAsync(Guid pieceId, Guid actor, string? resolution)
    {
        var role = await _db.Users.AsNoTracking().Where(u => u.Id == actor).Select(u => (UserRole?)u.Role).FirstOrDefaultAsync();
        if (role != UserRole.Admin) return Result<PieceDto>.Failure("Only an admin can confirm a garment as lost.", 403);
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (p.MissingAt == null) return Result<PieceDto>.Failure("Only a missing garment can be confirmed lost.");
        var note = Trim(resolution, 500);
        if (string.IsNullOrWhiteSpace(note)) return Result<PieceDto>.Failure("Write what was done, e.g. Refunded ₹200 to wallet.");
        if (p.LostConfirmedAt != null) return Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
        var now = DateTime.UtcNow;
        p.LostConfirmedAt = now; p.LostConfirmedBy = actor; p.LostResolution = note;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "LostConfirmed", actor, now, null, null, reason: note));
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        return r ?? Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<PieceDto>> MarkReturnedAsync(Guid pieceId, Guid actor)
    {
        var p = await _db.GarmentPieces.FirstOrDefaultAsync(x => x.Id == pieceId);
        if (p == null) return Result<PieceDto>.NotFound("Garment not found");
        if (!p.ReturnPending) return Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
        var now = DateTime.UtcNow;
        p.ReturnPending = false;
        Touch(p, actor, now);
        _db.PieceEvents.Add(NewEvent(p, "ReturnedToCustomer", actor, now, null, null,
            details: "Found garment taken back to the customer."));
        var r = await SaveWithConcurrencyAsync<PieceDto>();
        return r ?? Result<PieceDto>.Success(await PieceDtoAsync(p.Id));
    }

    public async Task<Result<BagLabelDto>> GetBagLabelAsync(Guid orderId)
    {
        var order = await _db.Orders.AsNoTracking().IgnoreQueryFilters()
            .Include(o => o.User).Include(o => o.Address).Include(o => o.Items)
            .AsSplitQuery()
            .FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null) return Result<BagLabelDto>.NotFound("Order not found");
        var zones = await _db.ServiceZones.AsNoTracking().ToListAsync();
        var tags = OrderListTags.For(order, zones);
        var pieces = order.GarmentTrackingEnabled
            ? await _db.GarmentPieces.CountAsync(p => p.OrderId == orderId && p.Stage != PieceStage.Voided && p.ParentPieceId == null)
            : 0;
        var count = pieces > 0 ? pieces : order.Items.Sum(i => i.Quantity);
        var first = (order.User?.Name ?? "").Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        var careLabel = tags.CareKind switch { "express" => "EXPRESS", "premium" => "PREMIUM", _ => null };
        return Result<BagLabelDto>.Success(new BagLabelDto(order.Id, order.OrderNumber, PieceCodes.OrderPayload(order.Id),
            string.IsNullOrWhiteSpace(first) ? "Customer" : first, count, tags.CareKind, careLabel,
            order.IsExpressDelivery, order.PickupDate?.ToString("yyyy-MM-dd"),
            order.PickupDate?.ToString("dd MMM", System.Globalization.CultureInfo.InvariantCulture)));
    }

    public async Task<List<MissingItemDto>> GetMissingItemsAsync()
    {
        var rows = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.Stage != PieceStage.Voided
                && ((p.MissingAt != null && p.LostConfirmedAt == null) || p.ReturnPending))
            .OrderByDescending(p => p.MissingAt ?? p.FoundAt)
            .Take(200)
            .Select(p => new
            {
                Piece = p,
                p.Order.OrderNumber, p.Order.Status, p.Order.FacilityStage,
                CustomerName = p.Order.User.Name, CustomerPhone = p.Order.User.Phone,
            })
            .ToListAsync();
        var names = await ActorNamesAsync(rows.Select(r => r.Piece.MissingBy));
        return rows.Select(r =>
        {
            var p = r.Piece;
            return new MissingItemDto(p.Id, p.PieceCode, CheckLabel(p), p.Colour, p.IntakePhotoUrls.FirstOrDefault(),
                p.OrderId, r.OrderNumber, r.Status.ToString(), LookupService.StatusLabel(r.Status, r.FacilityStage),
                string.IsNullOrWhiteSpace(r.CustomerName) ? "Customer" : r.CustomerName!,
                string.IsNullOrEmpty(r.CustomerPhone) || r.CustomerPhone.StartsWith("del_") ? null : r.CustomerPhone,
                p.MissingAt != null ? "missing" : "return_pending",
                p.MissingAt, p.MissingReason, MissingReasonLabel(p.MissingReason), p.MissingNote,
                p.MissingBy is Guid m ? names.GetValueOrDefault(m) : null, p.MissingPhotoUrl, p.FoundAt);
        }).ToList();
    }

    public async Task<string?> ItemsEditBlockAsync(Guid orderId)
    {
        var active = await _db.GarmentPieces.CountAsync(p => p.OrderId == orderId && p.Stage != PieceStage.Voided);
        return active > 0
            ? "This order already has garment tags. Void them on the Garment tags screen before changing items."
            : null;
    }

    // ── Helpers ─────────────────────────────────────────────────────────────
    private async Task<GarmentPiece?> FindPieceAsync(ScanTarget t) =>
        t.PieceId is Guid id
            ? await _db.GarmentPieces.FirstOrDefaultAsync(p => p.Id == id)
            : await _db.GarmentPieces.FirstOrDefaultAsync(p => p.PieceCode == t.PieceCode);

    private async Task<PieceDto> PieceDtoAsync(Guid pieceId)
    {
        var p = await _db.GarmentPieces.AsNoTracking().FirstAsync(x => x.Id == pieceId);
        var orderNumber = await _db.Orders.AsNoTracking().Where(o => o.Id == p.OrderId).Select(o => o.OrderNumber).FirstAsync();
        var names = await ActorNamesAsync(new[] { p.LastActorId, p.PackedBy, p.HandedOverBy, p.MissingBy, p.FoundBy });
        return ToDto(p, orderNumber, names);
    }

    private static PieceDto ToDto(GarmentPiece p, string orderNumber, IReadOnlyDictionary<Guid, string> names)
    {
        var next = p.Stage == PieceStage.Voided || p.IsOnHold
            ? new List<string>()
            : ServiceRoutes.NextSteps(p.Route, p.Stage).Select(s => s.ToString()).ToList();
        return new PieceDto(p.Id, p.PieceCode, PieceCodes.Payload(p.Id), p.OrderId, orderNumber, p.OrderItemId,
            p.ParentPieceId, p.Seq, p.ServiceName, p.GarmentTypeName, p.Route.ToString(),
            ServiceRoutes.Label(p.Route), ServiceRoutes.Abbrev(p.Route), p.Description, p.ComponentLabel, p.Colour,
            p.CareNotes, p.ConditionNotes, p.IntakePhotoUrls, p.Stage.ToString(), p.Location, p.IsOnHold,
            p.HoldReason, p.ReworkCount, p.TagStatus.ToString(), p.PrintCount, p.TagVerifiedAt, p.ReleasedAt,
            p.Stage == PieceStage.Voided, p.VoidReason, p.CreatedAt, p.LastEventAt,
            p.LastActorId is Guid a ? names.GetValueOrDefault(a) : null, next, p.CareLevelCode,
            p.PackedAt, p.PackedBy is Guid pb ? names.GetValueOrDefault(pb) : null,
            p.HandedOverAt, p.HandedOverBy is Guid hb ? names.GetValueOrDefault(hb) : null,
            IsOpenMissing(p), p.MissingAt, p.MissingReason, MissingReasonLabel(p.MissingReason), p.MissingNote,
            p.MissingPhotoUrl, p.MissingBy is Guid mb ? names.GetValueOrDefault(mb) : null,
            p.FoundAt, p.FoundBy is Guid fb ? names.GetValueOrDefault(fb) : null,
            p.LostConfirmedAt != null, p.LostConfirmedAt, p.LostResolution,
            p.PackedManually, p.PackedManualReason, p.HandedOverManually, p.HandedOverManualReason,
            p.ReturnPending);
    }

    private static DiscrepancyDto ToDto(IntakeDiscrepancy d) => new(d.Id, d.OrderItemId, d.ItemLabel, d.Booked,
        d.Received, d.Note, d.IsResolved, d.Resolution, d.ResolutionNote, d.CreatedAt);

    private static PieceEvent NewEvent(GarmentPiece p, string type, Guid actor, DateTime now,
        PieceStage? from, PieceStage? to, string? reason = null, string? details = null, string? evidence = null,
        string? key = null, DateTime? clientAt = null) => new()
    {
        Id = Guid.NewGuid(), PieceId = p.Id, OrderId = p.OrderId, Type = type, FromStage = from, ToStage = to,
        ActorUserId = actor, Location = p.Location, CreatedAt = now, ClientAt = clientAt, Reason = reason,
        Details = details, EvidenceUrl = evidence, IdempotencyKey = key,
        ReworkCycle = p.ReworkCount > 0 ? p.ReworkCount : null,
    };

    private static void Touch(GarmentPiece p, Guid actor, DateTime now)
    {
        p.UpdatedAt = now; p.LastEventAt = now; p.LastActorId = actor;
    }

    private async Task<Result<T>?> SaveWithConcurrencyAsync<T>()
    {
        try { await _db.SaveChangesAsync(); return null; }
        catch (DbUpdateConcurrencyException)
        {
            _db.ChangeTracker.Clear();
            return Result<T>.Failure("This garment changed on another device. Refresh and try again.", 409);
        }
    }

    private static bool IsUniqueViolation(DbUpdateException ex) =>
        ex.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation };

    private async Task<Dictionary<Guid, string>> ServiceCategoriesAsync(IEnumerable<Guid> serviceIds)
    {
        var ids = serviceIds.Distinct().ToList();
        return await _db.Services.AsNoTracking().Where(s => ids.Contains(s.Id))
            .ToDictionaryAsync(s => s.Id, s => s.Category);
    }

    private async Task<IReadOnlyDictionary<Guid, string>> ActorNamesAsync(IEnumerable<Guid?> ids)
    {
        var list = ids.Where(i => i.HasValue).Select(i => i!.Value).Distinct().ToList();
        if (list.Count == 0) return new Dictionary<Guid, string>();
        return await _db.Users.AsNoTracking().Where(u => list.Contains(u.Id))
            .ToDictionaryAsync(u => u.Id, u => string.IsNullOrWhiteSpace(u.Name) ? "Staff" : u.Name!);
    }

    private static string LineLabel(OrderItem i) =>
        string.IsNullOrWhiteSpace(i.GarmentTypeName) ? i.ServiceName : $"{i.GarmentTypeName} · {i.ServiceName}";

    private static string? Trim(string? s, int max)
    {
        if (s == null) return null;
        s = s.Trim();
        return s.Length > max ? s[..max] : s;
    }
}
