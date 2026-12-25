namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Facility (laundry processing centre) operations endpoints, consumed by the
/// Pezvo operations app facility role. Mirrors the wireframe screens:
///   - Dashboard list (GET /api/facility/orders)
///   - Detail (GET /api/facility/orders/{id})
///   - Status updates with sub-stage (PATCH /api/facility/orders/{id}/status)
///   - Shoe sub-status (PATCH /api/facility/orders/{id}/shoe-status) — stub
///   - Scan-to-receive (POST /api/facility/orders/scan)
///   - Stats summary (GET /api/facility/stats)
///
/// Sub-stage notes:
///   The customer-facing OrderStatus enum has a single InProcess bucket. The
///   facility wireframes show four sub-stages (AtFacility / Washing / Ironing /
///   Ready). We persist the sub-stage in Order.FacilityStage and translate
///   to/from OrderStatus on the wire so neither the customer app nor the
///   admin views need to change.
/// </summary>
public static class FacilityEndpoints
{
    private const string StageAtFacility = "AtFacility";
    private const string StageWashing = "Washing";
    private const string StageIroning = "Ironing";
    private const string StageReady = "Ready";

    private static readonly string[] AllowedStages =
        { StageAtFacility, StageWashing, StageIroning, StageReady };

    /// <summary>Effective wire status combining OrderStatus + FacilityStage.</summary>
    private static string WireStatus(Order o)
    {
        if (o.Status == OrderStatus.InProcess && !string.IsNullOrEmpty(o.FacilityStage))
            return o.FacilityStage!;
        if (o.Status == OrderStatus.ReadyForDelivery)
            return StageReady;
        return o.Status.ToString();
    }

    public static RouteGroupBuilder MapFacilityEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/facility").WithTags("Facility").RequireAuthorization("FacilityStaffOnly").RequireFacilityDesk();

        // GET /api/facility/orders?date=YYYY-MM-DD&storeId=...
        // Returns the list of orders currently relevant to the facility — anything
        // from PickedUp through ReadyForDelivery (i.e. in the four-bucket flow).
        group.MapGet("/orders", async (
            IRepository<Order> orderRepo,
            IRepository<ServiceZone> zoneRepo,
            AppDbContext db,
            string? storeId,
            string? date,
            string? status) =>
        {
            // "active" (default) = orders the facility is currently working on.
            // "completed" = orders that have left the facility floor
            //   (handed to rider for delivery or already delivered), so staff
            //   can audit what they shipped today.
            var isCompleted = string.Equals(status, "completed", StringComparison.OrdinalIgnoreCase);
            // "incoming" = orders heading to the shop: booked and waiting for a
            // rider, rider on the way, or picked up but not yet handed over.
            var isIncoming = string.Equals(status, "incoming", StringComparison.OrdinalIgnoreCase);
            var activeStatuses = new[]
            {
                OrderStatus.PickedUp,
                OrderStatus.InProcess,
                OrderStatus.ReadyForDelivery,
            };
            var completedStatuses = new[]
            {
                OrderStatus.OutForDelivery,
                OrderStatus.Delivered,
            };
            var incomingStatuses = new[]
            {
                OrderStatus.Pending,
                OrderStatus.Confirmed,
                OrderStatus.RiderAssigned,
                OrderStatus.PickedUp,
            };
            var bucket = isIncoming ? incomingStatuses : isCompleted ? completedStatuses : activeStatuses;

            var query = orderRepo.Query().Where(o => bucket.Contains(o.Status));
            if (isIncoming)
            {
                // Picked-up orders already received at the shop belong to "active".
                query = query.Where(o => o.Status != OrderStatus.PickedUp
                    || !o.Assignments.Any(a =>
                        a.Type == AssignmentType.Pickup
                        && a.Status == AssignmentStatus.ReceivedAtFacility));
            }
            else
            {
                query = query.Where(o => o.Status != OrderStatus.PickedUp
                    || o.Assignments.Any(a =>
                        a.Type == AssignmentType.Pickup
                        && a.Status == AssignmentStatus.ReceivedAtFacility));
            }

            if (!string.IsNullOrWhiteSpace(storeId) && Guid.TryParse(storeId, out var storeGuid))
            {
                query = query.Where(o => o.AssignedStoreId == storeGuid);
            }

            if (!string.IsNullOrWhiteSpace(date) && DateTime.TryParse(date, out var dayLocal))
            {
                // The `date` param is a device-local (IST) calendar date, but
                // the timestamps are stored in UTC. Convert the IST day window
                // to its UTC bounds so orders received 00:00–05:30 IST bucket
                // to the correct day instead of leaking into the next one (M18).
                var (dayStart, dayEnd) = IstDayToUtcRange(dayLocal.Date);
                query = query.Where(o =>
                    (o.FacilityReceivedAt ?? o.PickupCompletedAt ?? o.CreatedAt) >= dayStart &&
                    (o.FacilityReceivedAt ?? o.PickupCompletedAt ?? o.CreatedAt) < dayEnd);
            }

            var ordered = isIncoming
                // Soonest pickup first; unscheduled fall back to age.
                ? query.OrderBy(o => o.PickupDate).ThenBy(o => o.CreatedAt)
                : query.OrderByDescending(o => o.UpdatedAt);
            var orders = await ordered
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.Address)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .Take(200)
                .ToListAsync();

            var zones = await zoneRepo.Query().AsNoTracking().ToListAsync();
            // Missing garments (open) and found-after-delivery ones to return, per card.
            var ids = orders.Where(o => o.GarmentTrackingEnabled).Select(o => o.Id).ToList();
            var problems = ids.Count == 0 ? new Dictionary<Guid, (int Missing, int Return)>()
                : (await db.GarmentPieces.AsNoTracking()
                    .Where(p => ids.Contains(p.OrderId) && p.Stage != PieceStage.Voided
                        && ((p.MissingAt != null && p.LostConfirmedAt == null) || p.ReturnPending))
                    .Select(p => new { p.OrderId, Missing = p.MissingAt != null && p.LostConfirmedAt == null, p.ReturnPending })
                    .ToListAsync())
                    .GroupBy(p => p.OrderId)
                    .ToDictionary(g => g.Key, g => (Missing: g.Count(x => x.Missing), Return: g.Count(x => x.ReturnPending)));
            var list = orders.Select(o =>
            {
                var tags = OrderListTags.For(o, zones);
                var prob = problems.GetValueOrDefault(o.Id);
                return (object)new
            {
                id = o.Id,
                orderNumber = o.OrderNumber,
                isTest = o.IsTest,
                alarmMode = o.AlarmMode.ToString(),
                alarmChangedBy = o.AlarmChangedBy,
                alarmChangedAt = o.AlarmChangedAt,
                alarmReason = o.AlarmReason,
                customerName = o.User?.Name ?? "Customer",
                garmentCount = o.Items?.Sum(i => i.Quantity) ?? 0,
                isAwaitingCount = o.IsAwaitingCount,
                garmentTrackingEnabled = o.GarmentTrackingEnabled,
                missingItems = prob.Missing,
                returnItems = prob.Return,
                serviceNames = o.Items?.Select(i => i.ServiceName)
                    .Where(s => !string.IsNullOrEmpty(s)).Distinct().ToList()
                    ?? new List<string>(),
                status = WireStatus(o),
                statusUpdatedAt = o.UpdatedAt,
                // Lifecycle timestamps (UTC) so the shop board can work out the
                // promised-by time (pickup + standard/express hours) and flag
                // late orders without an extra detail call per card.
                createdAt = o.CreatedAt,
                pickupCompletedAt = o.PickupCompletedAt ?? o.PickedUpAt,
                facilityReceivedAt = o.FacilityReceivedAt,
                readyAt = o.ReadyAt,
                outForDeliveryAt = o.OutForDeliveryAt,
                deliveredAt = o.DeliveredAt,
                pickupDate = o.PickupDate,
                // 24-hour "HH:mm-HH:mm" (was 12-hour "hh", which showed a
                // 2–4 PM slot as "02:00-04:00").
                pickupSlot = o.PickupSlot == null ? null
                    : $"{o.PickupSlot.StartTime:HH\\:mm}-{o.PickupSlot.EndTime:HH\\:mm}",
                // Same plain slot values as the rider job list.
                pickupStart = o.PickupSlot?.StartTime.ToString("HH:mm"),
                pickupEnd = o.PickupSlot?.EndTime.ToString("HH:mm"),
                // Delivery time chosen by the customer / staff (null = none).
                deliveryDate = o.DeliveryDate,
                deliveryStart = o.DeliverySlot?.StartTime.ToString("HH:mm"),
                deliveryEnd = o.DeliverySlot?.EndTime.ToString("HH:mm"),
                deliverySlot = o.DeliverySlot == null ? null
                    : $"{o.DeliverySlot.StartTime:HH\\:mm}-{o.DeliverySlot.EndTime:HH\\:mm}",
                pincode = o.Address?.Pincode,
                // Ops list tags: AREA filter, care kind for card styling and
                // sorting, "N of M premium".
                area = tags.Area,
                careKind = tags.CareKind,
                premiumItemCount = tags.PremiumItemCount,
                totalItemCount = tags.TotalItemCount,
                hasShoeItems = false,
                specialInstructions = o.SpecialInstructions,
                facilityNotes = o.FacilityNotes,
                isExpressDelivery = o.IsExpressDelivery,
                // Care level tag (REGULAR / PREMIUM / EXPRESS) and its promised
                // turnaround; null = no level chosen (standard hours).
                careLevelCode = o.CareLevelCode,
                careLevelName = o.CareLevelName,
                careTurnaroundHours = o.CareTurnaroundHours,
                isUrgent = o.IsUrgent,
                isGoldenHour = o.IsGoldenHour,
                goldenHourCoins = o.GoldenHourCoins,
                goldenHourRupees = o.GoldenHourRupees,
            };
            }).ToList();

            return Result<List<object>>.Success(list).ToResult();
        });

        // GET /api/facility/orders/{id}
        group.MapGet("/orders/{id:guid}", async (
            Guid id,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService) =>
        {
            var order = await orderRepo.Query()
                .Where(o => o.Id == id)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();

            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // PATCH /api/facility/orders/{id}/status
        // Body: { status: "AtFacility"|"Washing"|"Ironing"|"Ready", notes?: string }
        // Translates the facility sub-stage to the underlying OrderStatus and
        // stamps the appropriate timestamp.
        group.MapPatch("/orders/{id:guid}/status", async (
            Guid id,
            FacilityStatusUpdateRequest request,
            IRepository<Order> orderRepo,
            IRealtimePusher pusher,
            INotificationService notificationService,
            IGarmentService garments,
            IRepository<PickupSlot> slotRepo) =>
        {
            if (string.IsNullOrWhiteSpace(request.Status) ||
                !AllowedStages.Contains(request.Status, StringComparer.OrdinalIgnoreCase))
            {
                return Result<object>.Failure(
                    $"Invalid status. Allowed: {string.Join(", ", AllowedStages)}").ToResult();
            }

            var order = await orderRepo.GetByIdAsync(id);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            var stage = AllowedStages.First(s => string.Equals(s, request.Status, StringComparison.OrdinalIgnoreCase));
            if (stage == StageAtFacility && order.Status == OrderStatus.PickedUp)
            {
                return Result<object>.Failure(
                    "Verify facility intake before starting the processing workflow.").ToResult();
            }

            // Forward-legal transition enforcement (C4). The facility ladder is
            // strictly AtFacility -> Washing -> Ironing -> Ready. Reject:
            //   - orders that have already left the facility floor
            //     (OutForDelivery/Delivered) or been cancelled,
            //   - orders that haven't been picked up yet (pre-PickedUp),
            //   - backwards moves within the ladder.
            if (order.Status == OrderStatus.OutForDelivery
                || order.Status == OrderStatus.Delivered
                || order.Status == OrderStatus.Cancelled)
            {
                return Result<object>.Failure(
                    $"Order has left the facility (status {order.Status}); its stage can no longer be changed here.").ToResult();
            }

            var facilityStates = new[]
            {
                OrderStatus.PickedUp,
                OrderStatus.InProcess,
                OrderStatus.ReadyForDelivery,
            };
            if (!facilityStates.Contains(order.Status))
            {
                return Result<object>.Failure(
                    $"Order is not in the facility pipeline yet (status {order.Status}).").ToResult();
            }

            // Map the current effective stage to a rung, and the requested stage
            // to a rung, then reject any move that isn't strictly forward.
            static int StageRank(string s) => s switch
            {
                StageAtFacility => 0,
                StageWashing => 1,
                StageIroning => 2,
                StageReady => 3,
                _ => -1,
            };

            var currentRung = order.Status switch
            {
                // A freshly picked-up bag (not yet intaken) sits below AtFacility.
                OrderStatus.PickedUp => -1,
                OrderStatus.ReadyForDelivery => StageRank(StageReady),
                // InProcess: use the persisted sub-stage; empty/unknown = AtFacility.
                _ => string.IsNullOrEmpty(order.FacilityStage)
                    ? StageRank(StageAtFacility)
                    : Math.Max(StageRank(order.FacilityStage!), StageRank(StageAtFacility)),
            };
            var targetRung = StageRank(stage);
            if (targetRung <= currentRung)
            {
                return Result<object>.Failure(
                    $"Cannot move stage backwards ({WireStatus(order)} -> {stage}).").ToResult();
            }

            // Garment-tracked orders: processing needs every garment released,
            // Ready needs the full garment check. Server-side, so no client
            // (old or new) can skip it.
            var garmentBlock = stage switch
            {
                StageWashing or StageIroning => await garments.ProcessingBlockAsync(order),
                StageReady => await garments.ReadyBlockAsync(order)
                    ?? (order.Status == OrderStatus.ReadyForDelivery ? null : await garments.PackBlockAsync(order)),
                _ => null,
            };
            if (garmentBlock != null) return Result<object>.Failure(garmentBlock).ToResult();

            var now = DateTime.UtcNow;
            // Remember where the order was so we only push the "ready" FCM
            // notification on the actual transition into Ready, not on every
            // idempotent re-save of an already-ready order.
            var wasAlreadyReady = order.Status == OrderStatus.ReadyForDelivery;

            switch (stage)
            {
                case StageAtFacility:
                    order.Status = OrderStatus.InProcess;
                    order.FacilityStage = StageAtFacility;
                    order.FacilityReceivedAt ??= now;
                    break;
                case StageWashing:
                    order.Status = OrderStatus.InProcess;
                    order.FacilityStage = StageWashing;
                    order.ProcessingStartedAt ??= now;
                    break;
                case StageIroning:
                    order.Status = OrderStatus.InProcess;
                    order.FacilityStage = StageIroning;
                    order.ProcessingStartedAt ??= now;
                    break;
                case StageReady:
                    order.Status = OrderStatus.ReadyForDelivery;
                    order.FacilityStage = StageReady;
                    order.ReadyAt ??= now;
                    break;
            }

            if (!string.IsNullOrWhiteSpace(request.Notes))
            {
                order.FacilityNotes = request.Notes;
            }
            order.UpdatedAt = now;
            orderRepo.Update(order);
            await orderRepo.SaveChangesAsync();

            // Realtime: let the customer's open app refresh its tracker as the
            // garments move through the facility. Same payload shape as the
            // other OrderUpdated emits (accept-intake, rider endpoints).
            // Fire-and-forget — a SignalR hiccup must not fail the update.
            _ = pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
                facilityStage = order.FacilityStage,
            });

            // Persisted push only for the milestone customers care about:
            // "Ready" (order → ReadyForDelivery). Intermediate stages are
            // SignalR-only so we don't spam devices. SendNotificationAsync
            // swallows its own errors, so awaiting it is safe.
            if (stage == StageReady && !wasAlreadyReady)
            {
                // With a delivery time: say when we're coming. Without one:
                // ask the customer to pick it (the push opens the order).
                var deliverySlot = order.DeliverySlotId is Guid dsId ? await slotRepo.GetByIdAsync(dsId) : null;
                var (readyTitle, readyBody) = Pezvo.API.Application.Services.DeliverySlots.DeliverySlotService
                    .ReadyMessage(order, deliverySlot, DateTime.UtcNow);
                await notificationService.SendNotificationAsync(
                    order.UserId, readyTitle, readyBody, NotificationType.OrderUpdate, order.Id);
            }

            return Result<object>.Success(new { id = order.Id, status = WireStatus(order) }).ToResult();
        });

        // PATCH /api/facility/orders/{id}/items
        // Facility-side fallback for the "skip count at booking" flow: if the
        // rider didn't fill items at pickup, the facility staff can supply
        // them here. Recalculates pricing and broadcasts OrderUpdated.
        group.MapPatch("/orders/{id:guid}/items", async (
            Guid id,
            Application.DTOs.Order.UpdateOrderItemsRequest request,
            IOrderService orderService) =>
        {
            return (await orderService.UpdateOrderItemsAsync(id, request.Items, request.CareLevel)).ToResult();
        });

        // PATCH /api/facility/orders/{id}/shoe-status
        // Stub — shoe items aren't modeled in the schema yet. Accepts the call
        // and returns 200 so the operations app doesn't break, but does nothing.
        group.MapPatch("/orders/{id:guid}/shoe-status", async (
            Guid id,
            FacilityShoeStatusRequest request,
            IRepository<Order> orderRepo) =>
        {
            var order = await orderRepo.GetByIdAsync(id);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();
            await Task.CompletedTask;
            return Result<object>.Success(new { id = order.Id, shoeItemId = request.ShoeItemId, status = request.Status, persisted = false }).ToResult();
        });

        // POST /api/facility/drop/verify { otp: "4729" }
        // Facility-side half of the rider→facility drop-off handshake.
        // The rider tapped "Drop at Facility" and their phone now shows a
        // 4-digit OTP. Facility staff types it here. On success:
        //   - assignment.Status → ReceivedAtFacility (removes it from rider's "To Drop" list)
        //   - assignment.CompletedAt stamped (rider's job is done)
        //   - order remains PickedUp until facility staff verifies contents
        //   - DropOtp cleared so a stale code can't be replayed
        group.MapPost("/drop/verify", async (
            FacilityDropVerifyRequest request,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService,
            IRealtimePusher pusher) =>
        {
            if (string.IsNullOrWhiteSpace(request.Otp) || request.Otp.Length != 4)
                return Result<object>.Failure("A 4-digit OTP is required").ToResult();

            var now = DateTime.UtcNow;

            // Match on OTP + status + unexpired. We scope to
            // InTransitToFacility so a reused/stale code from a past
            // assignment can't accidentally verify. If two assignments
            // happen to collide on the same 4-digit code in the same
            // 5-minute window (1 in 10,000), we take the earliest.
            var assignment = await assignmentRepo.Query()
                .Where(a => a.DropOtp == request.Otp
                    && a.Status == AssignmentStatus.InTransitToFacility
                    && a.DropOtpExpiresAt != null
                    && a.DropOtpExpiresAt > now)
                .OrderBy(a => a.DropOtpExpiresAt)
                .FirstOrDefaultAsync();

            if (assignment == null)
                return Result<object>.Failure("Invalid or expired code").ToResult();

            var order = await orderRepo.Query()
                .Where(o => o.Id == assignment.OrderId)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();
            if (order == null)
                return Result<object>.NotFound("Order not found").ToResult();

            assignment.Status = AssignmentStatus.ReceivedAtFacility;
            assignment.DroppedAtFacilityAt = now;
            assignment.CompletedAt = now;
            assignment.DropOtp = null;
            assignment.DropOtpExpiresAt = null;
            assignment.UpdatedAt = now;
            assignmentRepo.Update(assignment);

            order.UpdatedAt = now;
            orderRepo.Update(order);

            await orderRepo.SaveChangesAsync();

            // Realtime nudge to every connected facility client so the new
            // bag pops into their queue immediately instead of waiting for
            // the next poll. Fire-and-forget — failures here must not block
            // the drop-off response.
            _ = pusher.PushToRoleAsync("FacilityStaff", "ReceiveNotification", new
            {
                title = $"Bag awaiting intake: #{order.OrderNumber}",
                body = $"{order.User?.Name ?? "Customer"} · verify items before processing",
                type = "OrderAwaitingFacilityIntake",
                orderId = order.Id,
                orderNumber = order.OrderNumber,
            });

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // POST /api/facility/orders/{id}/accept-intake
        // The rider drop OTP confirms physical custody. This separate action
        // confirms that the facility checked the bag against the doorstep
        // record. Item edits remain possible while the order is PickedUp and
        // become locked only after this endpoint moves it to AtFacility.
        group.MapPost("/orders/{id:guid}/accept-intake", async (
            Guid id,
            FacilityIntakeRequest request,
            IRepository<Order> orderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IAzureBlobService blobService,
            IRealtimePusher pusher,
            IGarmentService garments,
            Pezvo.API.Application.Services.DeliverySlots.GarmentsReceivedNotifier receivedNotifier) =>
        {
            var order = await orderRepo.Query()
                .Where(o => o.Id == id)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();
            if (order == null)
                return Result<object>.NotFound("Order not found").ToResult();

            if (order.Status != OrderStatus.PickedUp)
                return Result<object>.Failure(
                    $"Facility intake cannot be accepted from status {order.Status}.").ToResult();

            var intakeBlock = await garments.IntakeBlockAsync(order);
            if (intakeBlock != null) return Result<object>.Failure(intakeBlock).ToResult();

            var wasDropped = await assignmentRepo.Query().AnyAsync(a =>
                a.OrderId == order.Id
                && a.Type == AssignmentType.Pickup
                && a.Status == AssignmentStatus.ReceivedAtFacility);
            if (!wasDropped)
                return Result<object>.Failure(
                    "Verify the rider drop code before accepting intake.").ToResult();

            if (order.IsAwaitingCount || order.Items == null || order.Items.Count == 0)
                return Result<object>.Failure(
                    "Add and verify the received items before accepting intake.").ToResult();

            var now = DateTime.UtcNow;
            order.Status = OrderStatus.InProcess;
            order.FacilityStage = StageAtFacility;
            order.FacilityReceivedAt = now;
            if (!string.IsNullOrWhiteSpace(request.Notes))
                order.FacilityNotes = request.Notes;
            order.UpdatedAt = now;
            orderRepo.Update(order);
            await orderRepo.SaveChangesAsync();

            _ = pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
                facilityStage = order.FacilityStage,
            });

            // "We received your N garments" — once per order.
            await receivedNotifier.NotifyOnceAsync(order.Id);

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // POST /api/facility/orders/{id}/reset-to-ready — recovery action.
        // Pulls a delivery back into the facility Ready bucket when it has
        // drifted into OutForDelivery prematurely (e.g. a rider tapped
        // Arrived before actually collecting the bag). Cancels any active
        // Delivery assignment so the facility can re-dispatch cleanly.
        group.MapPost("/orders/{id:guid}/reset-to-ready", async (
            Guid id,
            IRepository<Order> orderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IAzureBlobService blobService,
            IGarmentService garments) =>
        {
            var order = await orderRepo.Query()
                .Where(o => o.Id == id)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            // Recovery is only meaningful when a delivery was started but the
            // bag never left (OutForDelivery), or it's already sitting in the
            // Ready bucket (idempotent re-set). Reject every other state (M17):
            // pre-delivery stages have nothing to recover, and Delivered/
            // Cancelled must never be rewound.
            if (order.Status != OrderStatus.OutForDelivery
                && order.Status != OrderStatus.ReadyForDelivery)
                return Result<object>.Failure(
                    $"Reset-to-ready is only allowed from OutForDelivery (status is {order.Status}).").ToResult();

            var resetBlock = await garments.ReadyBlockAsync(order);
            if (resetBlock != null) return Result<object>.Failure(resetBlock).ToResult();

            var now = DateTime.UtcNow;
            order.Status = OrderStatus.ReadyForDelivery;
            order.FacilityStage = StageReady;
            order.ReadyAt ??= now;
            order.OutForDeliveryAt = null;
            order.UpdatedAt = now;
            orderRepo.Update(order);

            var activeDeliveries = await assignmentRepo.Query()
                .Where(a => a.OrderId == order.Id
                    && a.Type == AssignmentType.Delivery
                    && a.Status != AssignmentStatus.Completed
                    && a.Status != AssignmentStatus.Cancelled
                    && a.Status != AssignmentStatus.Expired
                    && a.Status != AssignmentStatus.Declined)
                .ToListAsync();
            foreach (var a in activeDeliveries)
            {
                a.Status = AssignmentStatus.Cancelled;
                a.UpdatedAt = now;
                assignmentRepo.Update(a);
            }

            await orderRepo.SaveChangesAsync();

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // POST /api/facility/orders/scan { orderNumber: "PRX..." }
        // Read-only lookup by order number. Receipt and intake transitions
        // require their explicit confirmation endpoints.
        group.MapPost("/orders/scan", async (
            FacilityScanRequest request,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService) =>
        {
            if (string.IsNullOrWhiteSpace(request.OrderNumber))
                return Result<object>.Failure("orderNumber is required").ToResult();

            var order = await orderRepo.Query()
                .Where(o => o.OrderNumber == request.OrderNumber)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();

            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // GET /api/facility/stats — counts for the four-bucket dashboard.
        group.MapGet("/stats", async (IRepository<Order> orderRepo) =>
        {
            // "Today" is the IST business day, not the UTC day — otherwise the
            // count resets at 05:30 IST instead of local midnight (M18).
            var istNow = DateTime.UtcNow.AddHours(5).AddMinutes(30);
            var (todayStart, _) = IstDayToUtcRange(istNow.Date);

            var inProcessOrders = await orderRepo.Query()
                .Where(o => o.Status == OrderStatus.InProcess)
                .Select(o => new { o.FacilityStage, o.FacilityReceivedAt, o.ReadyAt })
                .ToListAsync();

            // "At Facility" also includes raw PickedUp orders — the rider has
            // dropped the bag but the facility hasn't scanned it in yet. They
            // were falling through the cracks (visible in the list but not in
            // any stat bucket) which made the dashboard numbers look wrong.
            var pickedUpCount = await orderRepo.Query()
                .CountAsync(o => o.Status == OrderStatus.PickedUp
                    && o.Assignments.Any(a =>
                        a.Type == AssignmentType.Pickup
                        && a.Status == AssignmentStatus.ReceivedAtFacility));
            var atFacility = pickedUpCount + inProcessOrders.Count(o =>
                o.FacilityStage == StageAtFacility || string.IsNullOrEmpty(o.FacilityStage));
            var washing = inProcessOrders.Count(o => o.FacilityStage == StageWashing);
            var ironing = inProcessOrders.Count(o => o.FacilityStage == StageIroning);

            var ready = await orderRepo.Query()
                .CountAsync(o => o.Status == OrderStatus.ReadyForDelivery);

            var deliveredToday = await orderRepo.Query()
                .CountAsync(o => o.Status == OrderStatus.Delivered
                    && o.DeliveredAt != null
                    && o.DeliveredAt >= todayStart);

            // Avg processing time (hours) over orders delivered in the last 7 days.
            var weekAgo = DateTime.UtcNow.AddDays(-7);
            var recent = await orderRepo.Query()
                .Where(o => o.DeliveredAt != null && o.DeliveredAt >= weekAgo
                    && o.FacilityReceivedAt != null && o.ReadyAt != null)
                .Select(o => new { o.FacilityReceivedAt, o.ReadyAt })
                .ToListAsync();

            double avgProcessingHours = 0;
            if (recent.Count > 0)
            {
                avgProcessingHours = recent
                    .Average(r => (r.ReadyAt!.Value - r.FacilityReceivedAt!.Value).TotalHours);
            }

            return Result<object>.Success(new
            {
                atFacility,
                washing,
                ironing,
                ready,
                deliveredToday,
                avgProcessingHours = Math.Round(avgProcessingHours, 1),
            }).ToResult();
        });

        // GET /api/facility/nearest?lat&lng — wireframe screen 7 "Drop at facility".
        // Returns the nearest active store location (or the first active one if no
        // coordinates are supplied).
        group.MapGet("/nearest", async (
            double? lat,
            double? lng,
            IRepository<StoreLocation> storeRepo) =>
        {
            var stores = await storeRepo.Query()
                .Where(s => s.IsActive)
                .ToListAsync();
            if (stores.Count == 0)
                return Result<object>.NotFound("No facility available").ToResult();

            StoreLocation nearest;
            double? distanceKm = null;
            if (lat.HasValue && lng.HasValue)
            {
                nearest = stores
                    .OrderBy(s => HaversineKm(lat.Value, lng.Value, s.Latitude, s.Longitude))
                    .First();
                distanceKm = HaversineKm(lat.Value, lng.Value, nearest.Latitude, nearest.Longitude);
            }
            else
            {
                nearest = stores[0];
            }

            return Result<object>.Success(new
            {
                id = nearest.Id,
                name = nearest.Name,
                addressLine1 = nearest.AddressLine1,
                addressLine2 = nearest.AddressLine2,
                latitude = nearest.Latitude,
                longitude = nearest.Longitude,
                isOpen = true, // Always "OPEN" for now per wireframe
                hours = "24/7",
                distanceKm,
                etaMinutes = distanceKm.HasValue ? (int)Math.Ceiling(distanceKm.Value / 0.4) : (int?)null,
            }).ToResult();
        });

        // GET /api/facility/orders/{id}/suggested-rider — wireframe screen 14 "Dispatch".
        // Returns the nearest online & available rider for the facility to dispatch this
        // delivery to. Distance is measured from the order's AssignedStore (or the rider's
        // current location if the store has no coordinates).
        group.MapGet("/orders/{id:guid}/suggested-rider", async (
            Guid id,
            IRepository<Order> orderRepo,
            IRepository<Rider> riderRepo,
            IRepository<StoreLocation> storeRepo) =>
        {
            var order = await orderRepo.GetByIdAsync(id);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            double? refLat = null, refLng = null;
            if (order.AssignedStoreId is Guid sid)
            {
                var store = await storeRepo.GetByIdAsync(sid);
                if (store != null) { refLat = store.Latitude; refLng = store.Longitude; }
            }

            // First try riders with a known position so the facility sees a
            // realistic distance estimate. If none are sharing location yet
            // (common in dev), fall back to any active+available rider so the
            // facility can still dispatch — better than "no rider available".
            var withLocation = await riderRepo.Query()
                .Include(r => r.User)
                .Where(r => r.IsActive && r.IsAvailable
                    && r.CurrentLat != null && r.CurrentLng != null)
                .ToListAsync();

            List<Rider> candidates;
            bool locationKnown;
            if (withLocation.Count > 0)
            {
                candidates = withLocation;
                locationKnown = true;
            }
            else
            {
                candidates = await riderRepo.Query()
                    .Include(r => r.User)
                    .Where(r => r.IsActive && r.IsAvailable)
                    .ToListAsync();
                locationKnown = false;
            }

            if (candidates.Count == 0)
                return Result<object>.NotFound("No online rider available").ToResult();

            Rider best;
            double? bestDistance = null;
            if (locationKnown && refLat.HasValue && refLng.HasValue)
            {
                best = candidates
                    .OrderBy(r => HaversineKm(refLat.Value, refLng.Value, r.CurrentLat!.Value, r.CurrentLng!.Value))
                    .First();
                bestDistance = HaversineKm(refLat.Value, refLng.Value, best.CurrentLat!.Value, best.CurrentLng!.Value);
            }
            else
            {
                best = candidates[0];
            }

            return Result<object>.Success(new
            {
                id = best.Id,
                name = best.User?.Name ?? "Rider",
                phone = best.User?.Phone ?? "",
                rating = 4.8, // Not modeled yet — wireframe shows a static rating.
                distanceKm = bestDistance,
                isOnline = true,
            }).ToResult();
        });

        // POST /api/facility/orders/{id}/dispatch { riderId } — wireframe screen 14.
        // Creates a Delivery OrderAssignment with Status=Offered so the rider sees
        // an offer screen with a 60s countdown. OrderStatus stays ReadyForDelivery
        // until the rider actually accepts.
        group.MapPost("/orders/{id:guid}/dispatch", async (
            Guid id,
            FacilityDispatchRequest request,
            IRepository<Order> orderRepo,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IConfiguration config,
            IRealtimePusher pusher,
            IGarmentService garments) =>
        {
            var order = await orderRepo.GetByIdAsync(id);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            // Accept either the four-bucket "Ready" sub-stage or the underlying status.
            var readyForDispatch =
                order.Status == OrderStatus.ReadyForDelivery ||
                (order.Status == OrderStatus.InProcess && order.FacilityStage == StageReady);
            if (!readyForDispatch)
                return Result<object>.Failure($"Order is not ready for dispatch (status={order.Status}).").ToResult();

            var dispatchBlock = await garments.ReadyBlockAsync(order);
            if (dispatchBlock != null) return Result<object>.Failure(dispatchBlock).ToResult();

            var rider = await riderRepo.GetByIdAsync(request.RiderId);
            if (rider == null) return Result<object>.NotFound("Rider not found").ToResult();

            var now = DateTime.UtcNow;

            // Guard: don't create a second active Delivery assignment for the
            // same order. We sweep stale "Offered" assignments whose timer has
            // already elapsed up to Expired first, so the facility can re-
            // dispatch if the previous rider didn't accept in time.
            var existingDeliveries = await assignmentRepo.Query()
                .Where(a => a.OrderId == order.Id
                    && a.Type == AssignmentType.Delivery
                    && (a.Status == AssignmentStatus.Offered
                        || a.Status == AssignmentStatus.Accepted
                        || a.Status == AssignmentStatus.InProgress
                        || a.Status == AssignmentStatus.Completed))
                .ToListAsync();

            var stillActive = false;
            foreach (var a in existingDeliveries)
            {
                if (a.Status == AssignmentStatus.Offered
                    && a.OfferExpiresAt.HasValue
                    && a.OfferExpiresAt.Value <= now)
                {
                    a.Status = AssignmentStatus.Expired;
                    a.UpdatedAt = now;
                    assignmentRepo.Update(a);
                }
                else
                {
                    stillActive = true;
                }
            }
            if (stillActive)
                return Result<object>.Failure("A delivery is already in flight for this order.").ToResult();
            var offerSeconds = config.GetValue<int>("OrderSettings:RiderOfferSeconds", 60);
            var assignment = new OrderAssignment
            {
                Id = Guid.NewGuid(),
                OrderId = order.Id,
                RiderId = rider.Id,
                Type = AssignmentType.Delivery,
                Status = AssignmentStatus.Offered,
                AssignedAt = now,
                OfferExpiresAt = now.AddSeconds(offerSeconds),
                CreatedAt = now,
                UpdatedAt = now,
            };
            await assignmentRepo.AddAsync(assignment);

            // Promote order to ReadyForDelivery (in case it was still in the InProcess/Ready bucket).
            if (order.Status == OrderStatus.InProcess)
            {
                order.Status = OrderStatus.ReadyForDelivery;
                order.ReadyAt ??= now;
                order.UpdatedAt = now;
                orderRepo.Update(order);
            }

            try
            {
                await assignmentRepo.SaveChangesAsync();
            }
            catch (DbUpdateException)
            {
                // Lost the race: between our "stillActive" check and this
                // insert, an auto-offer (rider polling /jobs) or a concurrent
                // dispatch created an active Delivery assignment. The partial
                // unique index on OrderAssignments (OrderId, Type) rejected
                // our row. Detach it and persist the sweep/promotion updates
                // that are still valid, then tell the facility to retry.
                assignmentRepo.Remove(assignment);
                try { await assignmentRepo.SaveChangesAsync(); } catch { /* best-effort */ }
                return Result<object>.Failure("A delivery is already in flight for this order.").ToResult();
            }

            // Realtime nudge so the chosen rider's app pops the offer screen
            // immediately instead of waiting for the next poll. The ops app
            // listens for "NewJobAvailable" on the notifications hub.
            // Fire-and-forget — the offer row is already committed.
            _ = pusher.PushToUserAsync(rider.UserId, "NewJobAvailable", new
            {
                assignmentId = assignment.Id,
                orderId = order.Id,
                type = assignment.Type.ToString(),
                expiresAt = assignment.OfferExpiresAt,
            });

            return Result<object>.Success(new
            {
                assignmentId = assignment.Id,
                riderId = rider.Id,
                offerExpiresAt = assignment.OfferExpiresAt,
                secondsRemaining = offerSeconds,
            }).ToResult();
        });

        // POST /api/facility/orders/{id}/receive-direct — solo-operator fast
        // path for the rider→facility drop-off. Skips the drop OTP, but ONLY
        // when the SAME person carried the bag: we load the active Pickup
        // assignment's Rider.UserId and bypass the OTP only if it equals the
        // caller. If a DIFFERENT person carried it (split team), we refuse and
        // tell them to use the OTP flow — so the handshake re-engages exactly
        // when two distinct people are involved. On success this applies the
        // identical state changes POST /api/facility/drop/verify makes.
        group.MapPost("/orders/{id:guid}/receive-direct", async (
            Guid id,
            ClaimsPrincipal user,
            IRepository<OrderAssignment> assignmentRepo,
            IRepository<Order> orderRepo,
            IAzureBlobService blobService,
            IRealtimePusher pusher) =>
        {
            var callerUserId = user.GetUserId();
            var now = DateTime.UtcNow;

            var assignment = await assignmentRepo.Query()
                .Where(a => a.OrderId == id
                    && a.Type == AssignmentType.Pickup
                    && a.Status == AssignmentStatus.InTransitToFacility)
                .Include(a => a.Rider)
                .OrderByDescending(a => a.UpdatedAt)
                .FirstOrDefaultAsync();

            if (assignment == null)
                return Result<object>.Failure(
                    "No bag is in transit to the facility for this order.").ToResult();

            // Ownership gate: bypass the OTP only for the same person. A split
            // team (different rider vs facility person) must use the OTP flow.
            if (assignment.Rider == null || assignment.Rider.UserId != callerUserId)
                return Result<object>.Failure(
                    "This bag was carried by someone else. Verify the rider's drop code (OTP) to receive it.").ToResult();

            var order = await orderRepo.Query()
                .Where(o => o.Id == assignment.OrderId)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .Include(o => o.DeliverySlot)
                .FirstOrDefaultAsync();
            if (order == null)
                return Result<object>.NotFound("Order not found").ToResult();

            // Exact same state changes as POST /api/facility/drop/verify.
            assignment.Status = AssignmentStatus.ReceivedAtFacility;
            assignment.DroppedAtFacilityAt = now;
            assignment.CompletedAt = now;
            assignment.DropOtp = null;
            assignment.DropOtpExpiresAt = null;
            assignment.UpdatedAt = now;
            assignmentRepo.Update(assignment);

            order.UpdatedAt = now;
            orderRepo.Update(order);

            await orderRepo.SaveChangesAsync();

            _ = pusher.PushToRoleAsync("FacilityStaff", "ReceiveNotification", new
            {
                title = $"Bag awaiting intake: #{order.OrderNumber}",
                body = $"{order.User?.Name ?? "Customer"} · verify items before processing",
                type = "OrderAwaitingFacilityIntake",
                orderId = order.Id,
                orderNumber = order.OrderNumber,
            });

            return Result<object>.Success(BuildDetail(order, blobService)).ToResult();
        });

        // POST /api/facility/orders/{id}/self-deliver — solo-operator fast path
        // for dispatch. Instead of offering the delivery to a rider, the CALLER
        // takes it themselves: it resolves/creates the caller's Rider row,
        // creates a Delivery assignment DIRECTLY in Accepted (skips Offered),
        // and performs the SAME order transition the rider accept path does
        // (OutForDelivery + fresh DeliveryOtp). Delivery still finishes via the
        // unchanged /me/job/{id}/confirm-delivery (OTP enforced) and
        // /me/job/{id}/collect-payment (COD gate) — those are untouched.
        group.MapPost("/orders/{id:guid}/self-deliver", async (
            Guid id,
            ClaimsPrincipal user,
            IRepository<Order> orderRepo,
            IRepository<Rider> riderRepo,
            IRepository<OrderAssignment> assignmentRepo,
            IAzureBlobService blobService,
            IRealtimePusher pusher,
            IGarmentService garments) =>
        {
            var order = await orderRepo.GetByIdAsync(id);
            if (order == null) return Result<object>.NotFound("Order not found").ToResult();

            // Same readiness check the dispatch endpoint uses.
            var readyForDispatch =
                order.Status == OrderStatus.ReadyForDelivery ||
                (order.Status == OrderStatus.InProcess && order.FacilityStage == StageReady);
            if (!readyForDispatch)
                return Result<object>.Failure($"Order is not ready for dispatch (status={order.Status}).").ToResult();

            var dispatchBlock = await garments.ReadyBlockAsync(order);
            if (dispatchBlock != null) return Result<object>.Failure(dispatchBlock).ToResult();

            var rider = await GetOrCreateRiderForCallerAsync(user, riderRepo);

            var now = DateTime.UtcNow;
            var assignment = new OrderAssignment
            {
                Id = Guid.NewGuid(),
                OrderId = order.Id,
                RiderId = rider.Id,
                Type = AssignmentType.Delivery,
                // Skip Offered: the operator is taking the delivery directly.
                Status = AssignmentStatus.Accepted,
                AssignedAt = now,
                AcceptedAt = now,
                CreatedAt = now,
                UpdatedAt = now,
            };
            await assignmentRepo.AddAsync(assignment);

            // Same order transition the rider accept path performs for a
            // Delivery assignment (RiderEndpoints /me/job/{id}/accept).
            order.Status = OrderStatus.OutForDelivery;
            order.OutForDeliveryAt ??= now;
            order.FacilityStage = null;
            var deliveryOtp = System.Security.Cryptography.RandomNumberGenerator
                .GetInt32(1000, 10000).ToString("D4");
            order.DeliveryOtp = deliveryOtp;
            order.DeliveryOtpHash = HashDeliveryOtp(deliveryOtp);
            order.UpdatedAt = now;
            orderRepo.Update(order);

            try
            {
                await assignmentRepo.SaveChangesAsync();
            }
            catch (DbUpdateException)
            {
                // Partial unique index rejected the insert: a delivery is
                // already active for this order. Detach and report the race.
                assignmentRepo.Remove(assignment);
                try { await assignmentRepo.SaveChangesAsync(); } catch { /* best-effort */ }
                return Result<object>.Failure("A delivery is already in flight for this order.").ToResult();
            }

            // Mirror the rider accept push so the customer's tracker flips to
            // OutForDelivery immediately. Fire-and-forget.
            _ = pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
            });

            // Re-load with the graph BuildDetail needs for the response.
            var detailOrder = await orderRepo.Query()
                .Where(o => o.Id == order.Id)
                .Include(o => o.User)
                .Include(o => o.Items)
                .Include(o => o.PickupSlot)
                .FirstOrDefaultAsync() ?? order;

            return Result<object>.Success(BuildDetail(detailOrder, blobService)).ToResult();
        });

        return group;
    }

    /// Resolve or auto-create the Rider row for the authenticated caller.
    /// Mirror of RiderEndpoints.GetOrCreateRiderAsync (kept local so the two
    /// endpoint files stay independent). The self-deliver route is gated
    /// FacilityStaffOnly; an Operator's token also carries the "Rider" claim,
    /// so this can safely auto-provision their rider profile. A pure
    /// FacilityStaff token (no Rider claim) is refused a new row.
    private static async Task<Rider> GetOrCreateRiderForCallerAsync(
        ClaimsPrincipal user, IRepository<Rider> riderRepo)
    {
        var userId = user.GetUserId();
        var rider = await riderRepo.Query().FirstOrDefaultAsync(r => r.UserId == userId);
        if (rider == null)
        {
            if (!user.IsInRole("Rider"))
                throw new UnauthorizedAccessException(
                    "Only rider-capable accounts can self-deliver.");

            rider = new Rider
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                IsActive = true,
                IsAvailable = false,
            };
            await riderRepo.AddAsync(rider);
            await riderRepo.SaveChangesAsync();
        }
        return rider;
    }

    // Mirror of OrderService.HashOtp / RiderEndpoints.HashDeliveryOtp so this
    // file can mint a delivery OTP hash on the self-deliver fast path.
    private static string HashDeliveryOtp(string otp)
    {
        var hash = System.Security.Cryptography.SHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(otp));
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    // Business timezone is IST (UTC+5:30, no DST). Given an IST calendar date
    // (its .Date component), return the [start, end) UTC instants that bound
    // that IST day, so date filtering / "today" counts align with the local
    // calendar rather than the UTC one.
    private static readonly TimeSpan IstOffset = new(5, 30, 0);
    private static (DateTime StartUtc, DateTime EndUtc) IstDayToUtcRange(DateTime istDate)
    {
        var startUtc = DateTime.SpecifyKind(istDate.Date, DateTimeKind.Utc) - IstOffset;
        return (startUtc, startUtc.AddDays(1));
    }

    private static double HaversineKm(double lat1, double lng1, double lat2, double lng2)
    {
        const double R = 6371.0; // km
        double dLat = (lat2 - lat1) * Math.PI / 180;
        double dLng = (lng2 - lng1) * Math.PI / 180;
        double a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
                   Math.Cos(lat1 * Math.PI / 180) * Math.Cos(lat2 * Math.PI / 180) *
                   Math.Sin(dLng / 2) * Math.Sin(dLng / 2);
        return R * 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    }

    internal static object BuildDetail(Order order, IAzureBlobService blobService)
    {
        var items = (order.Items ?? new List<OrderItem>()).Select(i => (object)new
        {
            serviceName = i.ServiceName,
            garmentTypeName = i.GarmentTypeName ?? "",
            quantity = i.Quantity,
            pricePerPiece = i.PricePerPiece,
            subtotal = i.Subtotal,
            treatmentName = i.TreatmentName,
            careLevelCode = i.CareLevelCode,
        }).ToList();

        string? pickupSlotDisplay = null;
        if (order.PickupSlot != null)
        {
            var slot = order.PickupSlot;
            pickupSlotDisplay = order.PickupDate.HasValue
                ? $"{order.PickupDate.Value:dd MMM}, {slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}"
                : $"{slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}";
        }

        var detailTags = OrderListTags.For(order, (ServiceZone?)null);
        var timeline = new List<object>();
        void AddIf(DateTime? ts, string status, string? note = null)
        {
            if (ts.HasValue) timeline.Add(new { status, timestamp = ts.Value, note });
        }
        AddIf(order.CreatedAt, "Created");
        AddIf(order.PickupCompletedAt, "PickedUp");
        AddIf(order.FacilityReceivedAt, StageAtFacility);

        // We only persist a single ProcessingStartedAt timestamp, but the
        // pipeline goes Washing → Ironing → Ready. Emit both intermediate
        // stages once the order has reached or passed them so the timeline
        // shows the full journey instead of a single fuzzy bucket.
        if (order.ProcessingStartedAt.HasValue)
        {
            var reachedIroning =
                order.FacilityStage == StageIroning ||
                order.FacilityStage == StageReady ||
                order.Status == OrderStatus.ReadyForDelivery ||
                order.Status == OrderStatus.OutForDelivery ||
                order.Status == OrderStatus.Delivered;

            timeline.Add(new
            {
                status = StageWashing,
                timestamp = order.ProcessingStartedAt.Value,
                note = (string?)null,
            });
            if (reachedIroning)
            {
                timeline.Add(new
                {
                    status = StageIroning,
                    timestamp = order.ProcessingStartedAt.Value,
                    note = (string?)null,
                });
            }
        }

        AddIf(order.ReadyAt, StageReady);
        AddIf(order.OutForDeliveryAt, "OutForDelivery");
        AddIf(order.DeliveredAt, "Delivered");

        return new
        {
            id = order.Id,
            orderNumber = order.OrderNumber,
            isTest = order.IsTest,
            alarmMode = order.AlarmMode.ToString(),
            alarmChangedBy = order.AlarmChangedBy,
            alarmChangedAt = order.AlarmChangedAt,
            alarmReason = order.AlarmReason,
            customerName = order.User?.Name ?? "Customer",
            status = WireStatus(order),
            createdAt = order.CreatedAt,
            specialInstructions = order.SpecialInstructions,
            facilityNotes = order.FacilityNotes,
            hasShoeItems = false,
            isExpressDelivery = order.IsExpressDelivery,
            careLevelCode = order.CareLevelCode,
            careLevelName = order.CareLevelName,
            careTurnaroundHours = order.CareTurnaroundHours,
            // Whole-order care look + "N of M premium" (same as the board list).
            careKind = detailTags.CareKind,
            premiumItemCount = detailTags.PremiumItemCount,
            totalItemCount = detailTags.TotalItemCount,
            isUrgent = order.IsUrgent,
            garmentCount = order.Items?.Sum(i => i.Quantity) ?? 0,
            isAwaitingCount = order.IsAwaitingCount,
            garmentTrackingEnabled = order.GarmentTrackingEnabled,
            items,
            shoeItems = new List<object>(),
            pickupPhotoUrls = (order.PickupPhotoUrls ?? new List<string>())
                .Select(u => blobService.GenerateSasUrl(u, 60)).ToList(),
            timeline,
            pickupSlotDisplay,
            // Bill: totalAmount already excludes walletDiscount (paid from wallet).
            totalAmount = order.TotalAmount,
            walletDiscount = order.WalletDiscount,
            paymentStatus = order.PaymentStatus.ToString(),
            isGoldenHour = order.IsGoldenHour,
            goldenHourCoins = order.GoldenHourCoins,
            goldenHourRupees = order.GoldenHourRupees,
            // Delivery time (plain local values, like pickupDate/Start/End).
            pickupDate = order.PickupDate,
            pickupStart = order.PickupSlot?.StartTime.ToString("HH:mm"),
            pickupEnd = order.PickupSlot?.EndTime.ToString("HH:mm"),
            deliveryDate = order.DeliveryDate,
            deliveryStart = order.DeliverySlot?.StartTime.ToString("HH:mm"),
            deliveryEnd = order.DeliverySlot?.EndTime.ToString("HH:mm"),
            deliverySlot = order.DeliverySlot == null ? null
                : $"{order.DeliverySlot.StartTime:HH\\:mm}-{order.DeliverySlot.EndTime:HH\\:mm}",
        };
    }
}

// Request DTOs for facility endpoints.
public record FacilityStatusUpdateRequest(string Status, string? Notes);
public record FacilityShoeStatusRequest(string ShoeItemId, string Status, string? Notes);
public record FacilityScanRequest(string OrderNumber);
public record FacilityDispatchRequest(Guid RiderId);
public record FacilityDropVerifyRequest(string Otp);
public record FacilityIntakeRequest(string? Notes);
