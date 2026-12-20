namespace Pezvo.API.Application.Services.DeliverySlots;

using System.Globalization;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Short care promises shown to customers on each line ("Premium: hand
/// finish…"). An admin-written level description (the care level's Benefits
/// text, first line) wins; these defaults are the fallback. One place only.
/// </summary>
public static class CarePromises
{
    public const string Regular = "Washed, ironed & neatly folded";
    public const string Premium = "Hand finish · hung on separate rack · delivered in garment bag";
    public const int MaxLength = 90;

    /// <summary>The promise for a line, or null when the line has no care level.</summary>
    public static string? For(string? code, string? adminText, DateTime? promisedByUtc, int? turnaroundHours)
    {
        code = CareLevelCodes.Normalize(code);
        if (code == null) return null;
        if (code == CareLevelCodes.Express)
        {
            if (promisedByUtc is DateTime p)
                return "Ready by " + Ist.Local(p).ToString("h:mm tt, d MMM", CultureInfo.InvariantCulture);
            return turnaroundHours is int h && h > 0 ? $"Ready in {h} hrs" : "Fastest turnaround";
        }
        var first = FirstLine(adminText);
        if (first != null) return first;
        return code == CareLevelCodes.Premium ? Premium : Regular;
    }

    private static string? FirstLine(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var line = text.Replace("\r", "").Split('\n').Select(l => l.Trim().TrimStart('•', '-', '*', ' '))
            .FirstOrDefault(l => l.Length > 0);
        if (line == null) return null;
        return line.Length > MaxLength ? line[..(MaxLength - 1)].TrimEnd() + "…" : line;
    }
}

/// <summary>
/// The extra customer-facing parts of an order detail that need settings or
/// other tables: promised time, earliest delivery day, garment list with
/// signed photos, garments received, per-line care promises.
/// </summary>
public class CustomerOrderExtras
{
    private readonly AppDbContext _db;
    private readonly IAzureBlobService _blob;
    private readonly TimeProvider _clock;

    public CustomerOrderExtras(AppDbContext db, IAzureBlobService blob, TimeProvider? clock = null)
    {
        _db = db;
        _blob = blob;
        _clock = clock ?? TimeProvider.System;
    }

    /// <summary>
    /// Promised-ready time: real pickup time (else the booked pickup slot end)
    /// plus the turnaround hours. Null for an unscheduled order not yet picked up.
    /// </summary>
    public static DateTime? PromisedBy(Order o, PickupSlot? pickupSlot, int standardHours, int expressHours)
    {
        DateTime? start = o.PickupCompletedAt ?? o.PickedUpAt;
        if (start == null && o.PickupDate is DateOnly d && pickupSlot != null) start = Ist.ToUtc(d, pickupSlot.EndTime);
        if (start == null) return null;
        return start.Value.AddHours(
            CareLevelPricing.TurnaroundHours(o.CareTurnaroundHours, o.IsExpressDelivery, standardHours, expressHours));
    }

    public async Task<OrderDetailDto> EnrichAsync(OrderDetailDto dto)
    {
        var o = await _db.Orders.AsNoTracking().Include(x => x.PickupSlot).Include(x => x.Items)
            .FirstOrDefaultAsync(x => x.Id == dto.Id);
        if (o == null) return dto;

        var slots = new DeliverySlotService(_db, _clock);
        var (std, exp) = await slots.TurnaroundSettingsAsync();
        var now = _clock.GetUtcNow().UtcDateTime;
        var promised = PromisedBy(o, o.PickupSlot, std, exp);
        DateOnly? earliestDate = DeliverySlotService.CustomerCanChange(o.Status)
            ? Ist.DateOf(DeliverySlotService.EarliestReadyUtc(o, o.PickupSlot, std, exp, now))
            : null;

        var pieces = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == o.Id && p.Stage != PieceStage.Voided)
            .OrderBy(p => p.CreatedAt).ThenBy(p => p.Seq)
            .ToListAsync();
        var garments = pieces.Select(p => new CustomerGarmentDto(
            p.Id, p.PieceCode, p.GarmentTypeName ?? p.ServiceName, p.ComponentLabel, p.Colour, p.Description,
            p.CareNotes, p.ConditionNotes, p.CareLevelCode,
            p.IntakePhotoUrls.Select(Sign).ToList())).ToList();

        int? receivedCount = o.GarmentsReceivedNotifiedAt != null || o.FacilityReceivedAt != null
            ? GarmentsReceivedNotifier.CountGarments(pieces, o.Items)
            : null;

        // Admin-written level texts, per service + level code.
        var serviceIds = o.Items.Where(i => i.CareLevelCode != null).Select(i => i.ServiceId).Distinct().ToList();
        var levelTexts = serviceIds.Count == 0
            ? new Dictionary<(Guid, string), string?>()
            : (await _db.ServiceTreatments.AsNoTracking()
                .Where(t => serviceIds.Contains(t.ServiceId) && t.Code != null)
                .Select(t => new { t.ServiceId, t.Code, t.Benefits, t.Description })
                .ToListAsync())
                .GroupBy(t => (t.ServiceId, t.Code!))
                .ToDictionary(g => g.Key, g => g.First().Benefits ?? g.First().Description);
        var itemsById = o.Items.ToDictionary(i => i.Id);
        var items = dto.Items.Select(i =>
        {
            if (!itemsById.TryGetValue(i.Id, out var src) || src.CareLevelCode == null) return i;
            var code = CareLevelCodes.Normalize(src.CareLevelCode) ?? src.CareLevelCode;
            return i with
            {
                CarePromise = CarePromises.For(code, levelTexts.GetValueOrDefault((src.ServiceId, code)),
                    promised, o.CareTurnaroundHours),
                CareLevelName = i.CareLevelName ?? LevelName(code),
            };
        }).ToList();

        return dto with
        {
            Items = items,
            PromisedBy = promised,
            EarliestDeliveryDate = earliestDate,
            Garments = garments,
            GarmentsReceivedCount = receivedCount,
        };
    }

    public static string? LevelName(string? code) => CareLevelCodes.Normalize(code) switch
    {
        CareLevelCodes.Regular => "Regular",
        CareLevelCodes.Premium => "Premium",
        CareLevelCodes.Express => "Express",
        _ => null,
    };

    private string Sign(string url)
    {
        try { return _blob.GenerateSasUrl(url, 60); } catch { return url; }
    }
}

/// <summary>
/// "We received your 7 garments" — sent once per order when the shop
/// finishes intake (tags released, or the untagged accept-intake).
/// </summary>
public class GarmentsReceivedNotifier
{
    private readonly AppDbContext _db;
    private readonly INotificationService _notify;
    private readonly TimeProvider _clock;

    public GarmentsReceivedNotifier(AppDbContext db, INotificationService notify, TimeProvider? clock = null)
    {
        _db = db;
        _notify = notify;
        _clock = clock ?? TimeProvider.System;
    }

    /// <summary>Tagged orders count their garment tags; others their billed quantity.</summary>
    public static int CountGarments(IReadOnlyCollection<GarmentPiece> activePieces, IEnumerable<OrderItem> items)
    {
        var topLevel = activePieces.Count(p => p.ParentPieceId == null && p.Stage != PieceStage.Voided);
        return topLevel > 0 ? topLevel : items.Sum(i => i.Quantity);
    }

    public static (string Title, string Body) Message(int count, bool hasPhotos) =>
        ("We've got your clothes",
            $"We received your {count} garment{(count == 1 ? "" : "s")} at the Pezvo shop. " +
            (hasPhotos ? "See photos in the app." : "Track them in the app."));

    /// <summary>Returns true when this call sent the push (first time only).</summary>
    public async Task<bool> NotifyOnceAsync(Guid orderId)
    {
        var now = _clock.GetUtcNow().UtcDateTime;
        // Claim atomically so two intake paths racing can't both send.
        var claimed = await _db.Orders
            .Where(o => o.Id == orderId && o.GarmentsReceivedNotifiedAt == null)
            .ExecuteUpdateAsync(s => s.SetProperty(o => o.GarmentsReceivedNotifiedAt, now));
        if (claimed == 0) return false;

        var order = await _db.Orders.AsNoTracking().Include(o => o.Items)
            .FirstAsync(o => o.Id == orderId);
        var pieces = await _db.GarmentPieces.AsNoTracking()
            .Where(p => p.OrderId == orderId && p.Stage != PieceStage.Voided)
            .ToListAsync();
        var count = CountGarments(pieces, order.Items);
        if (count <= 0) return false;
        var hasPhotos = pieces.Any(p => p.IntakePhotoUrls.Count > 0) || order.PickupPhotoUrls.Count > 0;
        var (title, body) = Message(count, hasPhotos);
        await _notify.SendNotificationAsync(order.UserId, title, body, NotificationType.OrderUpdate, order.Id);
        return true;
    }
}
