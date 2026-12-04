namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Creates historical (pre-app) orders from admin input. These are records of
/// work already done: no pickup is scheduled, no rider is assigned, no
/// notification, coins or coupons are involved, and workers ignore them because
/// they are saved directly as Delivered/Cancelled. Re-importing the same
/// order_ref is a no-op, so a file can be uploaded again safely.
/// </summary>
public class OrderImportService
{
    private readonly AppDbContext _db;
    private readonly ILogger<OrderImportService> _logger;

    public OrderImportService(AppDbContext db, ILogger<OrderImportService> logger)
    {
        _db = db;
        _logger = logger;
    }

    private sealed record CatalogueService(Guid Id, string Name, decimal Price, List<(Guid Id, string Name, decimal? Price)> Garments);

    public async Task<string> BuildSampleCsvAsync()
    {
        var services = await _db.Services
            .Where(s => s.IsActive)
            .OrderBy(s => s.SortOrder)
            .Select(s => new
            {
                s.Name,
                s.PricePerPiece,
                Garment = s.GarmentTypes.OrderBy(g => g.SortOrder).Select(g => new { g.Name, g.PriceOverride }).FirstOrDefault(),
            })
            .Take(2)
            .ToListAsync();
        var examples = services
            .Select(s => (s.Name, s.Garment?.Name, s.Garment?.PriceOverride ?? s.PricePerPiece))
            .ToList();
        return OrderImportPolicy.BuildSampleCsv(examples);
    }

    public async Task<ImportOrdersResponse> ImportAsync(List<ImportOrderDto> orders, bool dryRun, Guid adminId)
    {
        var batchId = Guid.NewGuid();
        var results = new List<ImportOrderResult>();
        if (orders.Count == 0)
            return new ImportOrdersResponse(batchId, dryRun, 0, 0, 0, results);
        if (orders.Count > OrderImportPolicy.MaxOrdersPerBatch)
        {
            results.Add(new("*", "error", $"Too many orders in one batch (max {OrderImportPolicy.MaxOrdersPerBatch})", null, null, null));
            return new ImportOrdersResponse(batchId, dryRun, 0, 0, 1, results);
        }

        var catalogue = (await _db.Services
                .Include(s => s.GarmentTypes)
                .AsNoTracking()
                .ToListAsync())
            .Select(s => new CatalogueService(s.Id, s.Name, s.PricePerPiece,
                s.GarmentTypes.Select(g => (g.Id, g.Name, g.PriceOverride)).ToList()))
            .ToList();

        var refs = orders.Select(o => (o.OrderRef ?? string.Empty).Trim()).Where(r => r.Length > 0).ToList();
        var refsUpper = refs.Select(r => r.ToUpperInvariant()).ToList();
        var existingRefs = (await _db.Orders
                .Where(o => o.ImportRef != null && refsUpper.Contains(o.ImportRef.ToUpper()))
                .Select(o => o.ImportRef!)
                .ToListAsync())
            .ToHashSet(StringComparer.OrdinalIgnoreCase);

        var today = OrderImportPolicy.TodayIst();
        var seenInBatch = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        int created = 0, skipped = 0, failed = 0;

        await using var tx = dryRun ? null : await _db.Database.BeginTransactionAsync();

        foreach (var o in orders)
        {
            var orderRef = (o.OrderRef ?? string.Empty).Trim();
            try
            {
                var problem = OrderImportPolicy.Validate(o, today);
                if (problem != null) { results.Add(new(orderRef, "error", problem, null, null, null)); failed++; continue; }

                if (!seenInBatch.Add(orderRef))
                { results.Add(new(orderRef, "error", "order_ref appears twice with different details in this file", null, null, null)); failed++; continue; }

                if (existingRefs.Contains(orderRef))
                { results.Add(new(orderRef, "skipped", "Already imported earlier (same order_ref)", null, null, null)); skipped++; continue; }

                // Resolve items against the catalogue.
                var items = new List<OrderItem>();
                decimal subTotal = 0;
                string? itemError = null;
                foreach (var it in o.Items)
                {
                    var svc = catalogue.FirstOrDefault(s => string.Equals(s.Name, it.Service.Trim(), StringComparison.OrdinalIgnoreCase));
                    if (svc == null) { itemError = $"Unknown service '{it.Service}'. Use the exact catalogue name."; break; }
                    (Guid Id, string Name, decimal? Price)? garment = null;
                    if (!string.IsNullOrWhiteSpace(it.Garment))
                    {
                        var g = svc.Garments.FirstOrDefault(x => string.Equals(x.Name, it.Garment.Trim(), StringComparison.OrdinalIgnoreCase));
                        if (g.Id == Guid.Empty) { itemError = $"Unknown garment '{it.Garment}' for service '{svc.Name}'"; break; }
                        garment = g;
                    }
                    var price = OrderImportPolicy.Round2(it.PricePerPiece ?? garment?.Price ?? svc.Price);
                    var lineTotal = OrderImportPolicy.Round2(price * it.Quantity);
                    subTotal += lineTotal;
                    items.Add(new OrderItem
                    {
                        Id = Guid.NewGuid(),
                        ServiceId = svc.Id,
                        GarmentTypeId = garment?.Id,
                        ServiceName = svc.Name,
                        GarmentTypeName = garment?.Name,
                        Quantity = it.Quantity,
                        PricePerPiece = price,
                        Subtotal = lineTotal,
                    });
                }
                if (itemError != null) { results.Add(new(orderRef, "error", itemError, null, null, null)); failed++; continue; }

                var discount = OrderImportPolicy.Round2(o.Discount ?? 0);
                if (discount > subTotal) { results.Add(new(orderRef, "error", "discount is larger than the order total", null, null, null)); failed++; continue; }
                var total = OrderImportPolicy.Round2(subTotal - discount);

                if (dryRun)
                { results.Add(new(orderRef, "valid", $"{o.Items.Count} item line(s)", null, null, total)); created++; continue; }

                var orderDate = OrderImportPolicy.ParseDate(o.OrderDate)!.Value;
                var deliveredDate = OrderImportPolicy.ParseDate(o.DeliveredDate) ?? orderDate;
                var status = OrderImportPolicy.ParseStatus(o.Status)!.Value;
                var payStatus = OrderImportPolicy.ParsePaymentStatus(o.PaymentStatus)!.Value;
                var payMethod = OrderImportPolicy.ParsePaymentMethod(o.PaymentMethod).Method;
                var phone = OrderImportPolicy.NormalizePhone(o.Phone)!;
                var name = o.CustomerName.Trim();

                // Customer: reuse by phone, else create a minimal record the same way phone orders do.
                var customer = await _db.Users.FirstOrDefaultAsync(u => u.Phone == phone);
                if (customer == null)
                {
                    customer = new User
                    {
                        Id = Guid.NewGuid(),
                        FirebaseUid = $"phone_{phone}",
                        Phone = phone,
                        Name = name,
                        PhoneVerified = false,
                        ReferralCode = "P" + Guid.NewGuid().ToString("N")[..7].ToUpperInvariant(),
                        Role = UserRole.Customer,
                        CreatedAt = OrderImportPolicy.IstInstant(orderDate, 9),
                        UpdatedAt = OrderImportPolicy.IstInstant(orderDate, 9),
                    };
                    _db.Users.Add(customer);
                    await _db.SaveChangesAsync();
                }
                else if (string.IsNullOrWhiteSpace(customer.Name))
                {
                    customer.Name = name;
                }

                // Address: the order needs one. Prefer the customer's saved default,
                // otherwise record what the sheet had (or a clearly-labelled placeholder).
                var address = await _db.Addresses
                    .Where(a => a.UserId == customer.Id && !a.IsDeleted)
                    .OrderByDescending(a => a.IsDefault).ThenBy(a => a.CreatedAt)
                    .FirstOrDefaultAsync();
                if (address == null || (!string.IsNullOrWhiteSpace(o.Address) && !address.AddressLine1.Equals(o.Address.Trim(), StringComparison.OrdinalIgnoreCase)))
                {
                    address = new Address
                    {
                        Id = Guid.NewGuid(),
                        UserId = customer.Id,
                        Label = "Imported",
                        AddressLine1 = string.IsNullOrWhiteSpace(o.Address) ? "Not recorded (imported order)" : o.Address.Trim(),
                        City = string.Empty,
                        Pincode = (o.Pincode ?? string.Empty).Trim(),
                        IsDefault = false,
                        CreatedAt = OrderImportPolicy.IstInstant(orderDate, 9),
                        UpdatedAt = OrderImportPolicy.IstInstant(orderDate, 9),
                    };
                    _db.Addresses.Add(address);
                }

                var seq = await _db.Database.SqlQueryRaw<int>(@"SELECT nextval('""OrderNumberSequence""') AS ""Value""").FirstAsync();
                var createdAt = OrderImportPolicy.IstInstant(orderDate, 9);
                var deliveredAt = OrderImportPolicy.IstInstant(deliveredDate, 18);

                var order = new Order
                {
                    Id = Guid.NewGuid(),
                    OrderNumber = $"PZV-{orderDate:yyyyMMdd}-{seq:D4}",
                    UserId = customer.Id,
                    AddressId = address.Id,
                    PickupSlotId = null,
                    PickupDate = orderDate,
                    Status = status,
                    SubTotal = subTotal,
                    AdminDiscount = discount,
                    TotalAmount = total,
                    PaymentStatus = status == OrderStatus.Cancelled && payStatus == PaymentStatus.Captured ? PaymentStatus.Refunded : payStatus,
                    PaymentMethod = payMethod,
                    PaidAt = payStatus == PaymentStatus.Captured ? deliveredAt : null,
                    Source = "import",
                    ImportRef = orderRef,
                    ImportBatchId = batchId,
                    SpecialInstructions = string.IsNullOrWhiteSpace(o.Notes) ? null : o.Notes.Trim(),
                    IsAwaitingCount = false,
                    CreatedAt = createdAt,
                    UpdatedAt = deliveredAt,
                    PickedUpAt = status == OrderStatus.Delivered ? createdAt : null,
                    DeliveredAt = status == OrderStatus.Delivered ? deliveredAt : null,
                };
                foreach (var it in items) { it.OrderId = order.Id; it.CreatedAt = createdAt; }
                order.Items = items;
                _db.Orders.Add(order);
                await _db.SaveChangesAsync();
                existingRefs.Add(orderRef);

                results.Add(new(orderRef, "created", null, order.OrderNumber, order.Id, total));
                created++;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Import of {OrderRef} failed", orderRef);
                results.Add(new(orderRef, "error", "Unexpected error while saving this order", null, null, null));
                failed++;
                _db.ChangeTracker.Clear();
            }
        }

        if (tx != null)
        {
            await tx.CommitAsync();
            _logger.LogInformation("Order import batch {BatchId} by {AdminId}: {Created} created, {Skipped} skipped, {Failed} failed",
                batchId, adminId, created, skipped, failed);
        }

        return new ImportOrdersResponse(batchId, dryRun, created, skipped, failed, results);
    }
}
