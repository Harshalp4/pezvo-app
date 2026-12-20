namespace Pezvo.API.Application.Services;

using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Lookup;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Scan lookup: any Pezvo code → the parent order and everything linked to it
/// (lines, every garment tag, shoe photos, pickup photos, timeline), with the
/// scanned garment flagged. Read-only.
///
/// Accepted codes:
///   pezvo:v1:piece:&lt;id&gt;     garment tag QR (voided tags still resolve)
///   G-XXXXXX / G-XXXXX         printed garment code (dash and case optional)
///   PZV-20261220-0010          order number (case-insensitive, "#" and the
///                              "PZV-" prefix optional)
///   &lt;guid&gt;                     an order id or garment id
///   pezvo:v1:order:&lt;id&gt;      reserved order QR payload
/// </summary>
public interface ILookupService
{
    /// <summary>Lookup for admins and shop staff: any order.</summary>
    Task<LookupResultDto> LookupAsync(string? code);

    /// <summary>Same, and scanning a missing garment's tag marks it found (by <paramref name="actor"/>).</summary>
    Task<LookupResultDto> LookupAsync(string? code, Guid? actor);

    /// <summary>Lookup for a rider: only orders the rider has a job on.</summary>
    Task<LookupResultDto> LookupForRiderAsync(string? code, Guid riderUserId);
}

public partial class LookupService : ILookupService
{
    public const string NotFoundMessage = "No order or garment has this code.";
    public const string NotYoursMessage = "This order isn't one of your jobs.";
    private const int MaxPieceEvents = 30;

    private static readonly AssignmentStatus[] DeadAssignments =
        { AssignmentStatus.Cancelled, AssignmentStatus.Expired, AssignmentStatus.Declined, AssignmentStatus.Offered };

    private readonly AppDbContext _db;
    private readonly IGarmentService? _garments;

    public LookupService(AppDbContext db, IGarmentService? garments = null)
    {
        _db = db;
        _garments = garments;
    }

    public async Task<LookupResultDto> LookupAsync(string? code) => await LookupAsync(code, null);

    /// <summary>As <see cref="LookupAsync(string?)"/>; with an actor, scanning a
    /// missing garment's tag marks it found.</summary>
    public async Task<LookupResultDto> LookupAsync(string? code, Guid? actor)
    {
        var (orderId, match, fail) = await ResolveAsync(code);
        if (orderId == null) return fail!;
        var recovered = await RecoverAsync(match!, actor);
        return WithRecovered(await BuildAsync(orderId.Value, match!), recovered);
    }

    public async Task<LookupResultDto> LookupForRiderAsync(string? code, Guid riderUserId)
    {
        var (orderId, match, fail) = await ResolveAsync(code);
        if (orderId == null) return fail!;

        var riderId = await _db.Riders.AsNoTracking().Where(r => r.UserId == riderUserId)
            .Select(r => (Guid?)r.Id).FirstOrDefaultAsync();
        if (riderId == null) return LookupResultDto.Empty("not_yours", NotYoursMessage);
        var mine = await _db.OrderAssignments.AsNoTracking()
            .Where(a => a.OrderId == orderId && a.RiderId == riderId && !DeadAssignments.Contains(a.Status))
            .OrderByDescending(a => a.AssignedAt)
            .Select(a => new { a.Id, a.Status })
            .ToListAsync();
        if (mine.Count == 0) return LookupResultDto.Empty("not_yours", NotYoursMessage);

        // Prefer the job still in hand; otherwise the latest one.
        var open = mine.FirstOrDefault(a => a.Status is not (AssignmentStatus.Completed or AssignmentStatus.ReceivedAtFacility));
        var recovered = await RecoverAsync(match!, riderUserId);
        var result = WithRecovered(await BuildAsync(orderId.Value, match!), recovered);
        return result with { RiderAssignmentId = (open ?? mine[0]).Id };
    }

    private async Task<string?> RecoverAsync(LookupMatchDto match, Guid? actor)
    {
        if (_garments == null || actor is not Guid a || match.Kind != "piece" || match.PieceId is not Guid pid) return null;
        var missing = await _db.GarmentPieces.AsNoTracking().AnyAsync(p => p.Id == pid && p.MissingAt != null);
        if (!missing) return null;
        var r = await _garments.MarkFoundAsync(pid, a, null, "lookup scan");
        return r.IsSuccess ? r.Value!.Message : null;
    }

    private static LookupResultDto WithRecovered(LookupResultDto r, string? message) =>
        message == null ? r : r with { Recovered = true, RecoveredMessage = message, Message = message };

    // ── Resolve the code to an order ─────────────────────────────────────────
    [GeneratedRegex("^pezvo:v1:order:(.+)$", RegexOptions.IgnoreCase)]
    private static partial Regex OrderPayloadRx();

    private async Task<(Guid? OrderId, LookupMatchDto? Match, LookupResultDto? Fail)> ResolveAsync(string? code)
    {
        var s = (code ?? "").Trim().TrimStart('#').Trim();
        if (s.Length == 0) return Fail("invalid", "Scan or type a code first.");

        // Reserved order QR payload.
        var op = OrderPayloadRx().Match(s);
        if (op.Success)
        {
            if (!Guid.TryParse(op.Groups[1].Value, out var oid)) return Fail("invalid", "This order code is damaged or incomplete.");
            var o = await _db.Orders.AsNoTracking().Where(x => x.Id == oid).Select(x => x.OrderNumber).FirstOrDefaultAsync();
            return o == null ? Fail("not_found", NotFoundMessage) : (oid, new LookupMatchDto("order", o, null), null);
        }

        // A bare id: order first, then garment.
        if (Guid.TryParse(s, out var gid))
        {
            var o = await _db.Orders.AsNoTracking().Where(x => x.Id == gid).Select(x => x.OrderNumber).FirstOrDefaultAsync();
            if (o != null) return (gid, new LookupMatchDto("order", o, null), null);
            var p = await _db.GarmentPieces.AsNoTracking().Where(x => x.Id == gid)
                .Select(x => new { x.Id, x.OrderId, x.PieceCode }).FirstOrDefaultAsync();
            return p == null ? Fail("not_found", NotFoundMessage) : (p.OrderId, new LookupMatchDto("piece", p.PieceCode, p.Id), null);
        }

        var t = PieceCodes.Parse(s);
        switch (t.Kind)
        {
            case ScanKind.Invalid: return Fail("invalid", t.Message ?? NotFoundMessage);
            case ScanKind.Unsupported: return Fail("unsupported", t.Message ?? NotFoundMessage);
            case ScanKind.Piece:
            {
                var q = _db.GarmentPieces.AsNoTracking();
                q = t.PieceId is Guid pid ? q.Where(p => p.Id == pid) : q.Where(p => p.PieceCode == t.PieceCode);
                var p = await q.Select(x => new { x.Id, x.OrderId, x.PieceCode }).FirstOrDefaultAsync();
                if (p != null) return (p.OrderId, new LookupMatchDto("piece", p.PieceCode, p.Id), null);
                // A short order-like string can also look like a piece code; try it as an order.
                var o = await FindOrderByNumberAsync(s.ToUpperInvariant());
                return o == null ? Fail("not_found", NotFoundMessage) : (o.Value.Id, new LookupMatchDto("order", o.Value.Number, null), null);
            }
            default:
            {
                var o = await FindOrderByNumberAsync(t.OrderNumber!);
                return o == null ? Fail("not_found", NotFoundMessage) : (o.Value.Id, new LookupMatchDto("order", o.Value.Number, null), null);
            }
        }

        static (Guid?, LookupMatchDto?, LookupResultDto?) Fail(string outcome, string message) =>
            (null, null, LookupResultDto.Empty(outcome, message));
    }

    private async Task<(Guid Id, string Number)?> FindOrderByNumberAsync(string upper)
    {
        var candidates = new List<string> { upper };
        if (!upper.StartsWith("PZV-")) candidates.Add("PZV-" + upper);
        var hit = await _db.Orders.AsNoTracking()
            .Where(o => candidates.Contains(o.OrderNumber.ToUpper()))
            .Select(o => new { o.Id, o.OrderNumber })
            .FirstOrDefaultAsync();
        return hit == null ? null : (hit.Id, hit.OrderNumber);
    }

    // ── Build the result ─────────────────────────────────────────────────────
    private async Task<LookupResultDto> BuildAsync(Guid orderId, LookupMatchDto match)
    {
        // Historical orders stay readable even if the address was soft-deleted.
        var order = await _db.Orders.AsNoTracking().IgnoreQueryFilters()
            .Include(o => o.User)
            .Include(o => o.Address)
            .Include(o => o.PickupSlot).ThenInclude(s => s!.StoreLocation)
            .Include(o => o.AssignedStore)
            .Include(o => o.Items)
            .AsSplitQuery()
            .FirstAsync(o => o.Id == orderId);

        var pieces = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == orderId)
            .OrderBy(p => p.CreatedAt).ThenBy(p => p.Seq)
            .ToListAsync();
        var events = await _db.PieceEvents.AsNoTracking()
            .Where(e => e.OrderId == orderId)
            .OrderByDescending(e => e.CreatedAt)
            .Take(MaxPieceEvents)
            .ToListAsync();
        var assignments = await _db.OrderAssignments.AsNoTracking()
            .Where(a => a.OrderId == orderId && !DeadAssignments.Contains(a.Status))
            .OrderByDescending(a => a.AssignedAt)
            .Select(a => new { a.Type, Name = a.Rider.User.Name })
            .ToListAsync();
        var zones = await _db.ServiceZones.AsNoTracking().ToListAsync();

        var names = await NamesAsync(pieces.SelectMany(p => new[] { p.TagVerifiedBy, p.PackedBy, p.HandedOverBy, p.MissingBy })
            .Concat(events.Select(e => e.ActorUserId)));

        var items = order.Items.OrderBy(i => i.CreatedAt).ToList();
        var lineLabels = items.ToDictionary(i => i.Id, LineLabel);
        var codes = pieces.ToDictionary(p => p.Id, p => p.PieceCode);
        var tags = OrderListTags.For(order, zones);

        var slot = order.PickupSlot;
        var a = order.Address;
        var addressLine = a == null ? null : string.Join(", ", new[] { a.FullLine1, a.AddressLine2, a.City, a.Pincode }
            .Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x!.Trim()));

        var header = new LookupOrderDto(
            order.Id, order.OrderNumber, order.Status.ToString(), StatusLabel(order.Status, order.FacilityStage),
            order.FacilityStage, order.CreatedAt, order.PickupDate,
            slot?.StartTime.ToString("HH:mm"), slot?.EndTime.ToString("HH:mm"), order.IsUrgent,
            order.PickupCompletedAt ?? order.PickedUpAt, order.FacilityReceivedAt, order.ReadyAt,
            order.OutForDeliveryAt, order.DeliveredAt, order.ReturnMethod, order.Source,
            tags.CareKind, order.CareLevelName, tags.Area, order.IsExpressDelivery,
            order.TotalAmount, order.PaymentStatus.ToString(), order.PaymentMethod?.ToString(), order.PaidAt,
            order.SpecialInstructions, order.FacilityNotes,
            string.IsNullOrWhiteSpace(order.User?.Name) ? "Customer" : order.User!.Name!,
            order.User?.Phone, string.IsNullOrWhiteSpace(addressLine) ? null : addressLine, a?.Pincode,
            assignments.FirstOrDefault(x => x.Type == AssignmentType.Pickup)?.Name,
            assignments.FirstOrDefault(x => x.Type == AssignmentType.Delivery)?.Name,
            order.AssignedStore?.Name ?? slot?.StoreLocation?.Name,
            order.GarmentTrackingEnabled, tags.TotalItemCount,
            pieces.Count(p => p.Stage != PieceStage.Voided && p.MissingAt != null && p.LostConfirmedAt == null),
            pieces.Count(p => p.Stage != PieceStage.Voided && p.LostConfirmedAt != null),
            pieces.Count(p => p.Stage != PieceStage.Voided && p.ReturnPending));

        var lines = items.Select(i => new LookupLineDto(
            i.Id, lineLabels[i.Id], i.ServiceName, i.GarmentTypeName, i.CareLevelCode, i.TreatmentName,
            i.Quantity,
            pieces.Count(p => p.OrderItemId == i.Id && p.ParentPieceId == null && p.Stage != PieceStage.Voided),
            i.PricePerPiece, i.Subtotal)).ToList();

        string? Name(Guid? id) => id is Guid g ? names.GetValueOrDefault(g) : null;
        var pieceDtos = pieces.Select(p => new LookupPieceDto(
            p.Id, p.PieceCode, PieceLabel(p), p.ServiceName, p.GarmentTypeName, p.Description, p.ComponentLabel,
            p.Colour, p.CareNotes, p.ConditionNotes, p.CareLevelCode, p.Stage.ToString(), p.Location,
            p.TagStatus.ToString(), p.Stage == PieceStage.Voided, p.VoidReason, p.IsOnHold, p.HoldReason,
            p.OrderItemId, p.OrderItemId is Guid li ? lineLabels.GetValueOrDefault(li) : null,
            p.ParentPieceId, p.ParentPieceId is Guid pp ? codes.GetValueOrDefault(pp) : null,
            p.IntakePhotoUrls.ToList(),
            p.TagVerifiedAt, Name(p.TagVerifiedBy), p.PackedAt, Name(p.PackedBy), p.HandedOverAt, Name(p.HandedOverBy),
            match.PieceId == p.Id,
            p.MissingAt != null && p.LostConfirmedAt == null, p.MissingAt,
            GarmentService.MissingReasonLabel(p.MissingReason), p.MissingNote, p.MissingPhotoUrl, Name(p.MissingBy),
            p.LostConfirmedAt != null, p.LostResolution, p.FoundAt,
            p.PackedManually, p.PackedManualReason, p.HandedOverManually, p.HandedOverManualReason,
            p.ReturnPending)).ToList();

        var (shoes, pickupPhotos) = SplitPhotos(order.PickupPhotoUrls ?? new(), items);

        var timeline = Milestones(order)
            .Concat(events.Select(e => new LookupEventDto(e.CreatedAt, EventTitle(e.Type),
                FirstNonEmpty(e.Reason, e.Details), Name(e.ActorUserId), codes.GetValueOrDefault(e.PieceId))))
            .OrderByDescending(e => e.At)
            .ToList();

        var message = match.Kind == "piece"
            ? $"Garment {match.Code} belongs to order {order.OrderNumber}."
            : $"Order {order.OrderNumber}.";
        if (match.Kind == "piece" && pieces.FirstOrDefault(p => p.Id == match.PieceId)?.Stage == PieceStage.Voided)
            message = $"Garment {match.Code} was VOIDED. It belonged to order {order.OrderNumber}.";

        return new LookupResultDto("found", message, match, header, lines, pieceDtos, shoes, pickupPhotos, timeline);
    }

    /// <summary>Signs every stored photo URL (garment, shoe, pickup) for display.</summary>
    public static LookupResultDto SignPhotos(LookupResultDto r, Func<string, string> sign)
    {
        if (!r.Found) return r;
        string Safe(string u) { try { return sign(u); } catch { return u; } }
        return r with
        {
            Pieces = r.Pieces.Select(p => p with
            {
                PhotoUrls = p.PhotoUrls.Select(Safe).ToList(),
                MissingPhotoUrl = p.MissingPhotoUrl == null ? null : Safe(p.MissingPhotoUrl),
            }).ToList(),
            ShoeItems = r.ShoeItems.Select(s => s with { PhotoUrls = s.PhotoUrls.Select(Safe).ToList() }).ToList(),
            PickupPhotoUrls = r.PickupPhotoUrls.Select(Safe).ToList(),
        };
    }

    // ── Helpers ──────────────────────────────────────────────────────────────
    [GeneratedRegex(@"/shoe-photos/[^/]+/([^/]+)/", RegexOptions.IgnoreCase)]
    private static partial Regex ShoeFolderRx();

    internal static (List<LookupShoeItemDto> Shoes, List<string> Pickup) SplitPhotos(List<string> urls, List<OrderItem> items)
    {
        var shoes = new List<LookupShoeItemDto>();
        var pickup = new List<string>();
        var byKey = new Dictionary<string, List<string>>();
        foreach (var u in urls)
        {
            var m = ShoeFolderRx().Match(u);
            if (!m.Success) { pickup.Add(u); continue; }
            var key = Uri.UnescapeDataString(m.Groups[1].Value);
            if (!byKey.TryGetValue(key, out var list)) byKey[key] = list = new();
            list.Add(u);
        }
        var n = 0;
        foreach (var (key, list) in byKey)
        {
            n++;
            var line = Guid.TryParse(key, out var id) ? items.FirstOrDefault(i => i.Id == id) : null;
            shoes.Add(new LookupShoeItemDto(key, line != null ? LineLabel(line) : $"Shoe pair {n}", list));
        }
        return (shoes, pickup);
    }

    private static IEnumerable<LookupEventDto> Milestones(Order o)
    {
        LookupEventDto? M(DateTime? at, string title) => at is DateTime t ? new(t, title, null, null, null) : null;
        return new[]
        {
            M(o.CreatedAt, "Order created"),
            M(o.PickupCompletedAt ?? o.PickedUpAt, "Picked up"),
            M(o.FacilityReceivedAt, "Received at shop"),
            M(o.ProcessingStartedAt, "Processing started"),
            M(o.ReadyAt, "Ready"),
            M(o.OutForDeliveryAt, "Out for delivery"),
            M(o.DeliveredAt, "Delivered"),
            M(o.PaidAt, "Payment recorded"),
        }.Where(e => e != null).Cast<LookupEventDto>();
    }

    public static string StatusLabel(OrderStatus status, string? facilityStage) => status switch
    {
        OrderStatus.Pending => "Pending",
        OrderStatus.Confirmed => "Confirmed",
        OrderStatus.RiderAssigned => "Rider assigned",
        OrderStatus.PickupInProgress => "Pickup in progress",
        OrderStatus.PickedUp => "Picked up",
        OrderStatus.InProcess => facilityStage switch
        {
            "AtFacility" => "At shop",
            "Washing" => "Washing",
            "Ironing" => "Ironing",
            "Ready" => "Ready (packing)",
            _ => "In process",
        },
        OrderStatus.ReadyForDelivery => "Ready for delivery",
        OrderStatus.OutForDelivery => "Out for delivery",
        OrderStatus.Delivered => "Delivered",
        OrderStatus.Cancelled => "Cancelled",
        _ => status.ToString(),
    };

    internal static string EventTitle(string type) => type switch
    {
        "Created" => "Tag created",
        "DetailsUpdated" => "Details updated",
        "PhotoAdded" => "Photo added",
        "ComponentAdded" => "Part added",
        "TagPrinted" => "Tag printed",
        "TagReprinted" => "Tag reprinted",
        "TagPrintFailed" => "Tag print failed",
        "TagVerified" => "Tag scanned in",
        "Released" => "Released into processing",
        "Voided" => "Tag voided",
        "PackScanned" => "Packed",
        "HandedOver" => "Handed over",
        "PackedManually" => "Packed by hand (not scanned)",
        "HandedOverManually" => "Handed over by hand (not scanned)",
        "MarkedMissing" => "Marked missing",
        "MissingPhotoAdded" => "Missing photo added",
        "Found" => "Found",
        "LostConfirmed" => "Confirmed lost",
        "ReturnedToCustomer" => "Returned to customer",
        _ => CamelSplit().Replace(type, " $1").Trim(),
    };

    [GeneratedRegex("(?<!^)([A-Z])")]
    private static partial Regex CamelSplit();

    private static string LineLabel(OrderItem i) =>
        string.IsNullOrWhiteSpace(i.GarmentTypeName) ? i.ServiceName : $"{i.GarmentTypeName} · {i.ServiceName}";

    private static string PieceLabel(GarmentPiece p)
    {
        var name = string.IsNullOrWhiteSpace(p.GarmentTypeName) ? p.ServiceName : $"{p.GarmentTypeName} · {p.ServiceName}";
        return string.IsNullOrWhiteSpace(p.ComponentLabel) ? name : $"{name} ({p.ComponentLabel})";
    }

    private static string? FirstNonEmpty(params string?[] values) =>
        values.FirstOrDefault(v => !string.IsNullOrWhiteSpace(v));

    private async Task<Dictionary<Guid, string>> NamesAsync(IEnumerable<Guid?> ids)
    {
        var list = ids.Where(i => i.HasValue).Select(i => i!.Value).Distinct().ToList();
        if (list.Count == 0) return new();
        return await _db.Users.AsNoTracking().IgnoreQueryFilters().Where(u => list.Contains(u.Id))
            .ToDictionaryAsync(u => u.Id, u => string.IsNullOrWhiteSpace(u.Name) ? "Staff" : u.Name!);
    }
}
