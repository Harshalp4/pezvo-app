namespace Pezvo.API.Application.Services;

using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Rider;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public class RiderService : IRiderService
{
    private readonly IRepository<Rider> _riderRepo;
    private readonly IRepository<User> _userRepo;
    private readonly IRepository<OrderAssignment> _assignmentRepo;
    private readonly IRepository<Order> _orderRepo;
    private readonly IRepository<ServiceZone> _zoneRepo;
    private readonly IFirestoreService _firestoreService;
    private readonly IAzureBlobService _blobService;
    private readonly IMapper _mapper;
    private readonly decimal _riderPayPerDelivery;
    private readonly int _offerWindowSeconds;

    // Assignment statuses that "occupy" an order and block new offers being created.
    // Cancelled, Expired, Declined are "dead" and allow re-offering.
    // InTransitToFacility: rider is carrying the order back — still active.
    private static readonly AssignmentStatus[] _activeStatuses =
    {
        AssignmentStatus.Offered,
        AssignmentStatus.Assigned,
        AssignmentStatus.Accepted,
        AssignmentStatus.InProgress,
        AssignmentStatus.Completed,
        AssignmentStatus.InTransitToFacility
    };

    public RiderService(
        IRepository<Rider> riderRepo,
        IRepository<User> userRepo,
        IRepository<OrderAssignment> assignmentRepo,
        IRepository<Order> orderRepo,
        IRepository<ServiceZone> zoneRepo,
        IFirestoreService firestoreService,
        IAzureBlobService blobService,
        IMapper mapper,
        IConfiguration config)
    {
        _zoneRepo = zoneRepo;
        _riderRepo = riderRepo;
        _userRepo = userRepo;
        _assignmentRepo = assignmentRepo;
        _orderRepo = orderRepo;
        _firestoreService = firestoreService;
        _blobService = blobService;
        _mapper = mapper;
        _riderPayPerDelivery = config.GetValue<decimal>("OrderSettings:RiderPayPerDelivery", 30);
        _offerWindowSeconds = config.GetValue<int>("OrderSettings:RiderOfferSeconds", 60);
    }

    // Blob storage container is private — raw URLs return 401 to anonymous
    // clients (including Flutter's Image.network). Wrap each URL in a
    // time-limited SAS token so the images render on the rider's device.
    private List<string> ToSasUrls(List<string>? urls)
    {
        if (urls == null || urls.Count == 0) return new List<string>();
        return urls.Select(u => _blobService.GenerateSasUrl(u, 60)).ToList();
    }

    public async Task<Result<List<RiderDto>>> GetAllRidersAsync()
    {
        var riders = await _riderRepo.Query().Include(r => r.User).ToListAsync();
        return Result<List<RiderDto>>.Success(riders.Select(r => _mapper.Map<RiderDto>(r)).ToList());
    }

    public async Task<Result<RiderDto>> CreateRiderAsync(CreateRiderRequest request)
    {
        var user = await _userRepo.GetByIdAsync(request.UserId);
        if (user == null) return Result<RiderDto>.NotFound("User not found");

        user.Role = UserRole.Rider;
        _userRepo.Update(user);

        var rider = new Rider
        {
            Id = Guid.NewGuid(),
            UserId = request.UserId,
            VehicleNumber = request.VehicleNumber,
            IsActive = true
        };

        await _riderRepo.AddAsync(rider);
        await _riderRepo.SaveChangesAsync();

        rider.User = user;
        return Result<RiderDto>.Success(_mapper.Map<RiderDto>(rider));
    }

    public async Task<Result<bool>> UpdateAvailabilityAsync(Guid riderId, bool isAvailable)
    {
        var rider = await _riderRepo.GetByIdAsync(riderId);
        if (rider == null) return Result<bool>.NotFound("Rider not found");

        rider.IsAvailable = isAvailable;
        _riderRepo.Update(rider);
        await _riderRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> UpdateLocationAsync(Guid riderId, LocationUpdateRequest request)
    {
        var rider = await _riderRepo.GetByIdAsync(riderId);
        if (rider == null) return Result<bool>.NotFound("Rider not found");

        rider.CurrentLat = request.Lat;
        rider.CurrentLng = request.Lng;
        rider.LastLocationUpdate = DateTime.UtcNow;
        _riderRepo.Update(rider);
        await _riderRepo.SaveChangesAsync();

        _ = _firestoreService.UpdateRiderLocationAsync(riderId, request.Lat, request.Lng);
        return Result<bool>.Success(true);
    }

    public async Task<Result<RiderJobsResponseDto>> GetRiderJobsAsync(
        Guid riderId,
        string? search = null,
        DateOnly? date = null)
    {
        // Step 1: lazy-expire any Offered assignments whose window has passed. This
        // runs cheaply on every rider fetch so we don't need a background worker.
        await ExpireStaleOffersAsync();

        // Step 2: auto-dispatch. Any order needing pickup/delivery that has no
        // currently-active assignment gets offered to the requesting rider.
        // Cancelled/Expired/Declined assignments are treated as "dead" and allow re-offering.
        // Availability gate (M2): a rider who has toggled themselves offline
        // must not receive fresh pickup offers. We still load their existing
        // assignments below so an offline rider can finish in-flight work.
        var thisRider = await _riderRepo.GetByIdAsync(riderId);
        // Operators (and any non-Rider staff) must NEVER enter the auto-offer
        // pool. They claim jobs via self-assign / available-pickups and never
        // tap "Accept", so auto-offering to them just piles up 60s offers that
        // expire, spawn duplicates, and leave /arrived firing on an Offered/
        // Expired assignment. Only genuine Riders receive offers.
        var riderUser = thisRider != null ? await _userRepo.GetByIdAsync(thisRider.UserId) : null;
        var canReceiveOffers = thisRider?.IsAvailable == true
            && riderUser?.Role == UserRole.Rider;

        var pickupStatuses = new[] { OrderStatus.Pending, OrderStatus.Confirmed, OrderStatus.RiderAssigned };
        var deliveryStatuses = new[] { OrderStatus.ReadyForDelivery };

        var unassignedPickups = canReceiveOffers
            ? await _orderRepo.Query()
                .Where(o => pickupStatuses.Contains(o.Status)
                    && !o.Assignments.Any(a => a.Type == AssignmentType.Pickup && _activeStatuses.Contains(a.Status)))
                .ToListAsync()
            : new List<Order>();

        var unassignedDeliveries = canReceiveOffers
            ? await _orderRepo.Query()
                .Where(o => deliveryStatuses.Contains(o.Status)
                    && !o.Assignments.Any(a => a.Type == AssignmentType.Delivery && _activeStatuses.Contains(a.Status)))
                .ToListAsync()
            : new List<Order>();

        var now = DateTime.UtcNow;
        var expiresAt = now.AddSeconds(_offerWindowSeconds);

        // Insert each offer with its own SaveChanges so a lost race on one
        // order doesn't abort the rest. Two riders polling at the same
        // instant can both pass the "no active assignment" check above;
        // the partial unique index on OrderAssignments (OrderId, Type)
        // WHERE Status IN (Offered, Accepted, InProgress, InTransitToFacility)
        // rejects the second insert — we catch that and simply skip the
        // order (the other rider got the offer).
        async Task TryCreateOfferAsync(Guid orderId, AssignmentType type)
        {
            var offer = new OrderAssignment
            {
                Id = Guid.NewGuid(),
                OrderId = orderId,
                RiderId = riderId,
                Type = type,
                Status = AssignmentStatus.Offered,
                AssignedAt = now,
                OfferExpiresAt = expiresAt,
                CreatedAt = now,
                UpdatedAt = now
            };
            await _assignmentRepo.AddAsync(offer);
            try
            {
                await _assignmentRepo.SaveChangesAsync();
            }
            catch (DbUpdateException)
            {
                // Unique-violation: another rider's poll (or a facility
                // dispatch) created an active assignment first. Detach the
                // failed insert so it doesn't poison later SaveChanges calls.
                _assignmentRepo.Remove(offer);
            }
        }

        foreach (var o in unassignedPickups)
        {
            await TryCreateOfferAsync(o.Id, AssignmentType.Pickup);
        }
        foreach (var o in unassignedDeliveries)
        {
            await TryCreateOfferAsync(o.Id, AssignmentType.Delivery);
        }

        // Step 3: load this rider's active assignments with all the rich data the app needs.
        // Also include Completed/ReceivedAtFacility pickups whose order hasn't been
        // delivered yet — those feed the "At Facility" tab so the rider has
        // read-only visibility of in-flight pickups currently being processed.
        var query = _assignmentRepo.Query()
            .Where(a => a.RiderId == riderId
                && (a.Status == AssignmentStatus.Offered
                    || a.Status == AssignmentStatus.Assigned
                    || a.Status == AssignmentStatus.Accepted
                    || a.Status == AssignmentStatus.InProgress
                    || a.Status == AssignmentStatus.InTransitToFacility
                    || (a.Type == AssignmentType.Pickup
                        && (a.Status == AssignmentStatus.Completed
                            || a.Status == AssignmentStatus.ReceivedAtFacility)
                        && a.Order.Status != OrderStatus.Delivered
                        && a.Order.Status != OrderStatus.Cancelled)));

        // Server-side search: match against order number (case-insensitive
        // contains). Keeps the client dumb — all filtering lives here.
        if (!string.IsNullOrWhiteSpace(search))
        {
            var term = search.Trim().ToLower();
            query = query.Where(a => a.Order.OrderNumber.ToLower().Contains(term));
        }

        // Server-side date filter: match assignment.AssignedAt by calendar day.
        if (date is DateOnly d)
        {
            var dayStart = new DateTime(d.Year, d.Month, d.Day, 0, 0, 0, DateTimeKind.Utc);
            var dayEnd = dayStart.AddDays(1);
            query = query.Where(a =>
                a.AssignedAt >= dayStart && a.AssignedAt < dayEnd);
        }

        var assignments = await query
            .Include(a => a.Order).ThenInclude(o => o.User)
            .Include(a => a.Order).ThenInclude(o => o.Address)
            .Include(a => a.Order).ThenInclude(o => o.PickupSlot)
                .Include(a => a.Order).ThenInclude(o => o.DeliverySlot)
            .Include(a => a.Order).ThenInclude(o => o.Items)
            .OrderByDescending(a => a.AssignedAt)
            .ToListAsync();

        _zones ??= await _zoneRepo.Query().AsNoTracking().ToListAsync();
        RiderAssignmentDto ToDto(OrderAssignment a) => BuildAssignmentDto(a);

        // Partition pickups by status on the server so the dashboard tabs
        // are pure render:
        //   Pickup tab     → not yet picked up
        //   To Drop tab    → picked up, rider is carrying it back (InTransit)
        //   At Facility    → dropped off, order in process at facility
        var pickupJobs = assignments
            .Where(a => a.Type == AssignmentType.Pickup
                && (a.Status == AssignmentStatus.Offered
                    || a.Status == AssignmentStatus.Assigned
                    || a.Status == AssignmentStatus.Accepted
                    || a.Status == AssignmentStatus.InProgress))
            .Select(ToDto)
            .ToList();
        var toDropJobs = assignments
            .Where(a => a.Type == AssignmentType.Pickup
                && a.Status == AssignmentStatus.InTransitToFacility)
            .Select(ToDto)
            .ToList();
        var atFacilityJobs = assignments
            .Where(a => a.Type == AssignmentType.Pickup
                && (a.Status == AssignmentStatus.Completed
                    || a.Status == AssignmentStatus.ReceivedAtFacility))
            .Select(ToDto)
            .ToList();
        var deliveryJobs = assignments
            .Where(a => a.Type == AssignmentType.Delivery)
            .Select(ToDto)
            .ToList();

        var todayStart = DateTime.UtcNow.Date;
        var completedToday = await _assignmentRepo.Query()
            .CountAsync(a => a.RiderId == riderId
                && a.Status == AssignmentStatus.Completed
                && a.CompletedAt >= todayStart);

        var pendingCount = pickupJobs.Count + toDropJobs.Count
            + atFacilityJobs.Count + deliveryJobs.Count;

        return Result<RiderJobsResponseDto>.Success(new RiderJobsResponseDto(
            pickupJobs, toDropJobs, atFacilityJobs, deliveryJobs,
            completedToday, pendingCount));
    }

    // Marks any Offered assignments whose window has passed as Expired.
    // Safe to call on every rider action — cheap guard that removes the need for a worker.
    private async Task ExpireStaleOffersAsync()
    {
        var now = DateTime.UtcNow;
        var stale = await _assignmentRepo.Query()
            .Where(a => a.Status == AssignmentStatus.Offered
                && a.OfferExpiresAt != null
                && a.OfferExpiresAt < now)
            .ToListAsync();
        if (stale.Count == 0) return;
        foreach (var a in stale)
        {
            a.Status = AssignmentStatus.Expired;
            a.UpdatedAt = now;
            _assignmentRepo.Update(a);
        }
        await _assignmentRepo.SaveChangesAsync();
    }

    // Service zones (small table) for the AREA tag; loaded once per request.
    private List<ServiceZone>? _zones;
    private List<ServiceZone> Zones => _zones ??= _zoneRepo.Query().AsNoTracking().ToList();

    // Builds the rich DTO used by every rider-assignment response so shape stays in sync.
    private RiderAssignmentDto BuildAssignmentDto(OrderAssignment a)
    {
        var order = a.Order;
        var tags = OrderListTags.For(order, Zones);
        var garmentCount = order.Items?.Sum(i => i.Quantity) ?? 0;
        string? pickupSlotDisplay = null;
        if (order.PickupSlot != null)
        {
            var slot = order.PickupSlot;
            pickupSlotDisplay = order.PickupDate.HasValue
                ? $"{order.PickupDate.Value:dd MMM}, {slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}"
                : $"{slot.StartTime:HH\\:mm}-{slot.EndTime:HH\\:mm}";
        }

        int? secondsRemaining = null;
        if (a.Status == AssignmentStatus.Offered && a.OfferExpiresAt is DateTime exp)
        {
            var remaining = (int)Math.Ceiling((exp - DateTime.UtcNow).TotalSeconds);
            secondsRemaining = remaining < 0 ? 0 : remaining;
        }

        decimal? payout = a.Type == AssignmentType.Delivery ? _riderPayPerDelivery : null;

        return new RiderAssignmentDto(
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
                ToSasUrls(order.PickupPhotoUrls),
                order.FacilityStage,
                order.FacilityReceivedAt,
                order.ProcessingStartedAt,
                order.ReadyAt,
                order.OutForDeliveryAt,
                order.DeliveredAt,
                order.IsAwaitingCount,
                TotalAmount: order.TotalAmount,
                PaymentStatus: order.PaymentStatus.ToString(),
                PaymentMethod: order.PaymentMethod?.ToString(),
                WalletDiscount: order.WalletDiscount,
                IsGoldenHour: order.IsGoldenHour,
                GoldenHourCoins: order.GoldenHourCoins,
                GoldenHourRupees: order.GoldenHourRupees,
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
                order.Address.Lng),
            a.OfferExpiresAt,
            secondsRemaining,
            payout);
    }

    // Public hook so the endpoint layer can reuse the same DTO builder.
    public RiderAssignmentDto ToAssignmentDto(OrderAssignment a) => BuildAssignmentDto(a);

    private static string MaskPhone(string phone)
    {
        if (string.IsNullOrEmpty(phone) || phone.Length < 4) return phone;
        return new string('X', phone.Length - 4) + phone[^4..];
    }

    // Real dialable phone for the rider, or null when there is nothing callable:
    // empty (email signup, phone not set) or a scrubbed deleted-account placeholder.
    private static string? RealPhone(string phone)
    {
        if (string.IsNullOrEmpty(phone) || phone.StartsWith("del_")) return null;
        return phone;
    }

    // IST business timezone (UTC+5:30, no DST). Earnings windows are anchored
    // to the local calendar day/week/month, not UTC.
    private static readonly TimeSpan IstOffset = new(5, 30, 0);

    public async Task<Result<RiderEarningsResponse>> GetEarningsAsync(Guid riderId, string? period = null)
    {
        var rider = await _riderRepo.GetByIdAsync(riderId);
        if (rider == null) return Result<RiderEarningsResponse>.NotFound("Rider not found");

        // Compute the UTC lower bound for the requested window from the IST
        // calendar. Default window is "today" so the tab shows the current
        // day's pay. Deliveries pay; pickups don't (they complete as
        // ReceivedAtFacility, which we exclude anyway).
        var istNow = DateTime.UtcNow + IstOffset;
        DateTime windowStartUtc = (period?.ToLowerInvariant()) switch
        {
            "week" => DateTime.SpecifyKind(istNow.Date.AddDays(-(int)istNow.DayOfWeek), DateTimeKind.Utc) - IstOffset,
            "month" => DateTime.SpecifyKind(new DateTime(istNow.Year, istNow.Month, 1), DateTimeKind.Utc) - IstOffset,
            _ => DateTime.SpecifyKind(istNow.Date, DateTimeKind.Utc) - IstOffset, // today
        };

        // Completed assignments in the window. Only Delivery assignments earn;
        // include the order for recent-job detail.
        var completed = await _assignmentRepo.Query()
            .Where(a => a.RiderId == riderId
                && a.Status == AssignmentStatus.Completed
                && a.CompletedAt != null
                && a.CompletedAt >= windowStartUtc
                // Test orders don't count towards rider earnings.
                && !a.Order.IsTest)
            .Include(a => a.Order).ThenInclude(o => o.User)
            .OrderByDescending(a => a.CompletedAt)
            .ToListAsync();

        decimal AmountFor(OrderAssignment a) =>
            a.Type == AssignmentType.Delivery ? _riderPayPerDelivery : 0m;

        var totalEarnings = completed.Sum(AmountFor);
        var jobCount = completed.Count;
        var pickupCount = completed.Count(a => a.Type == AssignmentType.Pickup);
        var deliveryCount = completed.Count(a => a.Type == AssignmentType.Delivery);

        // Daily breakdown keyed by IST calendar date (yyyy-MM-dd).
        var dailyBreakdown = completed
            .GroupBy(a => (a.CompletedAt!.Value + IstOffset).ToString("yyyy-MM-dd"))
            .Select(g => new DailyEarningDto(g.Key, g.Sum(AmountFor), g.Count()))
            .OrderByDescending(d => d.Date)
            .ToList();

        var recentJobs = completed
            .Take(20)
            .Select(a => new RecentJobDto(
                a.OrderId.ToString(),
                a.Order?.OrderNumber ?? "",
                a.Type.ToString(),
                AmountFor(a),
                a.CompletedAt,
                a.Order?.User?.Name))
            .ToList();

        return Result<RiderEarningsResponse>.Success(new RiderEarningsResponse(
            totalEarnings, jobCount, pickupCount, deliveryCount,
            dailyBreakdown, recentJobs));
    }
}
