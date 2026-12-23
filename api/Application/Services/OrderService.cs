namespace Pezvo.API.Application.Services;

using System.Security.Cryptography;
using System.Text;
using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public class OrderService : IOrderService
{
    private readonly IOrderRepository _orderRepo;
    private readonly IRepository<Domain.Entities.Service> _serviceRepo;
    private readonly IRepository<GarmentType> _garmentTypeRepo;
    private readonly IRepository<PickupSlot> _slotRepo;
    private readonly IRepository<User> _userRepo;
    private readonly IRepository<CoinsLedger> _coinsRepo;
    private readonly IFirestoreService _firestoreService;
    private readonly INotificationService _notificationService;
    private readonly IReferralService _referralService;
    private readonly IRealtimePusher _pusher;
    private readonly IWalletService _wallet;
    private readonly IRewardsService _rewards;
    private readonly AppDbContext _context;
    private readonly Garments.IGarmentService _garments;
    private readonly IMapper _mapper;
    private readonly IConfiguration _config;
    private readonly ILogger<OrderService> _logger;

    public OrderService(
        IOrderRepository orderRepo,
        IRepository<Domain.Entities.Service> serviceRepo,
        IRepository<GarmentType> garmentTypeRepo,
        IRepository<PickupSlot> slotRepo,
        IRepository<User> userRepo,
        IRepository<CoinsLedger> coinsRepo,
        IFirestoreService firestoreService,
        INotificationService notificationService,
        IReferralService referralService,
        IRealtimePusher pusher,
        IWalletService wallet,
        IRewardsService rewards,
        AppDbContext context,
        IMapper mapper,
        IConfiguration config,
        ILogger<OrderService> logger,
        Garments.IGarmentService garments)
    {
        _garments = garments;
        _orderRepo = orderRepo;
        _serviceRepo = serviceRepo;
        _garmentTypeRepo = garmentTypeRepo;
        _slotRepo = slotRepo;
        _userRepo = userRepo;
        _coinsRepo = coinsRepo;
        _firestoreService = firestoreService;
        _notificationService = notificationService;
        _referralService = referralService;
        _pusher = pusher;
        _wallet = wallet;
        _rewards = rewards;
        _context = context;
        _mapper = mapper;
        _config = config;
        _logger = logger;
    }

    public Task<Result<OrderDetailDto>> CreateOrderAsync(Guid userId, CreateOrderRequest request)
        => CreateOrderCoreAsync(userId, request);

    /// <summary>
    /// Price an order exactly as placing it would — the same code path
    /// (CreateOrderCoreAsync) inside a transaction that is rolled back, so the
    /// app's order summary can never disagree with the bill (minimum-order
    /// top-up, coins, student / admin / coupon discounts, express, urgent fee,
    /// wallet, care levels). Nothing is saved, redeemed or notified.
    /// </summary>
    public async Task<Result<OrderPreviewDto>> PreviewOrderAsync(Guid userId, CreateOrderRequest request)
    {
        OrderPreviewDto? preview = null;
        var result = await CreateOrderCoreAsync(userId, request, previewSink: p => preview = p);
        if (preview != null) return Result<OrderPreviewDto>.Success(preview);
        return Result<OrderPreviewDto>.Failure(result.Error ?? "Could not price this order.", result.StatusCode == 0 ? 400 : result.StatusCode);
    }

    private async Task<Result<OrderDetailDto>> CreateOrderCoreAsync(Guid userId, CreateOrderRequest request, Lead? attributionLead = null, Guid? attributionOperatorId = null,
        Action<OrderPreviewDto>? previewSink = null)
    {
        var isPreview = previewSink != null;
        await using var transaction = await _context.Database.BeginTransactionAsync(System.Data.IsolationLevel.RepeatableRead);
        try
        {
            var installCampaign = request.InstallationId is Guid installationId
                ? await _context.AppInstallations.AsNoTracking()
                    .Where(i => i.Id == installationId)
                    .Select(i => i.CampaignUtm).FirstOrDefaultAsync()
                : null;
            installCampaign = CampaignLabels.Sanitize(installCampaign);
            var user = await _userRepo.GetByIdAsync(userId);
            if (user == null) return Result<OrderDetailDto>.NotFound("User not found");

            // ── Abuse guard: cap concurrent orders + throttle repeat cancellers.
            // Stops a bot (or a person) from spamming false bookings. All knobs
            // are admin-editable via AppConfig; the allowlist exempts testing.
            var og = await LoadOrderGuardAsync();
            if (!isPreview && og.Enabled && !og.AllowlistUserIds.Contains(userId))
            {
                var activeCount = await _context.Orders.CountAsync(o =>
                    o.UserId == userId
                    && o.Status != Domain.Enums.OrderStatus.Delivered
                    && o.Status != Domain.Enums.OrderStatus.Cancelled);
                if (activeCount >= og.MaxActivePerUser)
                    return Result<OrderDetailDto>.Failure(
                        $"You already have {activeCount} orders in progress. Please wait for one to finish before booking another.");

                var since = DateTime.UtcNow.AddDays(-og.CancelWindowDays);
                var recentCancels = await _context.Orders.CountAsync(o =>
                    o.UserId == userId
                    && o.Status == Domain.Enums.OrderStatus.Cancelled
                    && o.CreatedAt >= since);
                if (recentCancels >= og.CancelThreshold)
                    return Result<OrderDetailDto>.Failure(
                        "Too many recent cancellations on your account, so new bookings are paused for now. Please contact support to continue.");
            }

            // Validate address belongs to user
            var address = await _context.Addresses.FirstOrDefaultAsync(
                a => a.Id == request.AddressId && a.UserId == userId && !a.IsDeleted);
            if (address == null) return Result<OrderDetailDto>.Failure("Address not found or does not belong to user");

            // Geo-fencing: Validate address pincode is in an active service zone
            if (!string.IsNullOrEmpty(address.Pincode))
            {
                var isServiceable = await _context.ServiceZones
                    .AnyAsync(z => z.Pincode == address.Pincode && z.IsActive);
                // Only enforce if service zones exist (skip check if no zones configured yet)
                var anyZonesConfigured = await _context.ServiceZones.AnyAsync();
                if (anyZonesConfigured && !isServiceable)
                    return Result<OrderDetailDto>.Failure($"Sorry, we don't serve pincode {address.Pincode} yet. Please use an address in our service area.");
            }

            // Preview never burns an order number (sequences ignore rollback).
            var orderNumber = isPreview ? "PREVIEW" : await _orderRepo.GenerateOrderNumberAsync();

            // Calculate items and subtotal
            var items = new List<OrderItem>();
            decimal subTotal = 0;
            var careLevels = new CareLevelResolver(_context);

            foreach (var itemReq in request.Items)
            {
                var service = await _serviceRepo.GetByIdAsync(itemReq.ServiceId);
                if (service == null) return Result<OrderDetailDto>.Failure($"Service {itemReq.ServiceId} not found");

                GarmentType? garmentType = null;
                if (itemReq.GarmentTypeId.HasValue)
                {
                    garmentType = await _garmentTypeRepo.GetByIdAsync(itemReq.GarmentTypeId.Value);
                    if (garmentType == null) return Result<OrderDetailDto>.Failure($"Garment type {itemReq.GarmentTypeId} not found");
                }

                var quote = await careLevels.QuoteAsync(service, garmentType,
                    itemReq.CareLevel, itemReq.ServiceTreatmentId, request.CareLevel);
                var line = BuildLine(service, garmentType, itemReq.Quantity, quote);
                subTotal += line.Subtotal;
                items.Add(line);
            }

            // Pricing comes from the DB AppConfig (editable in the admin portal),
            // so the rates the app shows and the backend charges stay in lockstep.
            var pricing = await LoadPricingAsync();
            var coinsPerRupee = pricing.CoinsPerRupee;
            var maxCoinRedemptionPct = pricing.MaxCoinRedemptionPercent / 100m;
            var studentDiscountPct = pricing.StudentDiscountPercent / 100m;
            var expressChargePct = pricing.ExpressChargePercent / 100m;

            // Skip-count orders are booked with zero items — the bill (and all
            // discounts) are computed later in UpdateOrderItemsAsync when the
            // rider finalizes the garment count. Here we only validate + reserve
            // the coupon/coins INTENT.
            var isSkipItems = items.Count == 0;
            var itemsSubtotal = subTotal;

            // Global minimum order value (service-charge floor) applies to
            // add-items orders now; skip-count orders get the same floor applied
            // at pickup finalize. Never top up a zero (skip-count) subtotal.
            if (!isSkipItems && subTotal < pricing.MinOrderValue)
                subTotal = pricing.MinOrderValue;

            // Coin redemption. Deferred entirely for skip-count orders — coins
            // are redeemed against the finalized bill at pickup so we never
            // over-redeem against a zero bill.
            decimal coinDiscount = 0;
            int coinsRedeemed = 0;
            CoinsLedger? redeemLedger = null;
            if (!isSkipItems && request.CoinsToRedeem > 0)
            {
                var maxCoins = (int)(subTotal * maxCoinRedemptionPct * coinsPerRupee);
                coinsRedeemed = Math.Min(request.CoinsToRedeem, Math.Min(user.CoinBalance, maxCoins));
                coinDiscount = (decimal)coinsRedeemed / coinsPerRupee;

                user.CoinBalance -= coinsRedeemed;
                _userRepo.Update(user);

                redeemLedger = new CoinsLedger
                {
                    Id = Guid.NewGuid(),
                    UserId = userId,
                    Amount = -coinsRedeemed,
                    Type = CoinsType.Redeemed,
                    Description = $"Redeemed for order {orderNumber}"
                };
                await _coinsRepo.AddAsync(redeemLedger);
            }

            // Student discount. One offer per order: the student discount counts
            // as the order's offer, so a coupon or promo code replaces it.
            var hasCode = !string.IsNullOrWhiteSpace(request.CouponCode);
            decimal studentDiscount = user.IsStudentVerified && !hasCode ? subTotal * studentDiscountPct : 0;

            // Admin per-user custom discount
            var userDiscount = isSkipItems ? null : await _context.Set<UserDiscount>()
                .Where(d => d.UserId == userId && d.IsActive
                        && (d.ExpiresAt == null || d.ExpiresAt > DateTime.UtcNow)
                        && (d.UsageLimit == null || d.UsageCount < d.UsageLimit))
                .FirstOrDefaultAsync();
            decimal adminDiscountAmount = 0;
            Guid? userDiscountId = null;
            if (userDiscount != null)
            {
                adminDiscountAmount = userDiscount.Type == Domain.Enums.DiscountType.Percentage
                    ? Math.Round((subTotal - coinDiscount - studentDiscount) * userDiscount.Value / 100, 2)
                    : Math.Min(userDiscount.Value, subTotal - coinDiscount - studentDiscount);
                userDiscount.UsageCount++;
                userDiscountId = userDiscount.Id;
            }

            // Coupon / promo-code discount. A single code field accepts either a
            // per-user Coupon (welcome bonus, spin/scratch wins) or an admin
            // campaign PromoCode (e.g. "DIWALI50"). Only one applies per order.
            decimal couponDiscount = 0;
            Guid? couponId = null;
            Guid? promoCodeId = null;
            decimal promoDiscount = 0;
            // Captured for first-touch acquisition attribution when a campaign
            // code is applied (see the PromoRedemption block below).
            string? promoAcqCode = null;
            string? promoAcqSourceName = null;
            if (!string.IsNullOrWhiteSpace(request.CouponCode))
            {
                var code = request.CouponCode.Trim().ToUpperInvariant();
                var now = DateTime.UtcNow;
                var afterOtherDiscounts = subTotal - coinDiscount - studentDiscount - adminDiscountAmount;

                var coupon = await _context.Coupons.FirstOrDefaultAsync(c =>
                    c.Code == code
                    && c.UserId == userId
                    && !c.IsUsed
                    && c.ExpiresAt > now);

                if (coupon != null)
                {
                    // Skip-count orders have no bill yet: reserve the coupon and
                    // defer both the MinOrderAmount check and the discount math to
                    // UpdateOrderItemsAsync. Add-items orders compute + enforce now.
                    if (!isSkipItems)
                    {
                        if (subTotal < coupon.MinOrderAmount)
                            return Result<OrderDetailDto>.Failure($"Minimum order amount for this coupon is ₹{coupon.MinOrderAmount}.");

                        couponDiscount = ComputeRewardDiscount(coupon.Type, coupon.Value, null, afterOtherDiscounts);
                    }

                    coupon.IsUsed = true;
                    coupon.UsedOnOrderId = null; // Will be set after order creation
                    couponId = coupon.Id;
                }
                else
                {
                    // Not a per-user coupon — try a campaign promo code.
                    var promo = await _context.PromoCodes.FirstOrDefaultAsync(p =>
                        p.Code == code
                        && p.IsActive
                        && p.ExpiresAt > now
                        && (p.StartsAt == null || p.StartsAt <= now));

                    if (promo == null)
                        return Result<OrderDetailDto>.Failure("Invalid or expired coupon code.");

                    var userUses = await _context.PromoRedemptions
                        .CountAsync(r => r.PromoCodeId == promo.Id && r.UserId == userId);
                    if (userUses >= promo.MaxPerUser)
                        return Result<OrderDetailDto>.Failure("You've already used this code.");

                    // Influencer / new-customer codes are valid ONLY on a user's
                    // first order. A user with any prior (non-cancelled) order is
                    // an existing customer and can't consume the acquisition code.
                    if (promo.NewCustomersOnly)
                    {
                        var hasPriorOrder = await _context.Orders.AnyAsync(o =>
                            o.UserId == userId && o.Status != OrderStatus.Cancelled);
                        if (hasPriorOrder)
                            return Result<OrderDetailDto>.Failure(
                                "This code is valid on your first order only.");
                    }

                    // Add-items: enforce the minimum against the known bill now.
                    // Skip-count: defer the min check to the pickup finalize.
                    if (!isSkipItems && subTotal < promo.MinOrderAmount)
                        return Result<OrderDetailDto>.Failure($"Minimum order amount for this coupon is ₹{promo.MinOrderAmount}.");

                    // Atomic total-cap guard: one conditional UPDATE so the global
                    // redemption limit can't be exceeded under concurrent orders.
                    // This reserves the slot for both paths; a skip-count order that
                    // ends up below the minimum releases it again at finalize.
                    var incremented = await _context.PromoCodes
                        .Where(p => p.Id == promo.Id
                            && (p.MaxTotalRedemptions == null || p.TimesRedeemed < p.MaxTotalRedemptions))
                        .ExecuteUpdateAsync(s => s.SetProperty(p => p.TimesRedeemed, p => p.TimesRedeemed + 1));
                    if (incremented == 0)
                        return Result<OrderDetailDto>.Failure("This offer has reached its redemption limit.");

                    promoCodeId = promo.Id;
                    promoAcqCode = promo.Code;
                    promoAcqSourceName = promo.SourceName;
                    if (!isSkipItems)
                    {
                        var raw = ComputeRewardDiscount(promo.Type, promo.Value, promo.MaxDiscountAmount, afterOtherDiscounts);
                        couponDiscount = raw;
                        promoDiscount = raw;
                    }
                    // Skip-count: promoDiscount stays 0 (pending). The
                    // PromoRedemption row created below acts as the reservation,
                    // finalized to the real discount at pickup.
                }
            }

            // Care level for the whole order (rider-count orders price their
            // lines with it later). Premium Express means express handling;
            // its speed is already in the level price, so care level lines are
            // never charged the express surcharge.
            var orderLevel = await ResolveOrderCareLevelAsync(request.CareLevel, items, null, careLevels, request.CareServiceId);
            var isExpressDelivery = request.IsExpressDelivery || IsExpressLevel(orderLevel, items);
            decimal expressCharge = isExpressDelivery
                ? CareLevelPricing.ExpressChargeBase(subTotal, CareLevelSubtotal(items)) * expressChargePct
                : 0;

            // Urgent / ASAP pickup: honour the request only while the feature is
            // enabled, and add the (admin-configurable, ₹0-by-default) fee.
            var isUrgent = request.IsUrgent && pricing.UrgentPickupEnabled;
            decimal urgentFee = isUrgent ? pricing.UrgentPickupFee : 0;

            decimal totalAmount = subTotal - coinDiscount - studentDiscount - adminDiscountAmount - couponDiscount + expressCharge + urgentFee;
            totalAmount = Math.Max(totalAmount, 0);

            // Generate OTPs
            var pickupOtp = RandomNumberGenerator.GetInt32(1000, 10000).ToString("D4");
            var deliveryOtp = RandomNumberGenerator.GetInt32(1000, 10000).ToString("D4");

            // Validate the chosen pickup template + date and enforce capacity
            // by counting orders that already booked this template on this date.
            if (request.PickupSlotId.HasValue)
            {
                if (!request.PickupDate.HasValue)
                    return Result<OrderDetailDto>.Failure("Pickup date is required when a slot is selected.");

                var slot = await _slotRepo.GetByIdAsync(request.PickupSlotId.Value);
                if (slot == null) return Result<OrderDetailDto>.Failure("Pickup slot not found");
                if (!slot.IsActive) return Result<OrderDetailDto>.Failure("Pickup slot is not available");

                var booked = await _orderRepo.Query().CountAsync(o =>
                    o.PickupSlotId == slot.Id &&
                    o.PickupDate == request.PickupDate.Value &&
                    o.Status != OrderStatus.Cancelled);
                if (booked >= slot.MaxOrders && !isPreview)
                    return Result<OrderDetailDto>.Failure("Pickup slot is full for the selected date.");
            }

            // Optional delivery time chosen at booking (newer app builds).
            // Same rules as changing it later: not before the clothes can be
            // ready, and not a full slot.
            if (request.DeliverySlotId.HasValue || request.DeliveryDate.HasValue)
            {
                if (!request.DeliverySlotId.HasValue || !request.DeliveryDate.HasValue)
                    return Result<OrderDetailDto>.Failure("Please pick a delivery day and time.");
                var deliverySlots = new DeliverySlots.DeliverySlotService(_context);
                var probe = new Order
                {
                    Status = OrderStatus.Pending,
                    PickupDate = isUrgent ? null : request.PickupDate,
                    PickupSlotId = isUrgent ? null : request.PickupSlotId,
                    CareTurnaroundHours = orderLevel?.TurnaroundHours,
                    IsExpressDelivery = isExpressDelivery,
                };
                var earliest = await deliverySlots.EarliestReadyUtcAsync(probe);
                var (_, deliveryError) = await deliverySlots.ValidateAsync(earliest, request.DeliveryDate.Value,
                    request.DeliverySlotId.Value, null, staff: false);
                if (deliveryError != null) return Result<OrderDetailDto>.Failure(deliveryError);
            }

            // Golden hour is decided server-side from the same slot list the
            // customer was shown — never trusted from the client.
            var (goldenSlotId, goldenCoins) = request.PickupSlotId.HasValue && request.PickupDate.HasValue
                ? await GetGoldenHourSlotAsync(request.PickupDate.Value)
                : (null, 0);
            var isGoldenHour = goldenSlotId.HasValue && goldenSlotId == request.PickupSlotId;

            var order = new Order
            {
                Id = Guid.NewGuid(),
                OrderNumber = orderNumber,
                LeadId = attributionLead?.Id,
                CampaignUtm = attributionLead?.Utm ?? installCampaign,
                LeadSource = attributionLead?.Source ?? (installCampaign == null ? null : "app_install_client_reported"),
                AttributionOperatorId = attributionOperatorId,
                UserId = userId,
                AddressId = request.AddressId,
                PickupSlotId = request.PickupSlotId,
                PickupDate = request.PickupDate,
                DeliveryDate = request.DeliverySlotId.HasValue ? request.DeliveryDate : null,
                DeliverySlotId = request.DeliveryDate.HasValue ? request.DeliverySlotId : null,
                Status = OrderStatus.Pending,
                SubTotal = subTotal,
                CoinDiscount = coinDiscount,
                StudentDiscount = studentDiscount,
                ExpressCharge = expressCharge,
                CouponDiscount = couponDiscount,
                CouponId = couponId,
                PromoCodeId = promoCodeId,
                AppliedPromoCode = promoCodeId.HasValue ? promoAcqCode : null,
                PaymentMethod = ParsePaymentMethod(request.PaymentMethod),
                AdminDiscount = adminDiscountAmount,
                UserDiscountId = userDiscountId,
                TotalAmount = totalAmount,
                PickupOtpHash = HashOtp(pickupOtp),
                PickupOtp = pickupOtp,
                DeliveryOtpHash = HashOtp(deliveryOtp),
                IsExpressDelivery = isExpressDelivery,
                CareLevelCode = orderLevel?.Code,
                CareLevelName = orderLevel?.Name,
                CareTurnaroundHours = orderLevel?.TurnaroundHours,
                CareCoinMultiplier = orderLevel?.CoinMultiplier,
                IsUrgent = isUrgent,
                UrgentFee = urgentFee,
                SpecialInstructions = request.SpecialInstructions,
                CoinsRedeemed = coinsRedeemed,
                // Record the redemption INTENT so a skip-count order can redeem
                // coins against the finalized bill at pickup. For add-items
                // orders it simply mirrors what was just redeemed.
                CoinsRequested = request.CoinsToRedeem,
                IsAwaitingCount = isSkipItems,
                WalletRequested = request.UseWallet,
                IsGoldenHour = isGoldenHour,
                GoldenHourCoins = isGoldenHour ? goldenCoins : 0,
                // Care & Service Terms consent (audit trail) for this order.
                AcceptedTermsVersion = string.IsNullOrWhiteSpace(request.AcceptedTermsVersion)
                    ? null : request.AcceptedTermsVersion.Trim(),
                TermsAcceptedAt = string.IsNullOrWhiteSpace(request.AcceptedTermsVersion)
                    ? null : DateTime.UtcNow,
                // Test customer / listed test phone → test order (left out of
                // reports and rewards; alarm per test_order_alarm_mode).
                IsTest = OrderAlarmPolicy.IsTestAtCreation(user, await TestPhonesSettingAsync()),
                Items = items
            };

            // Rewards wallet goes LAST, after every other discount. Skip-count
            // orders have a ₹0 bill here, so nothing is taken until pickup.
            await _wallet.ApplyToOrderAsync(order, totalAmount);

            // Link the coin redemption to this order (refunds already carry it).
            if (redeemLedger != null) redeemLedger.OrderId = order.Id;

            await _orderRepo.AddAsync(order);

            // Remember the user's accepted Care & Service Terms version so the app
            // only re-prompts (blocking) on the first order or when the version bumps.
            if (!string.IsNullOrWhiteSpace(request.AcceptedTermsVersion))
            {
                var termsUser = await _context.Users.FindAsync(userId);
                if (termsUser != null)
                {
                    termsUser.AcceptedTermsVersion = request.AcceptedTermsVersion.Trim();
                    termsUser.AcceptedTermsAt = DateTime.UtcNow;
                }
            }

            // Link coupon to this order
            if (couponId.HasValue)
            {
                var coupon = await _context.Coupons.FindAsync(couponId.Value);
                if (coupon != null) coupon.UsedOnOrderId = order.Id;
            }

            // Record campaign promo redemption (enforces per-user limit + audit).
            if (promoCodeId.HasValue)
            {
                await _context.PromoRedemptions.AddAsync(new PromoRedemption
                {
                    Id = Guid.NewGuid(),
                    PromoCodeId = promoCodeId.Value,
                    UserId = userId,
                    OrderId = order.Id,
                    DiscountAmount = promoDiscount,
                    RedeemedAt = DateTime.UtcNow,
                });

                // First-touch acquisition: stamp the code on the user the FIRST
                // time they ever redeem one, and never overwrite it — so an
                // influencer keeps credit for all this user's future orders.
                var acqUser = await _context.Users.FindAsync(userId);
                if (acqUser != null && string.IsNullOrEmpty(acqUser.AcquisitionSourceCode))
                {
                    acqUser.AcquisitionSourceCode = promoAcqCode;
                    acqUser.AcquisitionSourceName = promoAcqSourceName;
                    acqUser.AcquisitionAt = DateTime.UtcNow;

                    // Code linked to a marketing channel → that channel gets the
                    // customer (highest priority, never overwritten afterwards).
                    var promoChannelId = await _context.PromoCodes
                        .Where(p => p.Id == promoCodeId.Value)
                        .Select(p => p.MarketingChannelId)
                        .FirstOrDefaultAsync();
                    if (promoChannelId != null)
                    {
                        acqUser.AttributedChannelId = promoChannelId;
                        acqUser.AttributionMethod = Marketing.AcquisitionAttributionPolicy.PromoCode;
                    }
                }
            }

            await _orderRepo.SaveChangesAsync();

            if (isPreview)
            {
                var coinPricing = pricing;
                previewSink!(new OrderPreviewDto(
                    ItemsSubtotal: itemsSubtotal,
                    MinOrderValue: pricing.MinOrderValue,
                    MinOrderTopUp: subTotal - itemsSubtotal,
                    SubTotal: order.SubTotal,
                    CoinDiscount: order.CoinDiscount,
                    CoinsRedeemed: order.CoinsRedeemed,
                    StudentDiscount: order.StudentDiscount,
                    AdminDiscount: order.AdminDiscount,
                    CouponDiscount: order.CouponDiscount,
                    ExpressCharge: order.ExpressCharge,
                    UrgentFee: order.UrgentFee,
                    WalletDiscount: order.WalletDiscount,
                    TotalAmount: order.TotalAmount,
                    IsExpressDelivery: order.IsExpressDelivery,
                    IsAwaitingCount: order.IsAwaitingCount,
                    IsGoldenHour: order.IsGoldenHour,
                    GoldenHourCoins: order.GoldenHourCoins,
                    CoinsToEarn: CareLevelPricing.CoinsEarned(order.TotalAmount, coinPricing.CoinEarnPercent,
                        coinPricing.CoinsPerRupee, OrderCoinMultiplier(order)),
                    CareLevelCode: order.CareLevelCode,
                    CareLevelName: order.CareLevelName,
                    CareTurnaroundHours: order.CareTurnaroundHours,
                    Lines: items.Select(i => new OrderPreviewLineDto(i.ServiceId, i.GarmentTypeId, i.ServiceName,
                        i.GarmentTypeName, i.CareLevelCode, i.TreatmentName, i.Quantity, i.PricePerPiece, i.Subtotal)).ToList()));
                await transaction.RollbackAsync();
                _context.ChangeTracker.Clear();
                return Result<OrderDetailDto>.Failure("preview");
            }

            await transaction.CommitAsync();

            _logger.LogInformation("Order {OrderNumber} created for user {UserId}", orderNumber, userId);

            // A new order is Pending and immediately available for pickup (the
            // available-pickups list includes Pending), so nudge any connected
            // rider/operator dashboard to refresh instantly instead of waiting
            // for its next poll. Urgent orders get the loud broadcast. The area
            // (address locality/city) gives riders context in the alert.
            var pickupAddr = await _context.Set<Address>().FindAsync(request.AddressId);
            // Same locality string the ops lists use for their AREA filter.
            var area = await JobAreaAsync(pickupAddr);
            // Full pickup address + item count so the ops alert can show the
            // rider/operator where to go and what to expect, at a glance.
            var fullAddress = pickupAddr == null
                ? null
                : string.Join(", ", new[] { pickupAddr.FullLine1, pickupAddr.City }
                    .Where(s => !string.IsNullOrWhiteSpace(s)));
            var itemCount = items?.Sum(i => i.Quantity) ?? 0;
            var careKind = OrderCareKind.Compute(order.IsExpressDelivery, order.CareLevelCode,
                (items ?? new List<OrderItem>()).Select(i => i.CareLevelCode));
            var alertDetails = await JobAlertDetailsAsync(order, isUrgent,
                (items ?? new List<OrderItem>()).Select(i => ((string?)i.ServiceName, i.Quantity)));
            await NotifyNewJobAvailableAsync(
                order.Id, order.OrderNumber, isUrgent, area, fullAddress, itemCount, careKind, alertDetails);

            // Referral rewards are paid on the first DELIVERED order
            // (RewardsService.OnOrderDeliveredAsync), so placing and cancelling
            // an order can't earn them.

            var result = await _orderRepo.GetOrderWithDetailsAsync(order.Id);

            // Post-commit side effects. Run AFTER all DbContext usage and AWAIT them
            // (the notification service shares this request's scoped DbContext, so
            // fire-and-forget caused concurrent-access / disposed-context crashes).
            // Failures here must never fail the placed order.
            try
            {
                await _notificationService.SendNotificationAsync(userId, "Order Placed",
                    $"Your order {orderNumber} has been placed successfully!",
                    NotificationType.OrderUpdate, order.Id);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Order-placed notification failed for {OrderNumber}", orderNumber);
            }
            try
            {
                await _firestoreService.UpdateOrderStatusAsync(order.Id, order.Status.ToString(), DateTime.UtcNow);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Firestore sync failed for {OrderNumber}", orderNumber);
            }

            return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(result!));
        }
        catch (Exception ex)
        {
            await transaction.RollbackAsync();
            _logger.LogError(ex, "Error creating order for user {UserId}. Detail: {Detail}", userId, ex.InnerException?.Message ?? ex.Message);
            return Result<OrderDetailDto>.Failure($"Failed to create order: {ex.InnerException?.Message ?? ex.Message}");
        }
    }

    // ── Walk-in / counter order (operator-created) ──────────────────────────
    // The customer physically dropped items at the shop. Skips the whole pickup
    // leg: the order is created already "received at facility". Resolves or
    // auto-creates the customer by phone (claimable in-app later). No coupons /
    // coins — just the item total (per-piece rate card).
    public async Task<Result<OrderDetailDto>> CreateCounterOrderAsync(Guid operatorUserId, CounterOrderRequest request)
    {
        await using var transaction = await _context.Database.BeginTransactionAsync(System.Data.IsolationLevel.RepeatableRead);
        try
        {
            var name = (request.CustomerName ?? "").Trim();
            if (name.Length < 2) return Result<OrderDetailDto>.Failure("Customer name is required.");

            var digits = new string((request.CustomerPhone ?? "").Where(char.IsDigit).ToArray());
            if (digits.Length == 10) digits = "91" + digits;
            if (digits.Length != 12) return Result<OrderDetailDto>.Failure("Enter a valid 10-digit mobile number.");
            var phone = "+" + digits;

            var returnMethod = (request.ReturnMethod ?? "").Trim().ToLowerInvariant();
            if (returnMethod != "collection" && returnMethod != "delivery")
                return Result<OrderDetailDto>.Failure("Return method must be 'collection' or 'delivery'.");
            if (returnMethod == "delivery" && request.DeliveryAddress == null)
                return Result<OrderDetailDto>.Failure("A delivery address is required for home delivery.");

            if (request.Items == null || request.Items.Count == 0)
                return Result<OrderDetailDto>.Failure("Add at least one item.");

            // 1. Resolve or auto-create the customer by phone.
            var customer = await _userRepo.FirstOrDefaultAsync(u => u.Phone == phone);
            if (customer == null)
            {
                customer = new User
                {
                    Id = Guid.NewGuid(),
                    FirebaseUid = $"counter_{phone}",
                    Phone = phone,
                    Name = name,
                    PhoneVerified = false,
                    ReferralCode = "P" + Guid.NewGuid().ToString("N")[..7].ToUpperInvariant(),
                    Role = UserRole.Customer,
                };
                await _userRepo.AddAsync(customer);
                await _userRepo.SaveChangesAsync();
            }
            else if (string.IsNullOrWhiteSpace(customer.Name))
            {
                customer.Name = name;
                _userRepo.Update(customer);
            }

            // 2. Build items + subtotal from the per-piece rate card.
            var items = new List<OrderItem>();
            decimal subTotal = 0;
            var careLevels = new CareLevelResolver(_context);
            foreach (var itemReq in request.Items)
            {
                if (itemReq.Quantity <= 0) continue;
                var service = await _serviceRepo.GetByIdAsync(itemReq.ServiceId);
                if (service == null) return Result<OrderDetailDto>.Failure($"Service {itemReq.ServiceId} not found");
                GarmentType? garmentType = null;
                if (itemReq.GarmentTypeId.HasValue)
                {
                    garmentType = await _garmentTypeRepo.GetByIdAsync(itemReq.GarmentTypeId.Value);
                    if (garmentType == null) return Result<OrderDetailDto>.Failure($"Garment type {itemReq.GarmentTypeId} not found");
                }
                var quote = await careLevels.QuoteAsync(service, garmentType,
                    itemReq.CareLevel, itemReq.ServiceTreatmentId, request.CareLevel);
                var line = BuildLine(service, garmentType, itemReq.Quantity, quote);
                subTotal += line.Subtotal;
                items.Add(line);
            }
            if (items.Count == 0) return Result<OrderDetailDto>.Failure("Add at least one item.");
            var counterLevel = await ResolveOrderCareLevelAsync(request.CareLevel, items, null, careLevels);

            // Apply the global minimum order value if configured.
            var pricing = await LoadPricingAsync();
            if (subTotal < pricing.MinOrderValue) subTotal = pricing.MinOrderValue;

            // 3. Address. Delivery uses the operator-entered address; collection
            //    stores a lightweight "Shop collection" address (AddressId is
            //    required on Order, so both paths create a row).
            var addr = new Address
            {
                Id = Guid.NewGuid(),
                UserId = customer.Id,
                Label = returnMethod == "delivery" ? "Delivery" : "Shop collection",
                AddressLine1 = returnMethod == "delivery"
                    ? (request.DeliveryAddress!.AddressLine1 ?? "").Trim()
                    : "Collect from shop",
                AddressLine2 = returnMethod == "delivery" ? request.DeliveryAddress!.AddressLine2 : null,
                City = returnMethod == "delivery" ? (request.DeliveryAddress!.City ?? "").Trim() : "",
                Pincode = returnMethod == "delivery" ? (request.DeliveryAddress!.Pincode ?? "").Trim() : "",
            };
            await _context.Addresses.AddAsync(addr);

            // 4. Create the order — already received at the facility.
            var orderNumber = await _orderRepo.GenerateOrderNumberAsync();
            var now = DateTime.UtcNow;
            // Delivery orders need a delivery OTP for the return handoff;
            // collection orders don't (customer picks up over the counter).
            var deliveryOtp = returnMethod == "delivery"
                ? RandomNumberGenerator.GetInt32(1000, 10000).ToString("D4")
                : null;

            var order = new Order
            {
                Id = Guid.NewGuid(),
                OrderNumber = orderNumber,
                UserId = customer.Id,
                AddressId = addr.Id,
                Status = OrderStatus.InProcess,
                FacilityStage = "AtFacility",
                FacilityReceivedAt = now,
                SubTotal = subTotal,
                TotalAmount = subTotal,
                PaymentStatus = request.PaidNow ? PaymentStatus.Captured : PaymentStatus.Pending,
                Source = "walkin",
                ReturnMethod = returnMethod,
                SpecialInstructions = request.SpecialInstructions,
                DeliveryOtp = deliveryOtp,
                DeliveryOtpHash = deliveryOtp != null ? HashOtp(deliveryOtp) : null,
                IsAwaitingCount = false,
                IsExpressDelivery = IsExpressLevel(counterLevel, items),
                CareLevelCode = counterLevel?.Code,
                CareLevelName = counterLevel?.Name,
                CareTurnaroundHours = counterLevel?.TurnaroundHours,
                CareCoinMultiplier = counterLevel?.CoinMultiplier,
                IsTest = OrderAlarmPolicy.IsTestAtCreation(customer, await TestPhonesSettingAsync()),
                Items = items,
            };
            await _orderRepo.AddAsync(order);
            await _orderRepo.SaveChangesAsync();
            await transaction.CommitAsync();

            _logger.LogInformation(
                "Counter order {OrderNumber} created by operator {OperatorId} for customer {CustomerId} ({ReturnMethod}, paidNow={Paid})",
                orderNumber, operatorUserId, customer.Id, returnMethod, request.PaidNow);

            var result = await _orderRepo.GetOrderWithDetailsAsync(order.Id);
            return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(result!));
        }
        catch (Exception ex)
        {
            await transaction.RollbackAsync();
            _logger.LogError(ex, "Error creating counter order by operator {OperatorId}: {Detail}", operatorUserId, ex.InnerException?.Message ?? ex.Message);
            return Result<OrderDetailDto>.Failure($"Failed to create counter order: {ex.InnerException?.Message ?? ex.Message}");
        }
    }

    // ── Admin / telecaller: book a PICKUP on behalf of a customer (phone order) ──
    // Resolves/creates the customer by phone and their pickup address, then reuses
    // the normal app order path (CreateOrderAsync) so pickup slot, "rider counts
    // at pickup" (skip items), rider notification and everything else behave
    // exactly like a customer-placed order.
    public async Task<Result<OrderDetailDto>> CreateOrderForCustomerAsync(
        Guid operatorUserId, AdminCreateOrderRequest request)
    {
        try
        {
            var name = (request.CustomerName ?? "").Trim();
            if (name.Length < 2) return Result<OrderDetailDto>.Failure("Customer name is required.");

            var digits = new string((request.CustomerPhone ?? "").Where(char.IsDigit).ToArray());
            if (digits.Length == 10) digits = "91" + digits;
            if (digits.Length != 12) return Result<OrderDetailDto>.Failure("Enter a valid 10-digit mobile number.");
            var phone = "+" + digits;

            if (!request.IsUrgent && request.PickupSlotId == null)
                return Result<OrderDetailDto>.Failure("Pick a pickup slot, or choose ASAP.");

            // Attribution requires an explicit operator selection, never an inferred phone match.
            Lead? attributionLead = null;
            if (request.LeadId is Guid leadId)
            {
                attributionLead = await _context.Leads.AsNoTracking().FirstOrDefaultAsync(l => l.Id == leadId);
                if (attributionLead == null) return Result<OrderDetailDto>.Failure("Selected enquiry is unavailable.");
                if (!LeadAttributionPolicy.CanAttribute(attributionLead, digits))
                    return Result<OrderDetailDto>.Failure("Selected enquiry cannot be attributed to this order.");
            }

            // 1. Resolve / auto-create the customer by phone.
            var customer = await _userRepo.FirstOrDefaultAsync(u => u.Phone == phone);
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
                };
                await _userRepo.AddAsync(customer);
                await _userRepo.SaveChangesAsync();
            }
            else if (string.IsNullOrWhiteSpace(customer.Name))
            {
                customer.Name = name;
                _userRepo.Update(customer);
                await _userRepo.SaveChangesAsync();
            }

            // 2. Resolve the pickup address. Use an existing saved address of the
            //    customer, or create a new one from the operator's input.
            Guid addressId;
            if (request.AddressId is Guid existingId)
            {
                var owned = await _context.Addresses.AnyAsync(
                    a => a.Id == existingId && a.UserId == customer.Id && !a.IsDeleted);
                if (!owned) return Result<OrderDetailDto>.Failure("Selected address doesn't belong to this customer.");
                addressId = existingId;
            }
            else if (request.Address is { } a)
            {
                if (string.IsNullOrWhiteSpace(a.AddressLine1) || string.IsNullOrWhiteSpace(a.Pincode))
                    return Result<OrderDetailDto>.Failure("A pickup address with a pincode is required.");
                var addr = new Address
                {
                    Id = Guid.NewGuid(),
                    UserId = customer.Id,
                    Label = "Pickup",
                    AddressLine1 = a.AddressLine1.Trim(),
                    AddressLine2 = string.IsNullOrWhiteSpace(a.AddressLine2) ? null : a.AddressLine2!.Trim(),
                    City = (a.City ?? "").Trim(),
                    Pincode = a.Pincode.Trim(),
                    Lat = a.Lat ?? 0,
                    Lng = a.Lng ?? 0,
                };
                await _context.Addresses.AddAsync(addr);
                await _context.SaveChangesAsync();
                addressId = addr.Id;
            }
            else
            {
                return Result<OrderDetailDto>.Failure("Provide a pickup address (existing or new).");
            }

            // 3. Items: empty on the rider-counts path; otherwise the entered items.
            var items = request.RiderCountsAtPickup
                ? new List<OrderItemRequest>()
                : (request.Items ?? new List<OrderItemRequest>());

            // Record the requested service on the rider-counts path so the rider
            // knows what the customer asked for even before items are counted.
            var notes = request.SpecialInstructions?.Trim();
            if (request.RiderCountsAtPickup && request.ServiceId is Guid sid)
            {
                var svc = await _serviceRepo.GetByIdAsync(sid);
                if (svc != null)
                {
                    var tag = $"Requested service: {svc.Name}";
                    notes = string.IsNullOrWhiteSpace(notes) ? tag : $"{tag}. {notes}";
                }
            }
            notes = string.IsNullOrWhiteSpace(notes) ? null : $"[Booked by phone] {notes}";

            // 4. Reuse the normal order path — pickup slot, awaiting-count, rider
            //    notification, everything.
            var orderReq = new CreateOrderRequest(
                AddressId: addressId,
                PickupSlotId: request.IsUrgent ? null : request.PickupSlotId,
                PickupDate: request.PickupDate,
                Items: items,
                IsExpressDelivery: false,
                SpecialInstructions: notes,
                CoinsToRedeem: 0,
                CouponCode: null,
                IsUrgent: request.IsUrgent,
                AcceptedTermsVersion: "operator",
                CareLevel: request.CareLevel,
                CareServiceId: request.ServiceId);

            return await CreateOrderCoreAsync(customer.Id, orderReq, attributionLead, attributionLead == null ? null : operatorUserId);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Error creating phone order by operator {OperatorId}: {Detail}", operatorUserId, ex.InnerException?.Message ?? ex.Message);
            return Result<OrderDetailDto>.Failure($"Failed to create order: {ex.InnerException?.Message ?? ex.Message}");
        }
    }

    public async Task<Result<PaginatedResponse<OrderDto>>> GetUserOrdersAsync(Guid userId, int page, int pageSize)
    {
        var orders = await _orderRepo.GetUserOrdersAsync(userId, page, pageSize);
        var totalCount = await _orderRepo.GetUserOrderCountAsync(userId);

        var response = new PaginatedResponse<OrderDto>
        {
            Items = orders.Select(o => _mapper.Map<OrderDto>(o)).ToList(),
            TotalCount = totalCount,
            Page = page,
            PageSize = pageSize
        };

        return Result<PaginatedResponse<OrderDto>>.Success(response);
    }

    public async Task<Result<OrderDetailDto>> GetOrderDetailAsync(Guid orderId, Guid userId)
    {
        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        if (order == null) return Result<OrderDetailDto>.NotFound("Order not found");
        if (order.UserId != userId) return Result<OrderDetailDto>.Forbidden("Access denied");
        return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(order));
    }

    public async Task<Result<OrderDetailDto>> UpdateOrderStatusAsync(Guid orderId, string status)
    {
        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        if (order == null) return Result<OrderDetailDto>.NotFound("Order not found");

        if (!Enum.TryParse<OrderStatus>(status, true, out var newStatus))
            return Result<OrderDetailDto>.Failure("Invalid status");

        if (!IsValidStatusTransition(order.Status, newStatus))
            return Result<OrderDetailDto>.Failure($"Cannot transition from {order.Status} to {newStatus}");

        // Admin status changes go through the same garment gates as the
        // facility and rider paths, so this endpoint can't skip them.
        var garmentBlock = newStatus switch
        {
            OrderStatus.InProcess => await _garments.IntakeBlockAsync(order),
            OrderStatus.ReadyForDelivery
                => await _garments.ReadyBlockAsync(order) ?? await _garments.PackBlockAsync(order),
            OrderStatus.OutForDelivery or OrderStatus.Delivered
                => await _garments.ReadyBlockAsync(order),
            _ => null,
        };
        if (garmentBlock != null) return Result<OrderDetailDto>.Failure(garmentBlock);

        order.Status = newStatus;
        var now = DateTime.UtcNow;
        switch (newStatus)
        {
            case OrderStatus.PickedUp: order.PickedUpAt = now; break;
            case OrderStatus.PickupInProgress: order.PickupCompletedAt = now; break;
            case OrderStatus.InProcess: order.FacilityReceivedAt = now; order.ProcessingStartedAt = now; break;
            case OrderStatus.ReadyForDelivery: order.ReadyAt = now; break;
            case OrderStatus.OutForDelivery: order.OutForDeliveryAt = now; break;
        }

        if (newStatus == OrderStatus.Delivered)
        {
            order.DeliveredAt = now;
        }
        // Test orders earn no coins.
        if (newStatus == OrderStatus.Delivered && !order.IsTest)
        {
            // Award coins based on DB-configured rate (admin-editable).
            var earnPricing = await LoadPricingAsync();
            var coinEarnPct = earnPricing.CoinEarnPercent / 100m;
            var earnCoinsPerRupee = earnPricing.CoinsPerRupee;
            // Care levels: Premium / Premium Express earn more (admin-set
            // multiplier per level). Orders without a level earn 1×, as before.
            var coinsEarned = CareLevelPricing.CoinsEarned(order.TotalAmount, earnPricing.CoinEarnPercent,
                earnCoinsPerRupee, OrderCoinMultiplier(order));
            if (coinsEarned > 0)
            {
                order.CoinsEarned = coinsEarned;
                var user = await _userRepo.GetByIdAsync(order.UserId);
                if (user != null)
                {
                    user.CoinBalance += coinsEarned;
                    _userRepo.Update(user);
                    await _coinsRepo.AddAsync(new CoinsLedger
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

        // Ops/admin cancel gives back everything, same as a customer cancel.
        if (newStatus == OrderStatus.Cancelled)
            await ReleaseOrderBenefitsAsync(order);

        _orderRepo.Update(order);
        await _orderRepo.SaveChangesAsync();

        // Delivery rewards (scratch card, golden-hour coins, passport). Never
        // fails the status change — each side-effect is caught inside.
        if (newStatus == OrderStatus.Delivered)
            await _rewards.OnOrderDeliveredAsync(order.Id);

        if (newStatus == OrderStatus.ReadyForDelivery)
        {
            // Ready: tell the customer when we're delivering, or ask them to pick a time.
            var deliverySlot = order.DeliverySlotId is Guid dsId ? await _slotRepo.GetByIdAsync(dsId) : null;
            var (readyTitle, readyBody) = DeliverySlots.DeliverySlotService.ReadyMessage(order, deliverySlot, now);
            await _safeNotify(order.UserId, readyTitle, readyBody, order.Id);
        }
        else
            await _safeNotify(order.UserId, "Order Update",
                $"Your order {order.OrderNumber} status: {order.Status}", order.Id);
        await _safeFirestore(order.Id, order.Status.ToString());

        // When an order becomes Confirmed it is available for pickup but not yet
        // assigned to a rider. Push a NewJobAvailable event so any connected
        // rider/operator dashboard refreshes immediately instead of waiting on
        // its 20s poll. Fire-and-forget — a hub failure must never fail the write.
        if (newStatus == OrderStatus.Confirmed)
        {
            var confirmedAddr = await _context.Set<Address>().FindAsync(order.AddressId);
            var lines = await _context.Set<OrderItem>()
                .Where(i => i.OrderId == order.Id)
                .Select(i => new { i.CareLevelCode, i.ServiceName, i.Quantity }).ToListAsync();
            var confirmedAddress = confirmedAddr == null
                ? null
                : string.Join(", ", new[] { confirmedAddr.FullLine1, confirmedAddr.City }
                    .Where(s => !string.IsNullOrWhiteSpace(s)));
            await NotifyNewJobAvailableAsync(order.Id, order.OrderNumber, false,
                await JobAreaAsync(confirmedAddr), confirmedAddress, lines.Sum(l => l.Quantity),
                OrderCareKind.Compute(order.IsExpressDelivery, order.CareLevelCode, lines.Select(l => l.CareLevelCode)),
                await JobAlertDetailsAsync(order, order.IsUrgent,
                    lines.Select(l => ((string?)l.ServiceName, l.Quantity))));
        }

        return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(order));
    }

    public async Task<Result<OrderDetailDto>> UpdateOrderItemsAsync(Guid orderId, List<OrderItemRequest> items, string? careLevel = null)
    {
        if (items == null || items.Count == 0)
            return Result<OrderDetailDto>.Failure("At least one item is required.");

        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        if (order == null) return Result<OrderDetailDto>.NotFound("Order not found");

        // Items are locked once the rider has handed off to the facility —
        // protects against late edits clobbering an order mid-processing.
        var locked = order.Status switch
        {
            OrderStatus.Cancelled => true,
            OrderStatus.Delivered => true,
            OrderStatus.OutForDelivery => true,
            OrderStatus.ReadyForDelivery => true,
            OrderStatus.InProcess => true,
            _ => false,
        };
        if (locked)
            return Result<OrderDetailDto>.Failure(
                $"Items cannot be changed once the order is {order.Status}.");

        // Billing lines are replaced below (new ids). Once garment tags exist
        // they must be voided first, so no tagged garment loses its line.
        var tagBlock = await _garments.ItemsEditBlockAsync(order.Id);
        if (tagBlock != null) return Result<OrderDetailDto>.Failure(tagBlock);
        // The bill is changing: any earlier garment count check is stale.
        order.GarmentCountCheckedAt = null;
        order.GarmentCountCheckedBy = null;

        // Recalculate items + subtotal from the current catalog. Mirrors the
        // same logic CreateOrderAsync uses so price math stays one place.
        var newItems = new List<OrderItem>();
        decimal subTotal = 0;
        var careLevels = new CareLevelResolver(_context);
        // Level for lines sent without one: the level switched to at the door,
        // else the one the customer booked. Old rider builds send no level, so
        // the customer's booked level still applies.
        var fallbackLevel = CareLevelCodes.Normalize(careLevel) ?? order.CareLevelCode;
        foreach (var itemReq in items)
        {
            var service = await _serviceRepo.GetByIdAsync(itemReq.ServiceId);
            if (service == null)
                return Result<OrderDetailDto>.Failure($"Service {itemReq.ServiceId} not found");

            GarmentType? garmentType = null;
            if (itemReq.GarmentTypeId.HasValue)
            {
                garmentType = await _garmentTypeRepo.GetByIdAsync(itemReq.GarmentTypeId.Value);
                if (garmentType == null)
                    return Result<OrderDetailDto>.Failure($"Garment type {itemReq.GarmentTypeId} not found");
            }

            var quote = await careLevels.QuoteAsync(service, garmentType,
                itemReq.CareLevel, itemReq.ServiceTreatmentId, fallbackLevel);
            var line = BuildLine(service, garmentType, itemReq.Quantity, quote);
            line.OrderId = order.Id;
            subTotal += line.Subtotal;
            newItems.Add(line);
        }

        // Order level after the count (may have been switched at the door).
        var previousLevel = order.CareLevelCode;
        var newLevel = await ResolveOrderCareLevelAsync(careLevel, newItems, order, careLevels);
        order.CareLevelCode = newLevel?.Code;
        order.CareLevelName = newLevel?.Name;
        order.CareTurnaroundHours = newLevel?.TurnaroundHours;
        order.CareCoinMultiplier = newLevel?.CoinMultiplier;
        if (IsExpressLevel(newLevel, newItems)) order.IsExpressDelivery = true;
        else if (previousLevel == CareLevelCodes.Express) order.IsExpressDelivery = false;

        // Recompute downstream totals from the finalized items.
        var pricing = await LoadPricingAsync();
        var expressChargePct = pricing.ExpressChargePercent / 100m;

        // Global minimum-order floor (service charge) applies before discounts,
        // exactly as at booking. Items are guaranteed non-empty here.
        if (subTotal < pricing.MinOrderValue)
            subTotal = pricing.MinOrderValue;

        var newExpress = order.IsExpressDelivery
            ? CareLevelPricing.ExpressChargeBase(subTotal, CareLevelSubtotal(newItems)) * expressChargePct
            : 0m;

        decimal couponDiscount;
        decimal studentDiscount;
        decimal adminDiscount;
        decimal coinDiscount;
        decimal totalAmount;
        // Set when a deferred coupon/promo can't clear its minimum on the
        // finalized bill — surfaced to the customer in the realtime push.
        string? couponNotAppliedMessage = null;

        if (order.IsAwaitingCount)
        {
            // FIRST finalize of a skip-count order. Every discount was deferred
            // at booking (coins/coupon recorded as intent, student/admin/express
            // left at zero), so compute them FRESH against the finalized bill.
            // This branch runs exactly once — IsAwaitingCount flips false below —
            // so coins can't be double-deducted nor a coupon double-applied.
            var coinsPerRupee = pricing.CoinsPerRupee;
            var maxCoinPct = pricing.MaxCoinRedemptionPercent / 100m;
            var studentPct = pricing.StudentDiscountPercent / 100m;

            var user = await _userRepo.GetByIdAsync(order.UserId);

            // COINS — redeem the requested amount, capped at the user's LIVE
            // balance and the max-redemption % of the bill. Guarded on
            // CoinsRedeemed == 0 so a re-entry can never redeem twice.
            coinDiscount = 0m;
            if (user != null && order.CoinsRequested > 0 && order.CoinsRedeemed == 0)
            {
                var maxCoins = (int)(subTotal * maxCoinPct * coinsPerRupee);
                var coinsToRedeem = Math.Min(order.CoinsRequested, Math.Min(user.CoinBalance, maxCoins));
                if (coinsToRedeem > 0)
                {
                    coinDiscount = (decimal)coinsToRedeem / coinsPerRupee;
                    user.CoinBalance -= coinsToRedeem;
                    _userRepo.Update(user);
                    order.CoinsRedeemed = coinsToRedeem;
                    await _coinsRepo.AddAsync(new CoinsLedger
                    {
                        Id = Guid.NewGuid(),
                        UserId = order.UserId,
                        OrderId = order.Id,
                        Amount = -coinsToRedeem,
                        Type = CoinsType.Redeemed,
                        Description = $"Redeemed for order {order.OrderNumber}"
                    });
                }
            }

            // STUDENT — one offer per order: a code held on the order replaces
            // it; if that code is released below (minimum not met), the student
            // discount comes back.
            var studentFull = (user?.IsStudentVerified ?? false) ? subTotal * studentPct : 0m;
            var holdsCode = order.CouponId.HasValue || order.PromoCodeId.HasValue;
            studentDiscount = holdsCode ? 0m : studentFull;

            // ADMIN per-user custom discount — deferred from booking, applied and
            // consumed (UsageCount++) exactly once here.
            adminDiscount = 0m;
            var userDiscount = await _context.Set<UserDiscount>()
                .Where(d => d.UserId == order.UserId && d.IsActive
                        && (d.ExpiresAt == null || d.ExpiresAt > DateTime.UtcNow)
                        && (d.UsageLimit == null || d.UsageCount < d.UsageLimit))
                .FirstOrDefaultAsync();
            if (userDiscount != null)
            {
                adminDiscount = userDiscount.Type == Domain.Enums.DiscountType.Percentage
                    ? Math.Round((subTotal - coinDiscount - studentDiscount) * userDiscount.Value / 100, 2)
                    : Math.Min(userDiscount.Value, subTotal - coinDiscount - studentDiscount);
                if (adminDiscount < 0) adminDiscount = 0;
                userDiscount.UsageCount++;
                order.UserDiscountId = userDiscount.Id;
            }

            // COUPON / PROMO — apply against the finalized bill, enforcing the
            // MinOrderAmount that was skipped at booking. Release the reservation
            // (per-user coupon or campaign promo) if the minimum isn't met so the
            // code can be reused.
            var afterOther = subTotal - coinDiscount - studentDiscount - adminDiscount;
            couponDiscount = 0m;

            if (order.CouponId.HasValue)
            {
                var coupon = await _context.Coupons.FindAsync(order.CouponId.Value);
                if (coupon != null)
                {
                    if (subTotal >= coupon.MinOrderAmount)
                    {
                        couponDiscount = ComputeRewardDiscount(coupon.Type, coupon.Value, null, afterOther);
                    }
                    else
                    {
                        couponNotAppliedMessage =
                            $"Coupon {coupon.Code} needs a ₹{coupon.MinOrderAmount:0} order — not applied.";
                        coupon.IsUsed = false;
                        coupon.UsedOnOrderId = null;
                        order.CouponId = null;
                    }
                }
            }
            else
            {
                // Campaign promo reserved at booking as a pending PromoRedemption
                // (DiscountAmount == 0). Finalize it to the real discount, or
                // release it (delete row + decrement TimesRedeemed) if under min.
                var pending = await _context.PromoRedemptions
                    .FirstOrDefaultAsync(r => r.OrderId == order.Id && r.DiscountAmount == 0);
                if (pending != null)
                {
                    var promo = await _context.PromoCodes.FindAsync(pending.PromoCodeId);
                    if (promo != null)
                    {
                        if (subTotal >= promo.MinOrderAmount)
                        {
                            var raw = ComputeRewardDiscount(promo.Type, promo.Value, promo.MaxDiscountAmount, afterOther);
                            couponDiscount = raw;
                            pending.DiscountAmount = raw;
                        }
                        else
                        {
                            couponNotAppliedMessage =
                                $"Coupon {promo.Code} needs a ₹{promo.MinOrderAmount:0} order — not applied.";
                            _context.PromoRedemptions.Remove(pending);
                            if (promo.TimesRedeemed > 0) promo.TimesRedeemed--;
                        }
                    }
                }
            }

            if (holdsCode && couponNotAppliedMessage != null)
                studentDiscount = studentFull;

            order.CoinDiscount = coinDiscount;
            order.StudentDiscount = studentDiscount;
            order.AdminDiscount = adminDiscount;
            order.CouponDiscount = couponDiscount;

            totalAmount = subTotal + newExpress
                - coinDiscount - studentDiscount - adminDiscount - couponDiscount;
            if (totalAmount < 0) totalAmount = 0;
        }
        else
        {
            // Existing add-items order being re-counted: discounts were already
            // computed at creation. PRESERVE the recorded amounts and only CAP
            // them at the new bill so we never recompute-and-double. Reduce in
            // order Coupon → Student → Admin → Coins; coins go last because a
            // coin cut is refunded back to the user's balance below.
            var chargeable = subTotal + newExpress;
            couponDiscount = order.CouponDiscount;
            studentDiscount = order.StudentDiscount;
            adminDiscount = order.AdminDiscount;
            coinDiscount = order.CoinDiscount;
            // The student discount is a percentage of the bill, not a fixed sum:
            // follow the new count (fewer items must not keep the old rupee
            // amount, more items earn more). Only orders that got it at booking.
            if (studentDiscount > 0 && !order.CouponId.HasValue && !order.PromoCodeId.HasValue)
                studentDiscount = subTotal * pricing.StudentDiscountPercent / 100m;
            var excess = couponDiscount + studentDiscount + adminDiscount + coinDiscount - chargeable;
            if (excess > 0)
            {
                _logger.LogWarning(
                    "Order {OrderNumber} item edit: discounts exceed new bill ₹{Chargeable} by ₹{Excess} — capping",
                    order.OrderNumber, chargeable, excess);

                var cut = Math.Min(couponDiscount, excess);
                couponDiscount -= cut; excess -= cut;

                cut = Math.Min(studentDiscount, excess);
                studentDiscount -= cut; excess -= cut;

                cut = Math.Min(adminDiscount, excess);
                adminDiscount -= cut; excess -= cut;

                var coinCut = Math.Min(coinDiscount, excess);
                coinDiscount -= coinCut; excess -= coinCut;

                // Coins that no longer fit the bill go back to the user's balance
                // with a ledger entry — same mechanics as the cancel refund — and
                // CoinsRedeemed shrinks so a later cancel can't double-refund.
                if (coinCut > 0)
                {
                    var coinsToRefund = Math.Min(order.CoinsRedeemed, (int)Math.Round(coinCut * pricing.CoinsPerRupee));
                    if (coinsToRefund > 0)
                    {
                        order.CoinsRedeemed -= coinsToRefund;
                        var user = await _userRepo.GetByIdAsync(order.UserId);
                        if (user != null)
                        {
                            user.CoinBalance += coinsToRefund;
                            _userRepo.Update(user);
                            await _coinsRepo.AddAsync(new CoinsLedger
                            {
                                Id = Guid.NewGuid(),
                                UserId = order.UserId,
                                OrderId = order.Id,
                                Amount = coinsToRefund,
                                Type = CoinsType.Refunded,
                                Description = $"Refund for reduced items on order {order.OrderNumber}"
                            });
                        }
                    }
                }

                order.CouponDiscount = couponDiscount;
                order.AdminDiscount = adminDiscount;
                order.CoinDiscount = coinDiscount;
            }
            order.StudentDiscount = studentDiscount;

            totalAmount = chargeable
                - coinDiscount
                - studentDiscount
                - adminDiscount
                - couponDiscount;
            if (totalAmount < 0) totalAmount = 0;
        }

        // Replace items atomically.
        var existing = await _context.Set<OrderItem>().Where(i => i.OrderId == order.Id).ToListAsync();
        _context.Set<OrderItem>().RemoveRange(existing);
        await _context.Set<OrderItem>().AddRangeAsync(newItems);

        order.SubTotal = subTotal;
        order.ExpressCharge = newExpress;
        // Rewards wallet goes LAST against the finalized bill. Only the delta
        // vs what the order already holds hits the ledger, so a re-count is
        // idempotent. Sets order.TotalAmount.
        await _wallet.ApplyToOrderAsync(order, totalAmount);
        totalAmount = order.TotalAmount;
        order.IsAwaitingCount = false;
        order.UpdatedAt = DateTime.UtcNow;
        _orderRepo.Update(order);

        await _context.SaveChangesAsync();
        _logger.LogInformation(
            "Order {OrderNumber} items updated: {Count} items, total ₹{Total}",
            order.OrderNumber, newItems.Count, totalAmount);

        // Re-fetch with all relations so the broadcast payload + return DTO
        // include service/garment names and timestamps.
        var refreshed = await _orderRepo.GetOrderWithDetailsAsync(order.Id);
        var dto = _mapper.Map<OrderDetailDto>(refreshed ?? order);

        try
        {
            await _pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                subTotal,
                totalAmount,
                itemCount = newItems.Sum(i => i.Quantity),
                isAwaitingCount = false,
                couponMessage = couponNotAppliedMessage
            });
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Realtime push failed for order {OrderId}", order.Id);
        }

        return Result<OrderDetailDto>.Success(dto);
    }

    // ── Care level helpers ──────────────────────────────────────────────────
    private static OrderItem BuildLine(Domain.Entities.Service service, GarmentType? garment, int quantity, LineQuote q) => new()
    {
        Id = Guid.NewGuid(),
        ServiceId = service.Id,
        GarmentTypeId = garment?.Id,
        ServiceName = service.Name,
        GarmentTypeName = garment?.Name,
        ServiceTreatmentId = q.TreatmentId,
        TreatmentName = q.TreatmentName,
        TreatmentMultiplier = q.TreatmentMultiplier,
        CareLevelCode = q.CareLevelCode,
        CoinMultiplier = q.CoinMultiplier,
        Quantity = quantity,
        PricePerPiece = q.PricePerPiece,
        Subtotal = q.PricePerPiece * quantity,
    };

    private static decimal CareLevelSubtotal(IEnumerable<OrderItem> items) =>
        items.Where(i => i.CareLevelCode != null).Sum(i => i.Subtotal);

    private static bool IsExpressLevel(ServiceTreatment? orderLevel, IEnumerable<OrderItem> items) =>
        orderLevel?.Code == CareLevelCodes.Express || items.Any(i => i.CareLevelCode == CareLevelCodes.Express);

    /// <summary>Coins multiplier for delivery: lines weighted by money, else the order level.</summary>
    public static decimal OrderCoinMultiplier(Order order) =>
        CareLevelPricing.OrderCoinMultiplier(
            (order.Items ?? new List<OrderItem>()).Select(i => (i.Subtotal, i.CoinMultiplier)),
            order.CareCoinMultiplier);

    /// <summary>
    /// The care level that describes the whole order.
    ///  • No lines (rider counts): the level asked for, else the one already on the order.
    ///  • Lines with levels: the asked-for level when a line has it, else the level
    ///    covering most pieces.
    ///  • Lines without levels: the asked-for level, else the one on the order
    ///    (kept so a later recount still prices at the customer's level).
    /// </summary>
    private async Task<ServiceTreatment?> ResolveOrderCareLevelAsync(string? requested, List<OrderItem> items,
        Order? existing, CareLevelResolver resolver, Guid? preferredServiceId = null)
    {
        var asked = CareLevelCodes.Normalize(requested);
        var lineCodes = items.Where(i => i.CareLevelCode != null).Select(i => i.CareLevelCode!).Distinct().ToList();
        string? code;
        if (lineCodes.Count > 0)
        {
            code = asked != null && lineCodes.Contains(asked) ? asked : CareLevelResolver.DominantCode(null, items);
            var line = items.First(i => i.CareLevelCode == code);
            var level = line.ServiceTreatmentId is Guid lid
                ? await _context.ServiceTreatments.AsNoTracking().FirstOrDefaultAsync(t => t.Id == lid)
                : null;
            if (level != null) return level;
        }
        else
        {
            code = asked ?? existing?.CareLevelCode;
        }
        if (code == null) return null;
        if (asked == null && existing?.CareLevelCode == code && lineCodes.Count == 0)
        {
            // Keep the booked snapshot as it was.
            return new ServiceTreatment
            {
                Code = existing.CareLevelCode, Name = existing.CareLevelName ?? code,
                TurnaroundHours = existing.CareTurnaroundHours, CoinMultiplier = existing.CareCoinMultiplier ?? 1m,
            };
        }
        return await resolver.FindOrderLevelAsync(code, preferredServiceId);
    }

    // Pricing/rewards rates, read from the DB AppConfig (admin-editable) so the
    // app and backend always use the same numbers. Falls back to sane defaults
    // when a key is missing.
    private readonly record struct PricingConfig(
        int CoinsPerRupee,
        decimal CoinEarnPercent,
        decimal MaxCoinRedemptionPercent,
        decimal StudentDiscountPercent,
        decimal ExpressChargePercent,
        // Global minimum order value (₹). When the item subtotal falls below
        // this, the subtotal is topped up to it as a minimum service charge
        // BEFORE discounts. 0 = no minimum. Admin-editable via AppConfig key
        // "min_order_value".
        decimal MinOrderValue,
        // Urgent / ASAP pickup. Enabled toggles the whole feature; fee is the
        // flat charge added for an urgent pickup (₹0 = free). Admin-editable via
        // "urgent_pickup_enabled" / "urgent_pickup_fee".
        bool UrgentPickupEnabled,
        decimal UrgentPickupFee);

    private async Task<PricingConfig> LoadPricingAsync()
    {
        var cfg = await _context.AppConfigs
            .Where(c => c.IsActive)
            .ToDictionaryAsync(c => c.Key, c => c.Value);

        decimal dec(string key, decimal fallback) =>
            cfg.TryGetValue(key, out var v)
            && decimal.TryParse(v, System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var d)
                ? d : fallback;
        int integer(string key, int fallback) =>
            cfg.TryGetValue(key, out var v) && int.TryParse(v, out var i) ? i : fallback;
        bool boolean(string key, bool fallback) =>
            cfg.TryGetValue(key, out var v) && bool.TryParse(v, out var b) ? b : fallback;

        return new PricingConfig(
            CoinsPerRupee: integer("coins_per_rupee", 10),
            CoinEarnPercent: dec("coin_earn_percent", 1),
            MaxCoinRedemptionPercent: dec("max_coin_redemption_percent", 10),
            StudentDiscountPercent: dec("student_discount_percent", 20),
            ExpressChargePercent: dec("express_charge_percent", 0),
            MinOrderValue: dec("min_order_value", 0),
            UrgentPickupEnabled: boolean("urgent_pickup_enabled", true),
            UrgentPickupFee: dec("urgent_pickup_fee", 0));
    }

    // Order abuse guard, read from the DB AppConfig (admin-editable). Caps how
    // many orders a user can have in flight and pauses new bookings after too
    // many recent cancellations. Allowlisted emails are exempt (for testing).
    private readonly record struct OrderGuardConfig(
        bool Enabled, int MaxActivePerUser, int CancelWindowDays, int CancelThreshold,
        HashSet<Guid> AllowlistUserIds);

    private async Task<OrderGuardConfig> LoadOrderGuardAsync()
    {
        var cfg = await _context.AppConfigs
            .Where(c => c.IsActive)
            .ToDictionaryAsync(c => c.Key, c => c.Value);

        int integer(string k, int d) =>
            cfg.TryGetValue(k, out var v) && int.TryParse(v, out var i) ? i : d;
        bool boolean(string k, bool d) =>
            cfg.TryGetValue(k, out var v) && bool.TryParse(v, out var b) ? b : d;
        string str(string k, string d) =>
            cfg.TryGetValue(k, out var v) && !string.IsNullOrWhiteSpace(v) ? v : d;

        var emails = str("order_guard_allowlist_emails", "harshal.rpatil5@gmail.com")
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(s => s.ToLowerInvariant())
            .ToList();
        var ids = emails.Count == 0
            ? new HashSet<Guid>()
            : (await _context.Users
                .Where(u => u.Email != null && emails.Contains(u.Email.ToLower()))
                .Select(u => u.Id)
                .ToListAsync()).ToHashSet();

        return new OrderGuardConfig(
            Enabled: boolean("order_guard_enabled", true),
            MaxActivePerUser: integer("order_max_active_per_user", 5),
            CancelWindowDays: integer("order_cancel_window_days", 30),
            CancelThreshold: integer("order_cancel_threshold", 5),
            AllowlistUserIds: ids);
    }

    // Shared coupon/promo discount math so CreateOrderAsync (charge now) and
    // UpdateOrderItemsAsync (charge at pickup finalize) compute identical
    // amounts. Percentage codes round to paise; flat codes never exceed the
    // base they're applied to; an optional cap (promo MaxDiscountAmount) is
    // honoured. Never returns a negative discount.
    private static decimal ComputeRewardDiscount(
        Domain.Enums.RewardType type, decimal value, decimal? maxDiscount, decimal baseAmount)
    {
        var raw = type == Domain.Enums.RewardType.PercentDiscount
            ? Math.Round(baseAmount * value / 100, 2)
            : Math.Min(value, baseAmount);
        if (maxDiscount.HasValue && raw > maxDiscount.Value)
            raw = maxDiscount.Value;
        return raw < 0 ? 0 : raw;
    }

    // Post-commit side effects that must never throw into the request pipeline,
    // and must be awaited (the notification service shares the scoped DbContext).
    private async Task _safeNotify(Guid userId, string title, string body, Guid orderId)
    {
        try
        {
            await _notificationService.SendNotificationAsync(
                userId, title, body, NotificationType.OrderUpdate, orderId);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Notification failed for order {OrderId}", orderId);
        }
    }

    private async Task _safeFirestore(Guid orderId, string status)
    {
        try
        {
            await _firestoreService.UpdateOrderStatusAsync(orderId, status, DateTime.UtcNow);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Firestore sync failed for order {OrderId}", orderId);
        }
    }

    public async Task<Result<OrderDetailDto>> RescheduleOrderAsync(
        Guid orderId, Guid userId, Guid? pickupSlotId, DateOnly? pickupDate)
    {
        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        if (order == null || order.UserId != userId)
            return Result<OrderDetailDto>.NotFound("Order not found");

        // Once the rider is at the door it's too late to silently move the
        // slot — mirror the cancel state machine and tell the customer to
        // sort it out with the rider instead.
        if (order.Status == OrderStatus.PickupInProgress)
            return Result<OrderDetailDto>.Failure(
                "Your rider has already arrived — please coordinate with them or cancel the order.");

        // Reschedule only before the bag has actually been picked up.
        var reschedulable = order.Status switch
        {
            OrderStatus.Pending => true,
            OrderStatus.Confirmed => true,
            OrderStatus.RiderAssigned => true,
            _ => false,
        };
        if (!reschedulable)
            return Result<OrderDetailDto>.Failure("This order can no longer be rescheduled.");

        if (!pickupSlotId.HasValue || !pickupDate.HasValue)
            return Result<OrderDetailDto>.Failure("Pickup slot and date are required.");

        var slot = await _slotRepo.GetByIdAsync(pickupSlotId.Value);
        if (slot == null) return Result<OrderDetailDto>.Failure("Pickup slot not found");
        if (!slot.IsActive) return Result<OrderDetailDto>.Failure("Pickup slot is not available");

        // Capacity check, excluding this order itself.
        var booked = await _orderRepo.Query().CountAsync(o =>
            o.PickupSlotId == slot.Id &&
            o.PickupDate == pickupDate.Value &&
            o.Status != OrderStatus.Cancelled &&
            o.Id != order.Id);
        if (booked >= slot.MaxOrders)
            return Result<OrderDetailDto>.Failure("Pickup slot is full for the selected date.");

        // Re-decide golden hour for the new slot/date server-side.
        var (goldenSlotId, goldenCoins) = await GetGoldenHourSlotAsync(pickupDate.Value);
        order.IsGoldenHour = goldenSlotId.HasValue && goldenSlotId == pickupSlotId;
        order.GoldenHourCoins = order.IsGoldenHour ? goldenCoins : 0;

        order.PickupSlotId = pickupSlotId;
        order.PickupDate = pickupDate;
        order.UpdatedAt = DateTime.UtcNow;

        // A rescheduled pickup invalidates any in-flight rider job for the old
        // slot. Cancel active pickup assignments (same mechanics as cancel —
        // Completed/Cancelled are historical and left alone) and drop the
        // order back to Pending so RiderService's auto-dispatch pool
        // re-offers it for the new date.
        var assignments = await _context.Set<OrderAssignment>()
            .Where(a => a.OrderId == order.Id
                        && a.Type == AssignmentType.Pickup
                        && a.Status != AssignmentStatus.Completed
                        && a.Status != AssignmentStatus.Cancelled)
            .ToListAsync();
        var standDownRiderId = assignments
            .FirstOrDefault(a => a.RiderId != Guid.Empty)?.RiderId;
        foreach (var a in assignments)
        {
            a.Status = AssignmentStatus.Cancelled;
            a.UpdatedAt = DateTime.UtcNow;
            _context.Set<OrderAssignment>().Update(a);
        }
        if (order.Status != OrderStatus.Pending)
            order.Status = OrderStatus.Pending;

        _orderRepo.Update(order);
        await _orderRepo.SaveChangesAsync();

        try
        {
            await _pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
            });
            // Tell the affected rider their job for the old slot is gone —
            // same role push cancel uses; their app refreshes on it.
            await _pusher.PushToRoleAsync("Rider", "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
                message = "Pickup rescheduled by the customer — this job has been removed.",
            });
        }
        catch { /* realtime push is best-effort */ }

        // Direct stand-down to the rider who held the old-slot pickup (M5).
        await NotifyRiderStandDownAsync(
            standDownRiderId,
            $"Order #{order.OrderNumber} pickup was rescheduled — please stand down.",
            order.Id,
            order.OrderNumber);

        var refreshed = await _orderRepo.GetOrderWithDetailsAsync(order.Id);
        return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(refreshed ?? order));
    }

    public async Task<Result<OrderDetailDto>> ChangeOrderAddressAsync(
        Guid orderId, Guid userId, Guid addressId)
    {
        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        if (order == null || order.UserId != userId)
            return Result<OrderDetailDto>.NotFound("Order not found");

        if (order.Status == OrderStatus.PickupInProgress)
            return Result<OrderDetailDto>.Failure(
                "Your rider is already on the way — please tell them the new address or cancel the order.");

        var editable = order.Status is OrderStatus.Pending
            or OrderStatus.Confirmed
            or OrderStatus.RiderAssigned;
        if (!editable)
            return Result<OrderDetailDto>.Failure(
                "The address can't be changed after pickup.");

        if (order.AddressId == addressId)
        {
            return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(order));
        }

        var address = await _context.Addresses.FirstOrDefaultAsync(
            a => a.Id == addressId && a.UserId == userId && !a.IsDeleted);
        if (address == null)
            return Result<OrderDetailDto>.Failure("Address not found");

        // Same geo-fence as booking.
        if (!string.IsNullOrEmpty(address.Pincode)
            && await _context.ServiceZones.AnyAsync()
            && !await _context.ServiceZones.AnyAsync(z => z.Pincode == address.Pincode && z.IsActive))
        {
            return Result<OrderDetailDto>.Failure(
                $"Sorry, we don't serve pincode {address.Pincode} yet. Please choose an address in our service area.");
        }

        order.AddressId = address.Id;
        order.UpdatedAt = DateTime.UtcNow;
        _orderRepo.Update(order);
        await _orderRepo.SaveChangesAsync();

        // The slot is unchanged, so an assigned rider keeps the job — they
        // just need the new address.
        var riderId = await _context.Set<OrderAssignment>()
            .Where(a => a.OrderId == order.Id
                        && a.Type == AssignmentType.Pickup
                        && a.Status != AssignmentStatus.Completed
                        && a.Status != AssignmentStatus.Cancelled
                        && a.RiderId != Guid.Empty)
            .Select(a => (Guid?)a.RiderId)
            .FirstOrDefaultAsync();

        try
        {
            await _pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
            });
            await _pusher.PushToRoleAsync("Rider", "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = order.Status.ToString(),
                message = "Pickup address changed by the customer.",
            });
        }
        catch { /* realtime push is best-effort */ }

        if (riderId is Guid rid)
        {
            try
            {
                var rider = await _context.Set<Rider>().FirstOrDefaultAsync(r => r.Id == rid);
                if (rider != null)
                {
                    var msg = $"Order #{order.OrderNumber}: pickup address changed to {address.FullLine1}, {address.Pincode}.";
                    await _pusher.PushToUserAsync(rider.UserId, "ReceiveNotification", new
                    {
                        title = "Pickup address changed",
                        body = msg,
                        type = "OrderUpdate",
                        orderId = order.Id,
                        orderNumber = order.OrderNumber,
                    });
                    await _notificationService.SendNotificationAsync(
                        rider.UserId, "Pickup address changed", msg,
                        Domain.Enums.NotificationType.OrderUpdate, order.Id);
                }
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Rider address-change notify failed for order {OrderId}", order.Id);
            }
        }

        var refreshed = await _orderRepo.GetOrderWithDetailsAsync(order.Id);
        return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(refreshed ?? order));
    }

    // Sends a targeted stand-down to the rider who was working an order that
    // just got cancelled/rescheduled: a ReceiveNotification SignalR event (the
    // ops app renders it as a banner) plus a persisted FCM if they have a
    // token. All best-effort — a push failure must never fail the caller.
    private async Task NotifyRiderStandDownAsync(
        Guid? riderId, string message, Guid orderId, string orderNumber)
    {
        if (riderId is not Guid rid) return;
        try
        {
            var rider = await _context.Set<Rider>()
                .FirstOrDefaultAsync(r => r.Id == rid);
            if (rider == null) return;

            try
            {
                await _pusher.PushToUserAsync(rider.UserId, "ReceiveNotification", new
                {
                    title = "Job removed",
                    body = message,
                    type = "OrderStandDown",
                    orderId,
                    orderNumber,
                });
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Rider stand-down push failed for order {OrderId}", orderId);
            }

            // Persisted + FCM (SendNotificationAsync only sends FCM if the
            // user has a token, and swallows its own errors).
            await _notificationService.SendNotificationAsync(
                rider.UserId, "Job removed", message,
                Domain.Enums.NotificationType.OrderUpdate, orderId);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Rider stand-down notify failed for order {OrderId}", orderId);
        }
    }

    private Task<string?> TestPhonesSettingAsync() =>
        _context.Set<AppConfig>().AsNoTracking()
            .Where(c => c.Key == OrderAlarmPolicy.TestPhonesKey && c.IsActive)
            .Select(c => c.Value).FirstOrDefaultAsync();

    // Broadcasts a NewJobAvailable event to the Rider role group so every
    // connected rider/operator dashboard refreshes its pickup pool immediately
    // when an order becomes available. Fire-and-forget: a hub failure must
    // never fail the order write that triggered it.
    private async Task NotifyNewJobAvailableAsync(
        Guid orderId, string orderNumber, bool isUrgent = false, string? area = null,
        string? address = null, int itemCount = 0, string careKind = OrderCareKind.Regular,
        JobAlertDetails? details = null)
    {
        // 1. SignalR — instant in-app refresh/alert for riders with the app open.
        //    Carries the order's effective alarm so the app stays quiet for a
        //    Silent / Off (or test) order while still refreshing its list.
        OrderAlarmInfo alarm;
        try { alarm = await new OrderAlarmResolver(_context).ForOrderAsync(orderId); }
        catch { alarm = OrderAlarmInfo.Normal; }
        try
        {
            await _pusher.PushToRoleAsync("Rider", "NewJobAvailable", new
            {
                orderId,
                isTest = alarm.IsTest,
                alarmMode = alarm.Effective,
                orderNumber,
                urgent = isUrgent,
                area,
                address,
                itemCount,
                careKind,
                customerFirstName = JobAlertText.FirstName(details?.CustomerFirstName),
                slotLabel = details?.SlotLabel ?? (isUrgent ? "As soon as possible" : null),
                serviceSummary = details?.ServiceSummary,
                amount = details?.Amount is > 0 ? JobAlertText.Rupees(details.Amount.Value) : null,
            });
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NewJobAvailable push failed for order {OrderId}", orderId);
        }

        // 2. FCM — high-priority push so a CLOSED/backgrounded ops app still
        //    lights up (SignalR alone only reaches open apps). Best-effort.
        await _notificationService.NotifyRidersOfNewJobAsync(
            orderId, orderNumber, isUrgent, area, address, itemCount, careKind, details);
    }

    /// Who / when / what for the ops alarm: customer first name, pickup slot
    /// ("Today 2–4 PM"), services and amount. Best-effort: null on any error.
    private async Task<JobAlertDetails?> JobAlertDetailsAsync(
        Order order, bool isUrgent, IEnumerable<(string? Name, int Qty)> lines)
    {
        try
        {
            var name = await _context.Set<User>().AsNoTracking()
                .Where(u => u.Id == order.UserId).Select(u => u.Name).FirstOrDefaultAsync();
            var slot = order.PickupSlotId == null
                ? null
                : await _context.Set<PickupSlot>().AsNoTracking()
                    .FirstOrDefaultAsync(sl => sl.Id == order.PickupSlotId);
            var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, IstZone));
            return new JobAlertDetails(
                CustomerFirstName: JobAlertText.FirstName(name),
                SlotLabel: JobAlertText.SlotLabel(order.PickupDate, slot?.StartTime, slot?.EndTime, today, isUrgent),
                ServiceSummary: JobAlertText.ServiceSummary(lines),
                Amount: order.TotalAmount > 0 ? order.TotalAmount : null);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Job alert details failed for order {OrderId}", order.Id);
            return null;
        }
    }

    /// Locality for a new-job alert (OrderArea rules, zone matched by pincode).
    private async Task<string?> JobAreaAsync(Address? address)
    {
        if (address == null) return null;
        try
        {
            var pin = address.Pincode?.Trim() ?? "";
            var zones = pin.Length == 0
                ? new List<ServiceZone>()
                : await _context.ServiceZones.AsNoTracking().Where(z => z.Pincode == pin).ToListAsync();
            return OrderArea.For(address, OrderArea.ZoneFor(zones, pin));
        }
        catch
        {
            return OrderArea.For(address, null);
        }
    }

    private static PaymentMethod? ParsePaymentMethod(string? raw) =>
        raw?.Trim().ToLowerInvariant() switch
        {
            "cash" => PaymentMethod.Cash,
            "upi" => PaymentMethod.Upi,
            "razorpay" or "online" or "card" => PaymentMethod.Razorpay,
            _ => null,
        };

    /// Gives back what a cancelled order took: redeemed coins, wallet money,
    /// the personal coupon, the campaign promo use and the admin discount use.
    /// Safe to call once per cancel from either the customer or ops path; the
    /// coins refund is skipped if one was already written for this order.
    private async Task ReleaseOrderBenefitsAsync(Order order)
    {
        if (order.CoinsRedeemed > 0)
        {
            var alreadyRefunded = await _context.Set<CoinsLedger>().AnyAsync(l =>
                l.OrderId == order.Id && l.Type == CoinsType.Refunded);
            var user = alreadyRefunded ? null : await _userRepo.GetByIdAsync(order.UserId);
            if (user != null)
            {
                user.CoinBalance += order.CoinsRedeemed;
                _userRepo.Update(user);
                await _coinsRepo.AddAsync(new CoinsLedger
                {
                    Id = Guid.NewGuid(),
                    UserId = order.UserId,
                    OrderId = order.Id,
                    Amount = order.CoinsRedeemed,
                    Type = CoinsType.Refunded,
                    Description = $"Refund for cancelled order {order.OrderNumber}"
                });
            }
        }

        await _wallet.RefundOrderAsync(order);

        if (order.CouponId.HasValue)
        {
            var coupon = await _context.Coupons.FindAsync(order.CouponId.Value);
            if (coupon != null && coupon.IsUsed && coupon.ExpiresAt > DateTime.UtcNow)
            {
                coupon.IsUsed = false;
                coupon.UsedOnOrderId = null;
            }
        }

        // Removing the redemption restores the per-user limit; the order keeps
        // PromoCodeId / AppliedPromoCode as history.
        var redemption = await _context.PromoRedemptions
            .FirstOrDefaultAsync(r => r.OrderId == order.Id);
        if (redemption != null)
        {
            _context.PromoRedemptions.Remove(redemption);
            var promo = await _context.PromoCodes.FindAsync(redemption.PromoCodeId);
            if (promo != null && promo.TimesRedeemed > 0)
                promo.TimesRedeemed--;
        }

        if (order.UserDiscountId.HasValue && order.AdminDiscount > 0)
        {
            var discount = await _context.Set<UserDiscount>().FindAsync(order.UserDiscountId.Value);
            if (discount != null && discount.UsageCount > 0) discount.UsageCount--;
        }
    }

    public async Task ReleaseBenefitsBeforeDeleteAsync(Guid orderId)
    {
        var order = await _context.Orders.FirstOrDefaultAsync(o => o.Id == orderId);
        if (order == null || order.Status is OrderStatus.Cancelled or OrderStatus.Delivered) return;
        await ReleaseOrderBenefitsAsync(order);
        await _context.SaveChangesAsync();
    }

    public async Task<Result<OrderDetailDto>> CancelOrderAsync(Guid orderId, Guid userId, string? reason)
    {
        var order = await _orderRepo.GetOrderWithDetailsAsync(orderId);
        // Mask non-existent + foreign orders the same way so we don't leak
        // existence by ID.
        if (order == null || order.UserId != userId)
            return Result<OrderDetailDto>.NotFound("Order not found");

        // Customer self-cancel is allowed only BEFORE a rider is assigned.
        // Once a rider is dispatched, cancellation is blocked and the
        // customer must phone us — enforced here so the client UI can't
        // bypass it.
        var cancellable = order.Status switch
        {
            OrderStatus.Pending => true,
            OrderStatus.Confirmed => true,
            _ => false,
        };
        if (!cancellable)
            return Result<OrderDetailDto>.Failure(
                $"This order can no longer be cancelled here. Please call us.");

        order.Status = OrderStatus.Cancelled;
        order.UpdatedAt = DateTime.UtcNow;
        // Stash the reason in the existing FacilityNotes field so we don't
        // need a schema change for v1. Promote to a dedicated column once
        // we want to slice cancellations by reason in analytics.
        if (!string.IsNullOrWhiteSpace(reason))
        {
            var existing = string.IsNullOrEmpty(order.FacilityNotes) ? "" : order.FacilityNotes + " | ";
            order.FacilityNotes = $"{existing}cancel reason: {reason.Trim()}";
        }
        _orderRepo.Update(order);

        // Cancel any active assignments so the rider's job list refreshes
        // and the slot capacity is released. Completed/cancelled assignments
        // are left alone — they're historical.
        var assignments = await _context.Set<OrderAssignment>()
            .Where(a => a.OrderId == order.Id
                        && a.Status != AssignmentStatus.Completed
                        && a.Status != AssignmentStatus.Cancelled)
            .ToListAsync();
        // Capture the rider who was actively working this order so we can send
        // them a direct stand-down message after the cancel commits (M5).
        var standDownRiderId = assignments
            .FirstOrDefault(a => a.RiderId != Guid.Empty)?.RiderId;
        foreach (var a in assignments)
        {
            a.Status = AssignmentStatus.Cancelled;
            a.UpdatedAt = DateTime.UtcNow;
            _context.Set<OrderAssignment>().Update(a);
        }

        // Coins, wallet, coupon / promo code and admin discount go back.
        await ReleaseOrderBenefitsAsync(order);

        await _context.SaveChangesAsync();
        _logger.LogInformation(
            "Order {OrderNumber} cancelled by user {UserId} (reason: {Reason})",
            order.OrderNumber, userId, reason ?? "<none>");

        // Notify rider via SignalR (group push); customer's own app will
        // refresh on the SignalR OrderUpdated event too.
        try
        {
            await _pusher.PushToUserAsync(order.UserId, "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = "Cancelled",
            });
            await _pusher.PushToRoleAsync("Rider", "OrderUpdated", new
            {
                orderId = order.Id,
                orderNumber = order.OrderNumber,
                status = "Cancelled",
            });
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Realtime push failed for cancel {OrderId}", order.Id);
        }

        // Direct stand-down to the assigned rider (M5). The role-group push
        // above only refreshes lists; the ops app renders a human-readable
        // banner from ReceiveNotification, and an FCM reaches them if the app
        // is backgrounded. All fire-and-forget — must not fail the cancel.
        await NotifyRiderStandDownAsync(
            standDownRiderId,
            $"Order #{order.OrderNumber} was cancelled — please stand down.",
            order.Id,
            order.OrderNumber);

        var refreshed = await _orderRepo.GetOrderWithDetailsAsync(order.Id);
        return Result<OrderDetailDto>.Success(_mapper.Map<OrderDetailDto>(refreshed ?? order));
    }

    public async Task<Result<OrderDetailDto>> RepeatOrderAsync(Guid userId, RepeatOrderRequest request)
    {
        var original = await _orderRepo.GetOrderWithDetailsAsync(request.OriginalOrderId);
        // Return NotFound (not Forbidden) on a mismatch so we don't leak
        // the existence of other users' orders by ID.
        if (original == null || original.UserId != userId)
            return Result<OrderDetailDto>.NotFound("Original order not found");

        // Lines keep their care level (lines without one stay at the plain price).
        var items = original.Items.Select(i => new OrderItemRequest(i.ServiceId, i.GarmentTypeId, i.Quantity,
            CareLevel: i.CareLevelCode)).ToList();
        var repeatExpress = original.IsExpressDelivery && original.CareLevelCode != CareLevelCodes.Express;
        var createReq = new CreateOrderRequest(request.AddressId, request.PickupSlotId, request.PickupDate, items, repeatExpress, original.SpecialInstructions, 0, InstallationId: request.InstallationId,
            CareLevel: original.Items.Count == 0 ? original.CareLevelCode : null);
        return await CreateOrderAsync(userId, createReq);
    }

    public async Task<Result<bool>> SubmitRatingAsync(Guid userId, Guid orderId, int rating, string? comment)
    {
        if (rating < 1 || rating > 5)
            return Result<bool>.Failure("Rating must be between 1 and 5");

        var order = await _orderRepo.GetByIdAsync(orderId);
        if (order == null || order.UserId != userId)
            return Result<bool>.NotFound("Order not found");

        // Only rateable once the order has actually been delivered.
        if (order.Status != OrderStatus.Delivered)
            return Result<bool>.Failure("You can only rate an order after it's delivered.");

        order.Rating = rating;
        order.RatingComment = string.IsNullOrWhiteSpace(comment) ? null : comment.Trim();
        order.RatedAt = DateTime.UtcNow;
        order.UpdatedAt = DateTime.UtcNow;
        _orderRepo.Update(order);
        await _orderRepo.SaveChangesAsync();

        return Result<bool>.Success(true);
    }

    public async Task<Result<List<SlotDto>>> GetAvailableSlotsAsync(DateOnly date)
    {
        var slots = await LoadAvailableSlotsAsync(date);
        var (goldenId, goldenCoins) = await PickGoldenHourAsync(date, slots);

        var dtos = slots
            .Select(x => new SlotDto(x.Slot.Id, date, x.Slot.StartTime, x.Slot.EndTime, x.Available,
                IsGoldenHour: goldenId == x.Slot.Id,
                GoldenHourCoins: goldenId == x.Slot.Id ? goldenCoins : 0))
            .ToList();

        return Result<List<SlotDto>>.Success(dtos);
    }

    // Active slot templates with remaining capacity (> 0) for a date, in the
    // display order the customer sees.
    private async Task<List<(PickupSlot Slot, int Available)>> LoadAvailableSlotsAsync(DateOnly date)
    {
        // Pull every active template, then count existing bookings for this
        // exact date to compute remaining capacity per template.
        var templates = await _slotRepo.Query()
            .Where(s => s.IsActive)
            .OrderBy(s => s.SortOrder)
            .ThenBy(s => s.StartTime)
            .ToListAsync();

        var bookedCounts = await _orderRepo.Query()
            .Where(o => o.PickupDate == date && o.PickupSlotId != null && o.Status != OrderStatus.Cancelled)
            .GroupBy(o => o.PickupSlotId!.Value)
            .Select(g => new { SlotId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.SlotId, x => x.Count);

        return templates
            .Select(s =>
            {
                var booked = bookedCounts.TryGetValue(s.Id, out var c) ? c : 0;
                return (Slot: s, Available: Math.Max(0, s.MaxOrders - booked));
            })
            .Where(x => x.Available > 0)
            .ToList();
    }

    // Golden hour: one slot per date earns bonus coins on delivery, nudging
    // customers towards the emptiest window. Needs at least 2 listed slots.
    // Among slots that haven't started yet (IST, for today) pick the one with
    // the most remaining capacity; ties go to the later start time.
    private async Task<(Guid? SlotId, int Coins)> GetGoldenHourSlotAsync(DateOnly date)
        => await PickGoldenHourAsync(date, await LoadAvailableSlotsAsync(date));

    private async Task<(Guid? SlotId, int Coins)> PickGoldenHourAsync(
        DateOnly date, List<(PickupSlot Slot, int Available)> slots)
    {
        if (slots.Count < 2) return (null, 0);

        var cfg = await _context.AppConfigs
            .Where(c => c.IsActive && (c.Key == "golden_hour_enabled" || c.Key == "golden_hour_coins"))
            .ToDictionaryAsync(c => c.Key, c => c.Value);
        var enabled = !cfg.TryGetValue("golden_hour_enabled", out var en) || !bool.TryParse(en, out var b) || b;
        var coins = cfg.TryGetValue("golden_hour_coins", out var gc) && int.TryParse(gc, out var n) ? n : 20;
        if (!enabled || coins <= 0) return (null, 0);

        var nowIst = TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, IstZone);
        var todayIst = DateOnly.FromDateTime(nowIst);
        if (date < todayIst) return (null, 0);
        var nowTime = TimeOnly.FromDateTime(nowIst);

        var golden = slots
            .Where(x => date > todayIst || x.Slot.StartTime > nowTime)
            .OrderByDescending(x => x.Available)
            .ThenByDescending(x => x.Slot.StartTime)
            .Select(x => (Guid?)x.Slot.Id)
            .FirstOrDefault();

        return golden.HasValue ? (golden, coins) : (null, 0);
    }

    private static readonly TimeZoneInfo IstZone = ResolveIst();

    private static TimeZoneInfo ResolveIst()
    {
        try { return TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata"); }
        catch
        {
            try { return TimeZoneInfo.FindSystemTimeZoneById("India Standard Time"); }
            catch { return TimeZoneInfo.CreateCustomTimeZone("IST", TimeSpan.FromMinutes(330), "IST", "IST"); }
        }
    }

    private static readonly Dictionary<OrderStatus, OrderStatus[]> ValidTransitions = new()
    {
        [OrderStatus.Pending] = [OrderStatus.Confirmed, OrderStatus.RiderAssigned, OrderStatus.Cancelled],
        [OrderStatus.Confirmed] = [OrderStatus.RiderAssigned, OrderStatus.Cancelled],
        [OrderStatus.RiderAssigned] = [OrderStatus.PickupInProgress, OrderStatus.Cancelled],
        [OrderStatus.PickupInProgress] = [OrderStatus.PickedUp],
        [OrderStatus.PickedUp] = [OrderStatus.InProcess],
        [OrderStatus.InProcess] = [OrderStatus.ReadyForDelivery],
        [OrderStatus.ReadyForDelivery] = [OrderStatus.OutForDelivery],
        [OrderStatus.OutForDelivery] = [OrderStatus.Delivered],
        [OrderStatus.Delivered] = [],
        [OrderStatus.Cancelled] = []
    };

    private static bool IsValidStatusTransition(OrderStatus current, OrderStatus next)
        => ValidTransitions.TryGetValue(current, out var allowed) && allowed.Contains(next);

    private static string HashOtp(string otp)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(otp));
        return Convert.ToHexString(hash).ToLowerInvariant();
    }
}
