namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.DTOs.Rider;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public static class RiderEndpoints
{
    // Per-assignment throttle for remind-delivery-code. In-memory is enough:
    // it only guards against button-mashing, and a restart resetting it is
    // harmless (worst case one extra reminder push).
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<Guid, DateTime>
        DeliveryCodeReminders = new();
    private static readonly TimeSpan DeliveryCodeReminderCooldown = TimeSpan.FromSeconds(30);

    /// Helper: resolve or auto-create the Rider entity for the authenticated user.
    /// Defence-in-depth (C2): even though the /me/* routes are gated by the
    /// "RiderOnly" policy, we refuse to auto-provision a Rider row for a token
    /// whose role is not Rider — so a Customer/Admin token can never self-create
    /// a rider profile. Non-riders get a 403 via UnauthorizedAccessException.
    private static async Task<Rider> GetOrCreateRiderAsync(ClaimsPrincipal user, IRepository<Rider> riderRepo)
    {
        var userId = user.GetUserId();
        var rider = await riderRepo.Query().FirstOrDefaultAsync(r => r.UserId == userId);
        if (rider == null)
        {
            if (!user.IsInRole("Rider"))
                throw new UnauthorizedAccessException(
                    "Only rider accounts can access rider endpoints.");

            rider = new Rider
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                IsActive = true,
                IsAvailable = false
            };
            await riderRepo.AddAsync(rider);
            await riderRepo.SaveChangesAsync();
        }
        return rider;
    }

    /// The caller's own delivery that is still in hand (for the handover-check actions).
    private static async Task<(Guid OrderId, string? Error, int Status)> OpenDeliveryAsync(Guid assignmentId,
        ClaimsPrincipal user, IRepository<Rider> riderRepo, IRepository<OrderAssignment> assignmentRepo)
    {
        var rider = await GetOrCreateRiderAsync(user, riderRepo);
        var a = await assignmentRepo.Query().AsNoTracking()
            .FirstOrDefaultAsync(x => x.Id == assignmentId && x.RiderId == rider.Id);
        if (a == null || a.Type != AssignmentType.Delivery) return (Guid.Empty, "Delivery not found", 404);
        if (a.Status is not (AssignmentStatus.Accepted or AssignmentStatus.InProgress or AssignmentStatus.Assigned))
            return (Guid.Empty, "This delivery is already closed.", 400);
        return (a.OrderId, null, 200);
    }

    public static RouteGroupBuilder MapRiderEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/riders").WithTags("Riders").RequireAuthorization();

        group.MapGet("/", async (IRiderService riderService) =>
        {
            var result = await riderService.GetAllRidersAsync();
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        group.MapPost("/", async (CreateRiderRequest request, IRiderService riderService) =>
        {
            var result = await riderService.CreateRiderAsync(request);
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        // === "me" endpoints — resolve rider ID from JWT, auto-create if needed ===

        group.MapGet("/me/jobs", async (
            ClaimsPrincipal user,
            IRiderService riderService,
            IRepository<Rider> riderRepo,
            string? search,
            string? date) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            DateOnly? parsedDate = null;
            if (!string.IsNullOrWhiteSpace(date)
                && DateOnly.TryParse(date, out var d))
            {
                parsedDate = d;
            }
            var result = await riderService.GetRiderJobsAsync(rider.Id, search, parsedDate);
            return result.ToResult();
        }).RequireAuthorization("RiderOnly");

        group.MapGet("/me/job/{assignmentId:guid}", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<ServiceZone> zoneRepo,
            IAzureBlobService blobService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .Where(a => a.Id == assignmentId && a.RiderId == rider.Id)
                .Include(a => a.Order).ThenInclude(o => o.User)
                .Include(a => a.Order).ThenInclude(o => o.Address)
                .Include(a => a.Order).ThenInclude(o => o.PickupSlot)
                .Include(a => a.Order).ThenInclude(o => o.DeliverySlot)
                .Include(a => a.Order).ThenInclude(o => o.Items)
                .FirstOrDefaultAsync();

            if (assignment == null)
            {
                return Result<object>.NotFound("Assignment not found").ToResult();
            }

            var order = assignment.Order;
            var zones = await zoneRepo.Query().AsNoTracking().ToListAsync();
            var tags = OrderListTags.For(order, zones);
            var garmentCount = order.Items?.Sum(i => i.Quantity) ?? 0;
            string? pickupSlotDisplay = null;
            if (order.PickupSlot != null)
            {
                var slot = order.PickupSlot;
                pickupSlotDisplay = order.PickupDate.HasValue
                    ? $"{order.PickupDate.Value:dd MMM}, {slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}"
                    : $"{slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}";
            }

            static string MaskPhone(string p)
            {
                // Empty (email signup, phone not set yet) or scrubbed
                // deleted-account placeholder — nothing callable to show.
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return "";
                if (p.Length < 4) return p;
                return new string('X', p.Length - 4) + p[^4..];
            }

            static string? RealPhone(string p)
            {
                // Dialable number for the rider, or null when nothing callable
                // (email signup / scrubbed deleted-account placeholder).
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return null;
                return p;
            }

            var dto = new RiderAssignmentDto(
                assignment.Id,
                assignment.Type.ToString(),
                assignment.Status.ToString(),
                assignment.AssignedAt,
                null,
                assignment.CompletedAt,
                new RiderAssignmentOrderDto(
                    order.Id,
                    order.OrderNumber,
                    order.Status.ToString(),
                    garmentCount,
                    null,
                    order.SpecialInstructions,
                    false,
                    order.IsExpressDelivery,
                    order.IsUrgent,
                    pickupSlotDisplay,
                    (order.PickupPhotoUrls ?? new List<string>())
                        .Select(u => blobService.GenerateSasUrl(u, 60)).ToList(),
                    order.FacilityStage,
                    order.FacilityReceivedAt,
                    order.ProcessingStartedAt,
                    order.ReadyAt,
                    order.OutForDeliveryAt,
                    order.DeliveredAt,
                    order.IsAwaitingCount,
                    (order.Items ?? new List<OrderItem>())
                        .Select(i => new RiderAssignmentItemDto(
                            i.ServiceId,
                            i.GarmentTypeId,
                            i.ServiceTreatmentId,
                            i.ServiceName,
                            i.GarmentTypeName,
                            i.TreatmentName,
                            i.Quantity,
                            i.PricePerPiece,
                            i.CareLevelCode))
                        .ToList(),
                    TotalAmount: order.TotalAmount,
                    PaymentStatus: order.PaymentStatus.ToString(),
                    PaymentMethod: order.PaymentMethod?.ToString(),
                    WalletDiscount: order.WalletDiscount,
                    IsGoldenHour: order.IsGoldenHour,
                    GoldenHourCoins: order.GoldenHourCoins,
                BookedAt: order.CreatedAt,
                PickupDate: order.PickupDate?.ToString("yyyy-MM-dd"),
                PickupStart: order.PickupSlot?.StartTime.ToString("HH:mm"),
                PickupEnd: order.PickupSlot?.EndTime.ToString("HH:mm"),
                CareLevelCode: order.CareLevelCode,
                CareLevelName: order.CareLevelName,
                CareTurnaroundHours: order.CareTurnaroundHours,
                Area: tags.Area,
                CareKind: tags.CareKind,
                PremiumItemCount: tags.PremiumItemCount,
                TotalItemCount: tags.TotalItemCount,
                DeliveryDate: order.DeliveryDate?.ToString("yyyy-MM-dd"),
                DeliveryStart: order.DeliverySlot?.StartTime.ToString("HH:mm"),
                DeliveryEnd: order.DeliverySlot?.EndTime.ToString("HH:mm"),
                IsTest: order.IsTest,
                AlarmMode: order.AlarmMode.ToString(),
                AlarmChangedBy: order.AlarmChangedBy,
                AlarmChangedAt: order.AlarmChangedAt,
                AlarmReason: order.AlarmReason),
                new RiderAssignmentCustomerDto(
                    order.User?.Name ?? "",
                    MaskPhone(order.User?.Phone ?? ""),
                    RealPhone(order.User?.Phone ?? "")),
                new RiderAssignmentAddressDto(
                    string.IsNullOrEmpty(order.Address.Label) ? null : order.Address.Label,
                    order.Address.FullLine1,
                    order.Address.AddressLine2,
                    order.Address.City,
                    order.Address.Pincode,
                    order.Address.Lat,
                    order.Address.Lng));

            return Result<object>.Success(new { assignment = dto }).ToResult();
        }).RequireAuthorization("RiderOnly");

        group.MapGet("/me/earnings", async (ClaimsPrincipal user, IRiderService riderService, IRepository<Rider> riderRepo, string? period) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var result = await riderService.GetEarningsAsync(rider.Id, period);
            return result.ToResult();
        }).RequireAuthorization("RiderOnly");

        // GET /me/today-summary — the rider's day at a glance for the jobs
        // dashboard: pickups collected today, deliveries completed today, and
        // cash / UPI the rider recorded today via collect-payment. "Today" is
        // the IST calendar day. Read-only; derived from existing columns.
        group.MapGet("/me/today-summary", async (
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var istOffset = TimeSpan.FromHours(5.5);
            var istNow = DateTime.UtcNow + istOffset;
            var dayStartUtc = DateTime.SpecifyKind(istNow.Date, DateTimeKind.Utc) - istOffset;

            // A pickup is "done" once the rider confirmed collection at the
            // door (order.PickupCompletedAt), whatever the assignment moved to
            // afterwards (InTransitToFacility / ReceivedAtFacility / Completed).
            var pickupsDone = await assignmentRepo.Query()
                .CountAsync(a => a.RiderId == rider.Id
                    && a.Type == AssignmentType.Pickup
                    && (a.Status == AssignmentStatus.InTransitToFacility
                        || a.Status == AssignmentStatus.ReceivedAtFacility
                        || a.Status == AssignmentStatus.Completed)
                    && a.Order.PickupCompletedAt != null
                    && a.Order.PickupCompletedAt >= dayStartUtc);

            var deliveriesDone = await assignmentRepo.Query()
                .CountAsync(a => a.RiderId == rider.Id
                    && a.Type == AssignmentType.Delivery
                    && a.Status == AssignmentStatus.Completed
                    && a.CompletedAt != null
                    && a.CompletedAt >= dayStartUtc);

            // collect-payment only runs on this rider's own active delivery
            // assignments, so a paid-today Cash/UPI order on one of them is
            // money this rider took at the door.
            var collected = await assignmentRepo.Query()
                .Where(a => a.RiderId == rider.Id
                    && a.Type == AssignmentType.Delivery
                    && a.Order.PaidAt != null
                    && a.Order.PaidAt >= dayStartUtc
                    && (a.Order.PaymentMethod == PaymentMethod.Cash
                        || a.Order.PaymentMethod == PaymentMethod.Upi))
                .Select(a => new { a.OrderId, a.Order.PaymentMethod, a.Order.TotalAmount })
                .Distinct()
                .ToListAsync();

            return Result<object>.Success(new
            {
                pickupsDone,
                deliveriesDone,
                cashCollected = collected
                    .Where(c => c.PaymentMethod == PaymentMethod.Cash)
                    .Sum(c => c.TotalAmount),
                upiCollected = collected
                    .Where(c => c.PaymentMethod == PaymentMethod.Upi)
                    .Sum(c => c.TotalAmount),
            }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/{id}/remind-delivery-code — the rider is at the door and
        // the customer can't find the delivery code. Re-sends the "open the app
        // for your code" push. The code itself never goes in the push (lock
        // screen exposure) and is NOT rotated, so a code the customer already
        // sees stays valid. Throttled per assignment to stop notification spam.
        group.MapPost("/me/job/{assignmentId:guid}/remind-delivery-code", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            INotificationService notifService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<object>.NotFound("Assignment not found").ToResult();
            if (assignment.Type != AssignmentType.Delivery)
                return Result<object>.Failure("Only delivery jobs have a customer code.").ToResult();
            if (assignment.Status != AssignmentStatus.Accepted
                && assignment.Status != AssignmentStatus.InProgress
                && assignment.Status != AssignmentStatus.Assigned)
                return Result<object>.Failure(
                    $"This delivery is not active (status {assignment.Status}).").ToResult();

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();
            if (order.Status != OrderStatus.OutForDelivery || string.IsNullOrWhiteSpace(order.DeliveryOtpHash))
                return Result<object>.Failure(
                    "No delivery code is active for this order. Ask the shop to check the order.").ToResult();

            var now = DateTime.UtcNow;
            if (DeliveryCodeReminders.TryGetValue(assignmentId, out var last)
                && now - last < DeliveryCodeReminderCooldown)
            {
                var wait = (int)Math.Ceiling((DeliveryCodeReminderCooldown - (now - last)).TotalSeconds);
                return Result<object>.Failure(
                    $"Reminder already sent. You can send another in {wait} seconds.").ToResult();
            }
            DeliveryCodeReminders[assignmentId] = now;

            await notifService.SendNotificationAsync(
                order.UserId,
                "Your rider is waiting at the door",
                $"Open the Pezvo app to see the delivery code for order #{order.OrderNumber} and share it with your rider.",
                NotificationType.OrderUpdate,
                order.Id);

            return Result<object>.Success(new
            {
                sent = true,
                retryAfterSeconds = (int)DeliveryCodeReminderCooldown.TotalSeconds,
            }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // Rider job history — completed/cancelled assignments for the signed-in rider.
        // Used by the operations app History tab (Screens 9 & 10 of the wireframes).
        // Optional query params: ?limit=50 &offset=0 &type=Pickup|Delivery
        group.MapGet("/me/jobs/history", async (
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<ServiceZone> zoneRepo,
            IAzureBlobService blobService,
            int? limit,
            int? offset,
            string? type) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var take = Math.Clamp(limit ?? 50, 1, 200);
            var skip = Math.Max(offset ?? 0, 0);

            // Pickups now "complete" as ReceivedAtFacility (two-sided drop-off
            // handshake) while deliveries still complete as Completed. History
            // should surface both terminal states.
            var query = assignmentRepo.Query()
                .Where(a => a.RiderId == rider.Id
                    && (a.Status == AssignmentStatus.Completed
                        || a.Status == AssignmentStatus.ReceivedAtFacility));

            if (!string.IsNullOrWhiteSpace(type))
            {
                if (Enum.TryParse<AssignmentType>(type, true, out var parsedType))
                {
                    query = query.Where(a => a.Type == parsedType);
                }
            }

            var assignments = await query
                .Include(a => a.Order).ThenInclude(o => o.User)
                .Include(a => a.Order).ThenInclude(o => o.Address)
                .Include(a => a.Order).ThenInclude(o => o.PickupSlot)
                .Include(a => a.Order).ThenInclude(o => o.DeliverySlot)
                .Include(a => a.Order).ThenInclude(o => o.Items)
                .OrderByDescending(a => a.CompletedAt ?? a.UpdatedAt)
                .Skip(skip)
                .Take(take)
                .ToListAsync();

            static string MaskPhone(string p)
            {
                // Empty (email signup, phone not set yet) or scrubbed
                // deleted-account placeholder — nothing callable to show.
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return "";
                if (p.Length < 4) return p;
                return new string('X', p.Length - 4) + p[^4..];
            }

            static string? RealPhone(string p)
            {
                // Dialable number for the rider, or null when nothing callable
                // (email signup / scrubbed deleted-account placeholder).
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return null;
                return p;
            }

            var pickupJobs = new List<RiderAssignmentDto>();
            var deliveryJobs = new List<RiderAssignmentDto>();

            var zones = await zoneRepo.Query().AsNoTracking().ToListAsync();
            foreach (var a in assignments)
            {
                var order = a.Order;
                var tags = OrderListTags.For(order, zones);
                var garmentCount = order.Items?.Sum(i => i.Quantity) ?? 0;
                string? pickupSlotDisplay = null;
                if (order.PickupSlot != null)
                {
                    var slot = order.PickupSlot;
                    pickupSlotDisplay = order.PickupDate.HasValue
                    ? $"{order.PickupDate.Value:dd MMM}, {slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}"
                    : $"{slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}";
                }

                var dto = new RiderAssignmentDto(
                    a.Id,
                    a.Type.ToString(),
                    a.Status.ToString(),
                    a.AssignedAt,
                    null,
                    a.CompletedAt,
                    new RiderAssignmentOrderDto(
                        order.Id,
                        order.OrderNumber,
                        order.Status.ToString(),
                        garmentCount,
                        null,
                        order.SpecialInstructions,
                        false,
                        order.IsExpressDelivery,
                        order.IsUrgent,
                        pickupSlotDisplay,
                        (order.PickupPhotoUrls ?? new List<string>())
                            .Select(u => blobService.GenerateSasUrl(u, 60)).ToList(),
                        order.FacilityStage,
                        order.FacilityReceivedAt,
                        order.ProcessingStartedAt,
                        order.ReadyAt,
                        order.OutForDeliveryAt,
                        order.DeliveredAt,
                        WalletDiscount: order.WalletDiscount,
                        IsGoldenHour: order.IsGoldenHour,
                        GoldenHourCoins: order.GoldenHourCoins,
                BookedAt: order.CreatedAt,
                PickupDate: order.PickupDate?.ToString("yyyy-MM-dd"),
                PickupStart: order.PickupSlot?.StartTime.ToString("HH:mm"),
                PickupEnd: order.PickupSlot?.EndTime.ToString("HH:mm"),
                CareLevelCode: order.CareLevelCode,
                CareLevelName: order.CareLevelName,
                CareTurnaroundHours: order.CareTurnaroundHours,
                Area: tags.Area,
                CareKind: tags.CareKind,
                PremiumItemCount: tags.PremiumItemCount,
                TotalItemCount: tags.TotalItemCount,
                DeliveryDate: order.DeliveryDate?.ToString("yyyy-MM-dd"),
                DeliveryStart: order.DeliverySlot?.StartTime.ToString("HH:mm"),
                DeliveryEnd: order.DeliverySlot?.EndTime.ToString("HH:mm"),
                IsTest: order.IsTest,
                AlarmMode: order.AlarmMode.ToString(),
                AlarmChangedBy: order.AlarmChangedBy,
                AlarmChangedAt: order.AlarmChangedAt,
                AlarmReason: order.AlarmReason),
                    new RiderAssignmentCustomerDto(
                        order.User?.Name ?? "",
                        MaskPhone(order.User?.Phone ?? ""),
                        RealPhone(order.User?.Phone ?? "")),
                    new RiderAssignmentAddressDto(
                        string.IsNullOrEmpty(order.Address.Label) ? null : order.Address.Label,
                        order.Address.FullLine1,
                        order.Address.AddressLine2,
                        order.Address.City,
                        order.Address.Pincode,
                        order.Address.Lat,
                        order.Address.Lng));

                if (a.Type == AssignmentType.Pickup) pickupJobs.Add(dto);
                else deliveryJobs.Add(dto);
            }

            var totalCompleted = await assignmentRepo.Query()
                .CountAsync(a => a.RiderId == rider.Id
                    && (a.Status == AssignmentStatus.Completed
                        || a.Status == AssignmentStatus.ReceivedAtFacility));

            // History never contains InTransit or AtFacility assignments, so
            // ToDropJobs / AtFacilityJobs are always empty here — shape is
            // kept consistent for the client.
            var response = new RiderJobsResponseDto(
                pickupJobs,
                new List<RiderAssignmentDto>(),
                new List<RiderAssignmentDto>(),
                deliveryJobs,
                pickupJobs.Count + deliveryJobs.Count,
                totalCompleted);

            return Result<RiderJobsResponseDto>.Success(response).ToResult();
        }).RequireAuthorization("RiderOnly");

        group.MapPatch("/me/availability", async (ClaimsPrincipal user, AvailabilityRequest request, IRiderService riderService, IRepository<Rider> riderRepo) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var result = await riderService.UpdateAvailabilityAsync(rider.Id, request.IsAvailable);
            return result.ToResult();
        }).RequireAuthorization("RiderOnly");

        group.MapPatch("/me/location", async (ClaimsPrincipal user, LocationUpdateRequest request, IRiderService riderService, IRepository<Rider> riderRepo) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var result = await riderService.UpdateLocationAsync(rider.Id, request);
            return result.ToResult();
        }).WithValidation<LocationUpdateRequest>().RequireAuthorization("RiderOnly");

        // === Rider job action endpoints ===

        // GET /me/current-offer — returns the rider's active Offered assignment (if any)
        // with secondsRemaining so the app can resume the countdown on a cold start.
        group.MapGet("/me/current-offer", async (
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRiderService riderService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var now = DateTime.UtcNow;
            var offer = await assignmentRepo.Query()
                .Where(a => a.RiderId == rider.Id
                    && a.Status == AssignmentStatus.Offered
                    && a.OfferExpiresAt != null
                    && a.OfferExpiresAt > now)
                .Include(a => a.Order).ThenInclude(o => o.User)
                .Include(a => a.Order).ThenInclude(o => o.Address)
                .Include(a => a.Order).ThenInclude(o => o.PickupSlot)
                .Include(a => a.Order).ThenInclude(o => o.DeliverySlot)
                .Include(a => a.Order).ThenInclude(o => o.Items)
                .OrderBy(a => a.OfferExpiresAt)
                .FirstOrDefaultAsync();

            if (offer == null)
                return Result<object>.Success(new { assignment = (RiderAssignmentDto?)null }).ToResult();

            var dto = riderService.ToAssignmentDto(offer);
            return Result<object>.Success(new { assignment = dto }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/self-assign { orderId } — solo-operator fast path.
        // Lets the caller grab a pickup for themselves WITHOUT the offer/accept
        // handshake: it creates a Pickup assignment DIRECTLY in Accepted (skips
        // Offered, no OfferExpiresAt). Gated by RiderOnly, which an Operator's
        // token satisfies via its "Rider" role claim. The downstream pickup
        // flow (/arrived, /photos, /items, /confirm-pickup) is reused unchanged.
        group.MapPost("/me/job/self-assign", async (
            SelfAssignRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRiderService riderService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var order = await orderRepo.GetByIdAsync(request.OrderId);
            if (order == null)
                return Result<object>.NotFound("Order not found").ToResult();

            // Pickup-eligible only. Same pre-pickup order states the offer/accept
            // path works from — anything past this already has (or had) a rider.
            if (order.Status != OrderStatus.Pending
                && order.Status != OrderStatus.Confirmed
                && order.Status != OrderStatus.RiderAssigned)
            {
                return Result<object>.Failure(
                    $"Order is not available for pickup (status {order.Status}).").ToResult();
            }

            var now = DateTime.UtcNow;
            var assignment = new OrderAssignment
            {
                Id = Guid.NewGuid(),
                OrderId = order.Id,
                RiderId = rider.Id,
                Type = AssignmentType.Pickup,
                // Skip the Offered stage entirely: the operator is claiming the
                // job directly, so it lands in Accepted with no offer window.
                Status = AssignmentStatus.Accepted,
                AssignedAt = now,
                AcceptedAt = now,
                CreatedAt = now,
                UpdatedAt = now,
            };
            await assignmentRepo.AddAsync(assignment);

            try
            {
                await assignmentRepo.SaveChangesAsync();
            }
            catch (DbUpdateException)
            {
                // The partial unique index on OrderAssignments (OrderId, Type)
                // WHERE Status IN (Offered, Accepted, InProgress, InTransitToFacility)
                // rejected the insert: another rider/operator already has an
                // active pickup for this order. Detach and report the race.
                assignmentRepo.Remove(assignment);
                try { await assignmentRepo.SaveChangesAsync(); } catch { /* best-effort */ }
                return Results.Conflict(new
                {
                    success = false,
                    code = "already_taken",
                    message = "This pickup has already been taken."
                });
            }

            // Re-load the assignment with the full Order graph so we can return
            // the same job-detail shape the other /me/job endpoints return.
            var created = await assignmentRepo.Query()
                .Where(a => a.Id == assignment.Id)
                .Include(a => a.Order).ThenInclude(o => o.User)
                .Include(a => a.Order).ThenInclude(o => o.Address)
                .Include(a => a.Order).ThenInclude(o => o.PickupSlot)
                .Include(a => a.Order).ThenInclude(o => o.DeliverySlot)
                .Include(a => a.Order).ThenInclude(o => o.Items)
                .FirstOrDefaultAsync();

            var dto = created != null ? riderService.ToAssignmentDto(created) : null;
            return Result<object>.Success(new { assignment = dto }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/counter-order — operator creates a WALK-IN order at the shop
        // for a customer who dropped items directly (may have no app/account).
        // Skips pickup; the order starts "received at facility". Operator-only.
        group.MapPost("/me/counter-order", async (
            CounterOrderRequest request,
            ClaimsPrincipal user,
            IOrderService orderService) =>
        {
            var operatorUserId = user.GetUserId();
            var result = await orderService.CreateCounterOrderAsync(operatorUserId, request);
            return result.ToResult();
        }).RequireAuthorization("OperatorOnly");

        // GET /me/available-pickups — solo-operator dashboard feed.
        // Read-only. Lists orders that are eligible for a fresh pickup grab
        // (the same states POST /me/job/self-assign accepts: Pending /
        // Confirmed / RiderAssigned) that do NOT already have an active Pickup
        // assignment — i.e. nobody is currently handling their pickup. The
        // operator app renders each as a "Start pickup" card and calls
        // self-assign to claim it. Returns the same job-detail assignment shape
        // (with an empty assignment Id, since none exists yet) so the client can
        // reuse its AssignmentModel parser. Gated by RiderOnly, satisfied by an
        // Operator token's "Rider" role claim.
        group.MapGet("/me/available-pickups", async (
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRepository<ServiceZone> zoneRepo) =>
        {
            // Ensure the caller is a real rider/operator (403 otherwise).
            await GetOrCreateRiderAsync(user, riderRepo);

            // Order ids that already have a Pickup assignment in an active
            // status — the exact set the partial unique index guards against,
            // so this mirrors what self-assign would reject as "already taken".
            var activeStatuses = new[]
            {
                AssignmentStatus.Offered,
                AssignmentStatus.Accepted,
                AssignmentStatus.InProgress,
                AssignmentStatus.InTransitToFacility,
            };
            var busyOrderIds = await assignmentRepo.Query()
                .Where(a => a.Type == AssignmentType.Pickup
                    && activeStatuses.Contains(a.Status))
                .Select(a => a.OrderId)
                .Distinct()
                .ToListAsync();

            var orders = await orderRepo.Query()
                .Where(o => (o.Status == OrderStatus.Pending
                        || o.Status == OrderStatus.Confirmed
                        || o.Status == OrderStatus.RiderAssigned)
                    && !busyOrderIds.Contains(o.Id))
                .Include(o => o.User)
                .Include(o => o.Address)
                .Include(o => o.PickupSlot)
                .Include(o => o.Items)
                // Soonest scheduled pickup first; unscheduled fall back to age.
                .OrderBy(o => o.PickupDate)
                .ThenBy(o => o.CreatedAt)
                .ToListAsync();

            static string MaskPhone(string p)
            {
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return "";
                if (p.Length < 4) return p;
                return new string('X', p.Length - 4) + p[^4..];
            }

            static string? RealPhone(string p)
            {
                if (string.IsNullOrEmpty(p) || p.StartsWith("del_")) return null;
                return p;
            }

            var zones = await zoneRepo.Query().AsNoTracking().ToListAsync();
            var pickups = orders.Select(order =>
            {
                var tags = OrderListTags.For(order, zones);
                var garmentCount = order.Items?.Sum(i => i.Quantity) ?? 0;
                string? pickupSlotDisplay = null;
                if (order.PickupSlot != null)
                {
                    var slot = order.PickupSlot;
                    pickupSlotDisplay = order.PickupDate.HasValue
                        ? $"{order.PickupDate.Value:dd MMM}, {slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}"
                        : $"{slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}";
                }

                // No assignment exists yet — the operator claims one via
                // self-assign. Surface the order under a placeholder assignment
                // (empty Id) so the client's AssignmentModel parser is reused.
                return new RiderAssignmentDto(
                    Guid.Empty,
                    AssignmentType.Pickup.ToString(),
                    order.Status.ToString(),
                    order.CreatedAt,
                    null,
                    null,
                    new RiderAssignmentOrderDto(
                        order.Id,
                        order.OrderNumber,
                        order.Status.ToString(),
                        garmentCount,
                        null,
                        order.SpecialInstructions,
                        false,
                        order.IsExpressDelivery,
                        order.IsUrgent,
                        pickupSlotDisplay,
                        null,
                        TotalAmount: order.TotalAmount,
                        PaymentStatus: order.PaymentStatus.ToString(),
                        PaymentMethod: order.PaymentMethod?.ToString(),
                        WalletDiscount: order.WalletDiscount,
                        IsGoldenHour: order.IsGoldenHour,
                        GoldenHourCoins: order.GoldenHourCoins,
                BookedAt: order.CreatedAt,
                PickupDate: order.PickupDate?.ToString("yyyy-MM-dd"),
                PickupStart: order.PickupSlot?.StartTime.ToString("HH:mm"),
                PickupEnd: order.PickupSlot?.EndTime.ToString("HH:mm"),
                CareLevelCode: order.CareLevelCode,
                CareLevelName: order.CareLevelName,
                CareTurnaroundHours: order.CareTurnaroundHours,
                Area: tags.Area,
                CareKind: tags.CareKind,
                PremiumItemCount: tags.PremiumItemCount,
                TotalItemCount: tags.TotalItemCount,
                DeliveryDate: order.DeliveryDate?.ToString("yyyy-MM-dd"),
                DeliveryStart: order.DeliverySlot?.StartTime.ToString("HH:mm"),
                DeliveryEnd: order.DeliverySlot?.EndTime.ToString("HH:mm"),
                IsTest: order.IsTest,
                AlarmMode: order.AlarmMode.ToString(),
                AlarmChangedBy: order.AlarmChangedBy,
                AlarmChangedAt: order.AlarmChangedAt,
                AlarmReason: order.AlarmReason),
                    new RiderAssignmentCustomerDto(
                        order.User?.Name ?? "",
                        MaskPhone(order.User?.Phone ?? ""),
                        RealPhone(order.User?.Phone ?? "")),
                    new RiderAssignmentAddressDto(
                        string.IsNullOrEmpty(order.Address.Label) ? null : order.Address.Label,
                        order.Address.FullLine1,
                        order.Address.AddressLine2,
                        order.Address.City,
                        order.Address.Pincode,
                        order.Address.Lat,
                        order.Address.Lng));
            }).ToList();

            return Result<object>.Success(pickups).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/{id}/accept — wireframe screen 2b.
        // Optimistic concurrency + expiry guard. First rider wins; second gets 409.
        group.MapPost("/me/job/{assignmentId:guid}/accept", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRealtimePusher pusher,
            IGarmentService garments) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<object>.NotFound("Assignment not found").ToResult();

            // Gate 1: only Offered assignments can be accepted.
            if (assignment.Status != AssignmentStatus.Offered)
            {
                return Results.Conflict(new
                {
                    success = false,
                    code = "offer_not_available",
                    message = "This offer is no longer available."
                });
            }

            // Gate 2: expiry window must not have passed.
            if (assignment.OfferExpiresAt is DateTime exp && exp < DateTime.UtcNow)
            {
                assignment.Status = AssignmentStatus.Expired;
                assignment.UpdatedAt = DateTime.UtcNow;
                assignmentRepo.Update(assignment);
                await assignmentRepo.SaveChangesAsync();
                return Results.Conflict(new
                {
                    success = false,
                    code = "offer_expired",
                    message = "This offer has expired."
                });
            }

            // Garment-tracked orders can't leave the facility until the
            // garment check passes (same gate as Ready / dispatch).
            if (assignment.Type == AssignmentType.Delivery)
            {
                var gateOrder = await orderRepo.GetByIdAsync(assignment.OrderId);
                var gate = gateOrder == null ? null : await garments.ReadyBlockAsync(gateOrder);
                if (gate != null) return Result<object>.Failure(gate).ToResult();
            }

            var acceptedAt = DateTime.UtcNow;
            assignment.Status = AssignmentStatus.Accepted;
            assignment.AcceptedAt = acceptedAt;
            assignment.UpdatedAt = acceptedAt;
            assignmentRepo.Update(assignment);

            // For a Delivery assignment, accepting it means the rider has
            // committed to transporting the cleaned clothes — flip the
            // order to OutForDelivery now. This hands ownership from the
            // facility (who no longer needs it on their dashboard) to the
            // rider, and gives the customer tracker a real "on the way"
            // state the moment the delivery begins. Pickup assignments
            // stay on their existing status here; they transition in
            // /arrived and /confirm-pickup.
            Order? deliveryOrder = null;
            if (assignment.Type == AssignmentType.Delivery)
            {
                var order = await orderRepo.GetByIdAsync(assignment.OrderId);
                if (order != null)
                {
                    deliveryOrder = order;
                    order.Status = OrderStatus.OutForDelivery;
                    order.OutForDeliveryAt ??= acceptedAt;
                    // Clear the facility sub-stage so effectiveStatus
                    // rolls cleanly from "Ready" to "OutForDelivery".
                    order.FacilityStage = null;
                    // Generate a fresh 4-digit delivery OTP. The customer
                    // sees the plaintext in their app while OFD; the rider
                    // types it into confirm-delivery. We store plaintext
                    // alongside the hash (short-lived) so the owner can
                    // display it. It's cleared on confirm-delivery.
                    var deliveryOtp = RandomNumberGenerator
                        .GetInt32(1000, 10000).ToString("D4");
                    order.DeliveryOtp = deliveryOtp;
                    order.DeliveryOtpHash = HashDeliveryOtp(deliveryOtp);
                    order.UpdatedAt = acceptedAt;
                    orderRepo.Update(order);
                }
            }

            try
            {
                await assignmentRepo.SaveChangesAsync();
            }
            catch (DbUpdateConcurrencyException)
            {
                // xmin changed — another rider won the race (or a sweep expired it).
                return Results.Conflict(new
                {
                    success = false,
                    code = "offer_lost",
                    message = "Another rider accepted this job first."
                });
            }

            // Realtime: a delivery accept flips the order to OutForDelivery, so
            // nudge the customer's tracker to refresh with the new status (M4).
            // Fire-and-forget — the write is already committed.
            if (deliveryOrder != null)
            {
                _ = pusher.PushToUserAsync(deliveryOrder.UserId, "OrderUpdated", new
                {
                    orderId = deliveryOrder.Id,
                    orderNumber = deliveryOrder.OrderNumber,
                    status = deliveryOrder.Status.ToString(),
                });
            }

            return Result<object>.Success(new { assignmentId = assignment.Id }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/{id}/decline — rider rejects the offer; opens the order to re-dispatch.
        group.MapPost("/me/job/{assignmentId:guid}/decline", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<bool>.NotFound("Assignment not found").ToResult();

            if (assignment.Status != AssignmentStatus.Offered)
                return Result<bool>.Failure("Only offered assignments can be declined.").ToResult();

            assignment.Status = AssignmentStatus.Declined;
            assignment.UpdatedAt = DateTime.UtcNow;
            assignmentRepo.Update(assignment);
            await assignmentRepo.SaveChangesAsync();

            return Result<bool>.Success(true).ToResult();
        }).RequireAuthorization("RiderOnly");

        // Mark rider as arrived at pickup/delivery location
        group.MapPatch("/me/job/{assignmentId:guid}/arrived", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            INotificationService notifService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<bool>.NotFound("Assignment not found").ToResult();

            // State guard (M14): /arrived may only fire on an active assignment
            // the rider is still working. Reject stale/duplicate calls on
            // assignments that have already moved past the arrival step
            // (e.g. already PickedUp/InProcess, dropped at facility, completed,
            // cancelled/expired/declined). Mirror the whitelist confirm-pickup
            // uses so a late tap can't rewind order.Status.
            if (assignment.Status != AssignmentStatus.Accepted
                && assignment.Status != AssignmentStatus.InProgress
                && assignment.Status != AssignmentStatus.Assigned)
            {
                return Result<bool>.Failure(
                    $"Cannot mark arrived from assignment status {assignment.Status}.").ToResult();
            }

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);

            // For a pickup, only allow the arrival transition from the
            // pre-pickup order states. Prevents re-arming a pickup OTP / moving
            // an order back to PickupInProgress once it has entered the
            // facility pipeline or beyond.
            if (order != null && assignment.Type == AssignmentType.Pickup)
            {
                var canArrivePickup =
                    order.Status == OrderStatus.Pending
                    || order.Status == OrderStatus.Confirmed
                    || order.Status == OrderStatus.RiderAssigned
                    || order.Status == OrderStatus.PickupInProgress;
                if (!canArrivePickup)
                    return Result<bool>.Failure(
                        $"Cannot mark arrived: order already at status {order.Status}.").ToResult();
            }

            assignment.Status = AssignmentStatus.InProgress;
            assignment.UpdatedAt = DateTime.UtcNow;
            assignmentRepo.Update(assignment);

            if (order != null && assignment.Type == AssignmentType.Delivery
                && !string.IsNullOrWhiteSpace(order.DeliveryOtp))
            {
                // Rider has arrived to deliver. Nudge the customer to open the
                // app for the code — the OTP itself must NOT go in the push:
                // notification banners show on the lock screen, where anyone
                // near the phone could read the code and accept the delivery.
                await notifService.SendNotificationAsync(
                    order.UserId,
                    "Your rider has arrived",
                    $"Open the Pezvo app to see the delivery code for order #{order.OrderNumber} and share it with your rider.",
                    NotificationType.OrderUpdate,
                    order.Id);
            }

            if (order != null && assignment.Type == AssignmentType.Pickup)
            {
                // Pickup: rider has arrived at the customer's doorstep.
                // Delivery: the order already transitioned to OutForDelivery
                //   when the rider accepted the delivery assignment, so
                //   /arrived is purely an assignment state change and must
                //   NOT touch order.Status here — otherwise a rider hitting
                //   Arrived before collecting clothes from the facility
                //   would prematurely drop the order off the facility
                //   dashboard.
                order.Status = OrderStatus.PickupInProgress;
                // Rotate a fresh operational OTP when the rider arrives so
                // legacy orders and retried pickups always have a code that
                // can be displayed inside the customer app.
                var pickupOtp = RandomNumberGenerator
                    .GetInt32(1000, 10000)
                    .ToString("D4");
                order.PickupOtp = pickupOtp;
                order.PickupOtpHash = HashDeliveryOtp(pickupOtp);
                order.UpdatedAt = DateTime.UtcNow;
                orderRepo.Update(order);
            }

            await assignmentRepo.SaveChangesAsync();
            return Result<bool>.Success(true).ToResult();
        }).RequireAuthorization("RiderOnly");

        // PATCH /me/job/{id}/items — rider replaces the order's items with the
        // counted-at-pickup list. Used in the "customer skipped count" flow
        // where the order was created with no items and IsAwaitingCount=true.
        // Recalculates SubTotal/TotalAmount server-side from current catalog
        // prices and broadcasts OrderUpdated via SignalR so the customer sees
        // the bill live. Locked once the order has moved past pickup.
        group.MapPatch("/me/job/{assignmentId:guid}/items", async (
            Guid assignmentId,
            UpdateOrderItemsRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IOrderService orderService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null)
                return Result<Application.DTOs.Order.OrderDetailDto>.NotFound("Assignment not found").ToResult();

            // Only pickup assignments can edit items, and only while the rider
            // still has the bag — once handed off (InTransitToFacility ->),
            // the facility is the authority and the rider endpoint is locked.
            if (assignment.Type != Domain.Enums.AssignmentType.Pickup)
                return Result<Application.DTOs.Order.OrderDetailDto>.Failure(
                    "Only pickup assignments can edit items.").ToResult();

            if (assignment.Status != Domain.Enums.AssignmentStatus.Accepted
                && assignment.Status != Domain.Enums.AssignmentStatus.InProgress
                && assignment.Status != Domain.Enums.AssignmentStatus.Assigned)
            {
                return Result<Application.DTOs.Order.OrderDetailDto>.Failure(
                    $"Items cannot be edited from assignment status {assignment.Status}.").ToResult();
            }

            return (await orderService.UpdateOrderItemsAsync(assignment.OrderId, request.Items, request.CareLevel)).ToResult();
        }).RequireAuthorization("RiderOnly");

        // Upload pickup photos — persists via blob service and appends to the
        // order's PickupPhotoUrls so the history detail screen can render them.
        group.MapPost("/me/job/{assignmentId:guid}/photos", async (
            Guid assignmentId,
            HttpRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<List<string>>.NotFound("Assignment not found").ToResult();

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);
            if (order == null) return Result<List<string>>.NotFound("Order not found").ToResult();

            if (!request.HasFormContentType)
                return Result<List<string>>.Failure("Content-Type must be multipart/form-data").ToResult();

            var form = await request.ReadFormAsync();
            var files = form.Files.GetFiles("photos");
            if (files.Count == 0)
                return Result<List<string>>.Failure("No photos provided").ToResult();

            var folder = $"pickup-photos/{order.Id}/";
            var newUrls = new List<string>();
            foreach (var file in files)
            {
                if (file.Length > 5 * 1024 * 1024)
                    return Result<List<string>>.Failure($"File '{file.FileName}' exceeds 5MB limit").ToResult();

                using var stream = file.OpenReadStream();
                var url = await blobService.UploadPhotoAsync(
                    stream,
                    file.FileName,
                    file.ContentType ?? "image/jpeg",
                    folder);
                newUrls.Add(url);
            }

            order.PickupPhotoUrls.AddRange(newUrls);
            order.PickupPhotoCount = order.PickupPhotoUrls.Count;
            order.PhotosUploadedAt = DateTime.UtcNow;
            order.PickupPhotosBlobFolder = folder;
            order.UpdatedAt = DateTime.UtcNow;
            orderRepo.Update(order);
            await orderRepo.SaveChangesAsync();

            return Result<List<string>>.Success(newUrls).ToResult();
        }).DisableAntiforgery().RequireAuthorization("RiderOnly");

        // Confirm pickup with the server-generated operational OTP displayed
        // inside the customer's Pezvo app. This never uses the SMS provider.
        group.MapPatch("/me/job/{assignmentId:guid}/confirm-pickup", async (
            Guid assignmentId,
            ConfirmPickupRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRealtimePusher pusher) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<bool>.NotFound("Assignment not found").ToResult();

            // confirm-pickup is ONLY valid on an active Pickup assignment.
            // Calling it on a Delivery assignment (or on a Pickup that
            // already dropped off) previously rolled orders back from
            // OutForDelivery → PickedUp and clobbered the rider's
            // delivery-assignment state. Hard reject both.
            if (assignment.Type != AssignmentType.Pickup)
                return Result<bool>.Failure(
                    "Only pickup assignments can be confirmed via confirm-pickup.").ToResult();

            if (assignment.Status != AssignmentStatus.Accepted
                && assignment.Status != AssignmentStatus.InProgress
                && assignment.Status != AssignmentStatus.Assigned)
            {
                return Result<bool>.Failure(
                    $"Pickup cannot be confirmed from status {assignment.Status}.").ToResult();
            }

            var order = await orderRepo.Query().Include(o => o.Items)
                .FirstOrDefaultAsync(o => o.Id == assignment.OrderId);
            if (order == null)
                return Result<bool>.NotFound("Order not found").ToResult();

            var pickupError = Pezvo.API.Application.Services.PickupConfirmationPolicy.Validate(
                order.Status, order.IsAwaitingCount,
                order.Items.Select(i => i.Quantity), request.Count);
            if (pickupError != null)
                return Result<bool>.Failure(pickupError).ToResult();

            // Pickup no longer requires a customer OTP. The rider confirms
            // collection after taking pickup photos and counting items; the
            // photo proof + item count are the handover record. (Delivery
            // still uses an OTP — that's the higher-risk handover.)

            // Rider confirms pickup — they now have the garments and are
            // driving to the facility. The assignment does NOT complete
            // here; it moves to InTransitToFacility and stays on the
            // rider's dashboard under the "To Drop" tab until facility
            // staff verifies the drop-off OTP.
            assignment.Status = AssignmentStatus.InTransitToFacility;
            assignment.UpdatedAt = DateTime.UtcNow;
            assignmentRepo.Update(assignment);

            {
                // Only allow the PickedUp transition from pre-facility
                // states. Prevents a late/stale confirm-pickup from
                // rewinding an order that has already entered the
                // facility pipeline or moved to delivery.
                var canPickup =
                    order.Status == OrderStatus.Pending
                    || order.Status == OrderStatus.Confirmed
                    || order.Status == OrderStatus.RiderAssigned
                    || order.Status == OrderStatus.PickupInProgress;
                if (canPickup)
                {
                    order.Status = OrderStatus.PickedUp;
                    order.PickedUpAt = DateTime.UtcNow;
                    order.PickupCompletedAt = DateTime.UtcNow;
                    order.PickupOtp = null;
                    order.PickupOtpHash = null;
                    if (!string.IsNullOrEmpty(request.Notes)) order.RiderPickupNotes = request.Notes;
                    order.UpdatedAt = DateTime.UtcNow;
                    orderRepo.Update(order);
                }
            }

            await assignmentRepo.SaveChangesAsync();

            // Notify the customer in realtime so their tracking screen refetches
            // and reflects the PickedUp status (and clears the now-consumed
            // pickup code). Without this the customer stays on a cached
            // "Waiting for pickup" view with the used code still showing.
            try
            {
                await pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
                {
                    orderId = order.Id,
                    orderNumber = order.OrderNumber,
                    status = order.Status.ToString(),
                });
            }
            catch
            {
                // Realtime push is best-effort; the status change is already
                // persisted, so a failed push must not fail the pickup.
            }

            return Result<bool>.Success(true).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/{id}/start-drop — rider initiates the facility
        // drop-off handshake. Backend generates a 4-digit OTP with a
        // 5-minute TTL, stores it on the assignment, and returns it to
        // the rider. The rider shows the code to facility staff, who
        // enters it in the facility app (see POST /api/facility/drop/verify).
        // Only valid when the assignment is InTransitToFacility.
        group.MapPost("/me/job/{assignmentId:guid}/start-drop", async (
            Guid assignmentId,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null)
                return Result<StartDropResponse>.NotFound("Assignment not found").ToResult();

            if (assignment.Type != AssignmentType.Pickup)
                return Result<StartDropResponse>.Failure(
                    "Only pickup assignments can be dropped at a facility.").ToResult();

            if (assignment.Status != AssignmentStatus.InTransitToFacility)
                return Result<StartDropResponse>.Failure(
                    $"Assignment must be InTransitToFacility (currently {assignment.Status}).").ToResult();

            // Reuse an existing unexpired OTP if the rider re-taps the
            // button within the 5-minute window. Otherwise generate a
            // fresh one. This avoids confusing the facility staff with
            // multiple codes for the same order.
            var now = DateTime.UtcNow;
            if (string.IsNullOrEmpty(assignment.DropOtp)
                || assignment.DropOtpExpiresAt is null
                || assignment.DropOtpExpiresAt <= now)
            {
                assignment.DropOtp = Random.Shared.Next(1000, 10000).ToString("D4");
                assignment.DropOtpExpiresAt = now.AddMinutes(5);
                assignment.UpdatedAt = now;
                assignmentRepo.Update(assignment);
                await assignmentRepo.SaveChangesAsync();
            }

            return Result<StartDropResponse>.Success(new StartDropResponse(
                assignment.DropOtp!,
                assignment.DropOtpExpiresAt!.Value,
                (int)Math.Max(0, (assignment.DropOtpExpiresAt.Value - now).TotalSeconds)
            )).ToResult();
        }).RequireAuthorization("RiderOnly");

        // Confirm delivery with the operational OTP displayed inside the
        // customer's Pezvo app. This never uses the SMS provider.
        // Handover check: garments in this delivery and one tag scan at a time.
        group.MapGet("/me/job/{assignmentId:guid}/garments", async (
            Guid assignmentId, ClaimsPrincipal user, IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo, IGarmentService garments, IAzureBlobService blob) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var a = await assignmentRepo.Query().AsNoTracking()
                .FirstOrDefaultAsync(x => x.Id == assignmentId && x.RiderId == rider.Id);
            if (a == null || a.Type != AssignmentType.Delivery)
                return Result<CheckListDto>.NotFound("Delivery not found").ToResult();
            var list = await garments.GetCheckListAsync(a.OrderId, handover: true);
            return list == null ? Result<CheckListDto>.NotFound("Order not found").ToResult()
                : Result<CheckListDto>.Success(GarmentEndpoints.SasCheck(list, blob)).ToResult();
        });

        group.MapPost("/me/job/{assignmentId:guid}/garments/scan", async (
            Guid assignmentId, CheckScanRequest request, ClaimsPrincipal user, IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo, IGarmentService garments, IAzureBlobService blob) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);
            var a = await assignmentRepo.Query().AsNoTracking()
                .FirstOrDefaultAsync(x => x.Id == assignmentId && x.RiderId == rider.Id);
            if (a == null || a.Type != AssignmentType.Delivery)
                return Result<CheckScanResultDto>.NotFound("Delivery not found").ToResult();
            if (a.Status is not (AssignmentStatus.Accepted or AssignmentStatus.InProgress or AssignmentStatus.Assigned))
                return Result<CheckScanResultDto>.Failure("This delivery is already closed.").ToResult();
            return GarmentEndpoints.SasCheck(
                await garments.CheckScanAsync(a.OrderId, user.GetUserId(), request.Code, handover: true), blob).ToResult();
        });

        // Can't scan a tag at the door: hand it over by hand (reason required).
        group.MapPost("/me/job/{assignmentId:guid}/garments/{pieceId:guid}/manual", async (
            Guid assignmentId, Guid pieceId, ManualCheckRequest request, ClaimsPrincipal user,
            IRepository<Rider> riderRepo, IRepository<OrderAssignment> assignmentRepo, IGarmentService garments,
            IAzureBlobService blob) =>
        {
            var a = await OpenDeliveryAsync(assignmentId, user, riderRepo, assignmentRepo);
            if (a.Error != null) return Result<CheckScanResultDto>.Failure(a.Error, a.Status).ToResult();
            return GarmentEndpoints.SasCheck(
                await garments.ManualCheckAsync(a.OrderId, pieceId, user.GetUserId(), request.Reason, handover: true), blob).ToResult();
        });

        // A garment isn't in the bag: mark it missing; the rest can still be delivered.
        group.MapPost("/me/job/{assignmentId:guid}/garments/{pieceId:guid}/missing", async (
            Guid assignmentId, Guid pieceId, MarkMissingRequest request, ClaimsPrincipal user,
            IRepository<Rider> riderRepo, IRepository<OrderAssignment> assignmentRepo, IGarmentService garments,
            IAzureBlobService blob) =>
        {
            var a = await OpenDeliveryAsync(assignmentId, user, riderRepo, assignmentRepo);
            if (a.Error != null) return Result<CheckScanResultDto>.Failure(a.Error, a.Status).ToResult();
            var piece = await garments.GetPieceAsync(pieceId);
            if (!piece.IsSuccess || piece.Value!.Piece.OrderId != a.OrderId)
                return Result<CheckScanResultDto>.NotFound("This garment isn't in this delivery.").ToResult();
            var r = await garments.MarkMissingAsync(pieceId, user.GetUserId(), request);
            if (!r.IsSuccess) return Result<CheckScanResultDto>.Failure(r.Error!, r.StatusCode).ToResult();
            var list = (await garments.GetCheckListAsync(a.OrderId, handover: true))!;
            return Result<CheckScanResultDto>.Success(GarmentEndpoints.SasCheck(new CheckScanResultDto(
                "missing_marked", $"{r.Value!.PieceCode} marked missing. The shop has been told.", r.Value.PieceCode,
                list.Done, list.Total, list.Pieces, list.Missing, list.Note), blob)).ToResult();
        });

        group.MapPatch("/me/job/{assignmentId:guid}/confirm-delivery", async (
            Guid assignmentId,
            ConfirmDeliveryRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRepository<User> userRepo,
            IRepository<CoinsLedger> coinsRepo,
            IRepository<AppConfig> appConfigRepo,
            IRealtimePusher pusher,
            INotificationService notifService,
            IRewardsService rewardsService,
            IRepository<OrderItem> orderItemRepo,
            IGarmentService garments) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<bool>.NotFound("Assignment not found").ToResult();

            // Symmetric guard to confirm-pickup: only valid on an active
            // Delivery assignment. Prevents a rider-side mis-tap from
            // marking a pickup as Delivered.
            if (assignment.Type != AssignmentType.Delivery)
                return Result<bool>.Failure(
                    "Only delivery assignments can be confirmed via confirm-delivery.").ToResult();

            if (assignment.Status != AssignmentStatus.Accepted
                && assignment.Status != AssignmentStatus.InProgress
                && assignment.Status != AssignmentStatus.Assigned)
            {
                return Result<bool>.Failure(
                    $"Delivery cannot be confirmed from status {assignment.Status}.").ToResult();
            }

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);
            if (order == null)
                return Result<bool>.NotFound("Order not found").ToResult();
            if (string.IsNullOrWhiteSpace(request.Otp)
                || string.IsNullOrWhiteSpace(order.DeliveryOtpHash)
                || HashDeliveryOtp(request.Otp) != order.DeliveryOtpHash)
            {
                return Result<bool>.Failure("Invalid delivery OTP.").ToResult();
            }

            // Handover check (Admin → Settings): when required, every garment
            // tag must be scanned at the door before the delivery closes.
            var handoverBlock = await garments.HandoverBlockAsync(order);
            if (handoverBlock != null) return Result<bool>.Failure(handoverBlock).ToResult();

            // Payment gate: the order must be paid before the delivery can be
            // closed out — cash/UPI via POST collect-payment (sets Captured),
            // or an online payment (Authorized/Captured by the webhook).
            // Without this a rider could mark a COD order Delivered with
            // nothing collected. Zero-total (fully discounted) orders have
            // nothing to collect, so they pass straight through.
            if (order.TotalAmount > 0
                && order.PaymentStatus != PaymentStatus.Captured
                && order.PaymentStatus != PaymentStatus.Authorized)
            {
                return Result<bool>.Failure(
                    "Payment not collected. Collect cash/UPI (or verify online payment) before completing delivery.").ToResult();
            }

            assignment.Status = AssignmentStatus.Completed;
            assignment.CompletedAt = DateTime.UtcNow;
            assignment.UpdatedAt = DateTime.UtcNow;
            assignmentRepo.Update(assignment);

            {
                order.Status = OrderStatus.Delivered;
                order.DeliveredAt = DateTime.UtcNow;
                // Clear the short-lived plaintext OTP now that delivery is
                // confirmed — don't leave it sitting in the DB.
                order.DeliveryOtp = null;
                order.DeliveryOtpHash = null;
                order.UpdatedAt = DateTime.UtcNow;

                // Award loyalty coins. The customer-facing
                // OrderService.UpdateOrderStatusAsync path does this when an
                // admin flips an order to Delivered, but the rider flow goes
                // straight through this endpoint and used to skip it, which
                // is why customer coin balances stayed at 0 after real
                // deliveries.
                // Test orders earn no coins.
                if (order.CoinsEarned == 0 && !order.IsTest)
                {
                    // Same admin-editable rates as OrderService (AppConfig in
                    // the DB), so a change in the admin portal reaches rider
                    // deliveries too.
                    var earnCfg = await appConfigRepo.Query()
                        .Where(c => c.Key == "coin_earn_percent" || c.Key == "coins_per_rupee")
                        .ToDictionaryAsync(c => c.Key, c => c.Value);
                    var coinEarnPct = (earnCfg.TryGetValue("coin_earn_percent", out var ep)
                        && decimal.TryParse(ep, System.Globalization.NumberStyles.Number,
                            System.Globalization.CultureInfo.InvariantCulture, out var epv) ? epv : 1m) / 100m;
                    var earnCoinsPerRupee = earnCfg.TryGetValue("coins_per_rupee", out var cr)
                        && int.TryParse(cr, out var crv) ? crv : 10;
                    // Care levels: Premium / Premium Express earn more (level
                    // multiplier, lines weighted by money). No level = 1×.
                    var careLines = await orderItemRepo.Query().AsNoTracking()
                        .Where(i => i.OrderId == order.Id)
                        .Select(i => new { i.Subtotal, i.CoinMultiplier })
                        .ToListAsync();
                    var coinMultiplier = Application.Services.CareLevels.CareLevelPricing.OrderCoinMultiplier(
                        careLines.Select(l => (l.Subtotal, l.CoinMultiplier)), order.CareCoinMultiplier);
                    var coinsEarned = Application.Services.CareLevels.CareLevelPricing.CoinsEarned(
                        order.TotalAmount, coinEarnPct * 100m, earnCoinsPerRupee, coinMultiplier);
                    if (coinsEarned > 0)
                    {
                        order.CoinsEarned = coinsEarned;
                        var customer = await userRepo.GetByIdAsync(order.UserId);
                        if (customer != null)
                        {
                            customer.CoinBalance += coinsEarned;
                            userRepo.Update(customer);
                            await coinsRepo.AddAsync(new CoinsLedger
                            {
                                Id = Guid.NewGuid(),
                                UserId = order.UserId,
                                OrderId = order.Id,
                                Amount = coinsEarned,
                                Type = CoinsType.Earned,
                                Description = $"Earned from order {order.OrderNumber}"
                            });
                        }
                    }
                }

                orderRepo.Update(order);
            }

            await assignmentRepo.SaveChangesAsync();

            // Delivery rewards (scratch card, golden-hour coins, passport).
            // Awaited before the notification below; both share this request's
            // DbContext, so they must run sequentially. Never throws.
            await rewardsService.OnOrderDeliveredAsync(order.Id);

            // Realtime: tell the customer their order is Delivered so the
            // tracker flips immediately (mirror of the confirm-pickup push).
            // Fire-and-forget — a hub hiccup must not fail the write.
            _ = pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
            });

            // Persisted + FCM push for the Delivered milestone (M4).
            // Awaited inside the request: it uses this request's scoped DbContext,
            // which is disposed once the response is sent (fire-and-forget here
            // caused "Cannot access a disposed context"). It swallows its own errors.
            await notifService.SendNotificationAsync(
                order.UserId,
                "Order delivered",
                $"Your order #{order.OrderNumber} has been delivered. Thank you for using Pezvo!",
                NotificationType.OrderUpdate,
                order.Id);

            return Result<bool>.Success(true).ToResult();
        }).RequireAuthorization("RiderOnly");

        // POST /me/job/{id}/collect-payment — rider records a manual cash/UPI
        // payment at pickup or delivery (interim flow until Razorpay is live).
        // Marks the order PaymentStatus = Captured with the chosen method +
        // a PaidAt timestamp, and pushes a realtime refresh to the customer.
        group.MapPost("/me/job/{assignmentId:guid}/collect-payment", async (
            Guid assignmentId,
            CollectPaymentRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IRealtimePusher pusher) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<bool>.NotFound("Assignment not found").ToResult();

            // Only Cash / Upi can be collected manually here. Razorpay is set
            // by the payment webhook, never by a rider tap.
            if (!Enum.TryParse<PaymentMethod>(request.Method, true, out var method)
                || (method != PaymentMethod.Cash && method != PaymentMethod.Upi))
            {
                return Result<bool>.Failure("Payment method must be 'Cash' or 'Upi'.").ToResult();
            }

            // Lifecycle guard (M13): payment may only be collected against an
            // active delivery assignment the rider is actually working. Reject
            // if the assignment has been expired/declined/cancelled or already
            // completed, so a stale job can't record a phantom collection.
            if (assignment.Type != AssignmentType.Delivery)
                return Result<bool>.Failure(
                    "Payment can only be collected on a delivery assignment.").ToResult();

            if (assignment.Status != AssignmentStatus.Accepted
                && assignment.Status != AssignmentStatus.InProgress
                && assignment.Status != AssignmentStatus.Assigned)
                return Result<bool>.Failure(
                    $"Payment cannot be collected from assignment status {assignment.Status}.").ToResult();

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);
            if (order == null) return Result<bool>.NotFound("Order not found").ToResult();

            // Guard against both already-paid states — Captured (cash/UPI or
            // webhook) AND Authorized (online payment pending capture). Either
            // means the money is already accounted for.
            if (order.PaymentStatus == PaymentStatus.Captured
                || order.PaymentStatus == PaymentStatus.Authorized)
                return Result<bool>.Failure("Payment is already recorded for this order.").ToResult();

            var amountCollected = order.TotalAmount;
            order.PaymentStatus = PaymentStatus.Captured;
            order.PaymentMethod = method;
            order.PaidAt = DateTime.UtcNow;
            order.UpdatedAt = DateTime.UtcNow;
            orderRepo.Update(order);
            await orderRepo.SaveChangesAsync();

            try
            {
                await pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
                {
                    orderId = order.Id,
                    orderNumber = order.OrderNumber,
                    status = order.Status.ToString(),
                    amountCollected,
                });
            }
            catch
            {
                // Realtime push is best-effort; the payment is already saved.
            }

            return Result<object>.Success(new
            {
                orderId = order.Id,
                paymentStatus = order.PaymentStatus.ToString(),
                paymentMethod = order.PaymentMethod?.ToString(),
                amountCollected,
                paidAt = order.PaidAt,
            }).ToResult();
        }).RequireAuthorization("RiderOnly");

        // Upload shoe photos — stores in a shoe-photos/{orderId}/ folder and
        // appends URLs to the order's PickupPhotoUrls alongside garment photos.
        group.MapPost("/me/job/{assignmentId:guid}/shoe-photos", async (
            Guid assignmentId,
            HttpRequest request,
            ClaimsPrincipal user,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService) =>
        {
            var rider = await GetOrCreateRiderAsync(user, riderRepo);

            var assignment = await assignmentRepo.Query()
                .FirstOrDefaultAsync(a => a.Id == assignmentId && a.RiderId == rider.Id);
            if (assignment == null) return Result<List<string>>.NotFound("Assignment not found").ToResult();

            var order = await orderRepo.GetByIdAsync(assignment.OrderId);
            if (order == null) return Result<List<string>>.NotFound("Order not found").ToResult();

            if (!request.HasFormContentType)
                return Result<List<string>>.Failure("Content-Type must be multipart/form-data").ToResult();

            var form = await request.ReadFormAsync();
            var files = form.Files.GetFiles("photos");
            if (files.Count == 0)
                return Result<List<string>>.Failure("No photos provided").ToResult();

            var shoeItemId = request.Query["shoeItemId"].FirstOrDefault() ?? "unknown";
            var folder = $"shoe-photos/{order.Id}/{shoeItemId}/";
            var newUrls = new List<string>();
            foreach (var file in files)
            {
                if (file.Length > 5 * 1024 * 1024)
                    return Result<List<string>>.Failure($"File '{file.FileName}' exceeds 5MB limit").ToResult();

                using var stream = file.OpenReadStream();
                var url = await blobService.UploadPhotoAsync(
                    stream,
                    file.FileName,
                    file.ContentType ?? "image/jpeg",
                    folder);
                newUrls.Add(url);
            }

            order.PickupPhotoUrls.AddRange(newUrls);
            order.PickupPhotoCount = order.PickupPhotoUrls.Count;
            order.PhotosUploadedAt = DateTime.UtcNow;
            order.UpdatedAt = DateTime.UtcNow;
            orderRepo.Update(order);
            await orderRepo.SaveChangesAsync();

            return Result<List<string>>.Success(newUrls).ToResult();
        }).DisableAntiforgery().RequireAuthorization("RiderOnly");

        // === ID-based endpoints (admin use) ===

        group.MapPatch("/{id:guid}/availability", async (Guid id, bool isAvailable, IRiderService riderService) =>
        {
            var result = await riderService.UpdateAvailabilityAsync(id, isAvailable);
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        group.MapPatch("/{id:guid}/location", async (Guid id, LocationUpdateRequest request, IRiderService riderService) =>
        {
            var result = await riderService.UpdateLocationAsync(id, request);
            return result.ToResult();
        }).WithValidation<LocationUpdateRequest>().RequireAuthorization("AdminOnly");

        group.MapGet("/{id:guid}/jobs", async (Guid id, IRiderService riderService) =>
        {
            var result = await riderService.GetRiderJobsAsync(id);
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        group.MapGet("/{id:guid}/earnings", async (Guid id, IRiderService riderService) =>
        {
            var result = await riderService.GetEarningsAsync(id);
            return result.ToResult();
        }).RequireAuthorization("AdminOnly");

        return group;
    }

    // Mirror of OrderService.HashOtp so RiderEndpoints can rotate the
    // delivery OTP without taking a dependency on OrderService.
    private static string HashDeliveryOtp(string otp)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(otp));
        return Convert.ToHexString(hash).ToLowerInvariant();
    }
}

// Request DTO for availability toggle (app sends JSON body)
public record AvailabilityRequest(bool IsAvailable);

// Request body for the solo-operator self-assign (skip-offer) pickup grab.
public record SelfAssignRequest(Guid OrderId);

// Request DTOs for rider job confirmations
public record ConfirmPickupRequest(string Otp, int Count, string? Notes);
public record ConfirmDeliveryRequest(string Otp, string? Notes);

// Response when the rider initiates a drop-off handshake. The 4-digit
// OTP is shown on the rider's phone; facility staff enters it in the
// facility app to verify receipt.
public record StartDropResponse(string Otp, DateTime ExpiresAt, int SecondsRemaining);
