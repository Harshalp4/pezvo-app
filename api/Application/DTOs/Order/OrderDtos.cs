namespace Pezvo.API.Application.DTOs.Order;

public record CreateOrderRequest(
    Guid AddressId,
    Guid? PickupSlotId,
    DateOnly? PickupDate,
    List<OrderItemRequest> Items,
    bool IsExpressDelivery,
    string? SpecialInstructions,
    int CoinsToRedeem,
    string? CouponCode = null,
    // Customer chose "As soon as possible" instead of a scheduled slot.
    bool IsUrgent = false,
    // Version of the Care & Service Terms the customer accepted at checkout.
    string? AcceptedTermsVersion = null,
    Guid? InstallationId = null,
    // Pay from the rewards wallet (applied last, after all other discounts).
    bool UseWallet = false,
    // "cash" | "upi" — how the customer plans to pay after the count.
    string? PaymentMethod = null,
    // Care level for the whole order ("regular" | "premium" | "express").
    // Required for rider-count orders (no items); lines without their own
    // level use it. Null (older app builds) = plain item prices as before.
    string? CareLevel = null,
    // Service the order-level care level belongs to (rider-count orders).
    // Optional: the first service offering the level is used when missing.
    Guid? CareServiceId = null,
    // Optional delivery time (newer app builds). Old builds don't send it.
    DateOnly? DeliveryDate = null,
    Guid? DeliverySlotId = null);

// CareLevel: "regular" | "premium" | "express" for services with care levels.
// Omitted (older app builds) = the plain item price exactly as before.
public record OrderItemRequest(Guid ServiceId, Guid? GarmentTypeId, int Quantity, Guid? ServiceTreatmentId = null,
    string? CareLevel = null);

// ── Admin / telecaller: book a pickup on behalf of a customer over the phone ──
public record AdminCreateOrderRequest(
    string CustomerName,
    string CustomerPhone,
    Guid? ServiceId,                 // chosen service (recorded for the rider on the rider-counts path)
    bool RiderCountsAtPickup,        // true → no items now; rider counts at pickup
    List<OrderItemRequest>? Items,   // used only when RiderCountsAtPickup = false
    Guid? PickupSlotId,              // null when IsUrgent
    DateOnly? PickupDate,
    bool IsUrgent,
    Guid? AddressId,                 // an existing saved address of the customer
    AdminOrderAddress? Address,      // OR a new address entered on the call
    string? SpecialInstructions,
    Guid? LeadId = null,
    string? CareLevel = null);

public record AdminOrderAddress(
    string AddressLine1, string? AddressLine2, string City, string Pincode,
    double? Lat = null, double? Lng = null);

// Walk-in / counter order created by an operator for a customer who dropped
// items at the shop (may have no app/account). Customer is resolved/created by
// phone. No coupons/coins. ReturnMethod: "collection" | "delivery".
public record CounterOrderRequest(
    string CustomerName,
    string CustomerPhone,
    List<OrderItemRequest> Items,
    string ReturnMethod,
    bool PaidNow,
    string? PaymentMethod = null,          // "cash" | "upi" when PaidNow
    CounterAddressDto? DeliveryAddress = null, // required when ReturnMethod = "delivery"
    string? SpecialInstructions = null,
    string? CareLevel = null);

public record CounterAddressDto(
    string AddressLine1,
    string? AddressLine2,
    string City,
    string Pincode);

public record OrderDto(
    Guid Id, string OrderNumber, string Status, string PaymentStatus,
    decimal TotalAmount, bool IsExpressDelivery,
    DateTime CreatedAt, string? PickupSlotDisplay,
    // Facility sub-stage ("AtFacility"/"Washing"/"Ironing"/"Ready") so the
    // customer history list can show a mini tracker per order without a
    // second detail fetch. Null when the order hasn't reached the facility.
    string? FacilityStage = null,
    // True when the customer chose "skip count" — bill is TBD until the
    // rider/facility adds items. The app shows a placeholder instead of ₹0.
    bool IsAwaitingCount = false,
    // True when the customer requested an ASAP / urgent pickup.
    bool IsUrgent = false,
    // Money breakdown so the orders list can show savings without a detail call.
    decimal CouponDiscount = 0,
    decimal CoinDiscount = 0,
    decimal WalletDiscount = 0,
    string? AppliedCouponCode = null,
    string? CareLevelCode = null,
    string? CareLevelName = null,
    // Chosen delivery day and "10:00 AM – 12:00 PM" (null = not chosen yet).
    DateOnly? DeliveryDate = null,
    string? DeliverySlotDisplay = null);

public record OrderDetailDto(
    Guid Id, string OrderNumber, string Status, string PaymentStatus,
    decimal SubTotal, decimal CoinDiscount, decimal StudentDiscount,
    decimal CouponDiscount, decimal AdminDiscount, decimal ExpressCharge, decimal TotalAmount,
    bool IsExpressDelivery, string? SpecialInstructions,
    int CoinsEarned, int CoinsRedeemed, string? AppliedCouponCode,
    List<string> PickupPhotoUrls,
    string? RazorpayOrderId,
    DateTime? PickedUpAt, DateTime? DeliveredAt,
    DateTime CreatedAt,
    Application.DTOs.User.AddressDto Address,
    SlotDto? PickupSlot,
    DateOnly? PickupDate,
    List<OrderItemDto> Items,
    List<AssignmentDto> Assignments,
    Store.FacilityInfoDto? FacilityInfo,
    // Facility sub-stage ("AtFacility" / "Washing" / "Ironing" / "Ready") and
    // the full set of stage timestamps. Exposed so the customer tracker can
    // show progression through processing / ready / out-for-delivery without
    // having to reconstruct them from the raw OrderStatus enum.
    string? FacilityStage = null,
    DateTime? FacilityReceivedAt = null,
    DateTime? ProcessingStartedAt = null,
    DateTime? ReadyAt = null,
    DateTime? OutForDeliveryAt = null,
    // 4-digit in-app pickup OTP, exposed only while the rider is at the
    // customer's doorstep.
    string? PickupOtp = null,
    // 4-digit plaintext delivery OTP. Populated only while the order is
    // OutForDelivery so the customer can show it to the rider at the door.
    // Null in every other state.
    string? DeliveryOtp = null,
    // True when the customer chose "skip count" — rider/facility will add
    // items at pickup and the bill will be calculated then.
    bool IsAwaitingCount = false,
    // True when the customer requested an ASAP / urgent pickup; the urgent fee
    // charged (₹0 when the feature is free).
    bool IsUrgent = false,
    decimal UrgentFee = 0,
    // Amount paid from the rewards wallet (already deducted from TotalAmount).
    decimal WalletDiscount = 0,
    // Golden-hour pickup (decided server-side). GoldenHourCoins is legacy
    // (orders booked before rewards moved to rupees); GoldenHourRupees is the
    // Pezvo Cash bonus paid on delivery.
    bool IsGoldenHour = false,
    int GoldenHourCoins = 0,
    // Legacy: coins asked for on a skip-count order. Always 0 for new orders.
    int CoinsRequested = 0,
    bool WalletRequested = false,
    string? AcceptedTermsVersion = null,
    string? PaymentMethod = null,
    string? Source = null,
    // Care level of the order (null = none chosen: plain prices, standard
    // turnaround) and its promised turnaround in hours.
    string? CareLevelCode = null,
    string? CareLevelName = null,
    int? CareTurnaroundHours = null,
    // ── Delivery time ──
    // Chosen delivery day + slot (Date = delivery day). Null = not chosen.
    DateOnly? DeliveryDate = null,
    SlotDto? DeliverySlot = null,
    // Customer may still pick / change it (until out for delivery).
    bool CanChangeDeliverySlot = false,
    // Earliest day the clothes can come back (null once it can't change).
    DateOnly? EarliestDeliveryDate = null,
    // When the clothes are promised ready (UTC); null before a pickup time exists.
    DateTime? PromisedBy = null,
    // ── Garments received at the shop ──
    DateTime? GarmentsReceivedAt = null,
    int? GarmentsReceivedCount = null,
    // Tagged garments with signed photos (empty until the shop tags them).
    List<CustomerGarmentDto>? Garments = null,
    // Admin only: per-order alarm + test flags. Null in the customer app.
    OrderAlarmDto? Alarm = null,
    // ── Pezvo Cash rewards ──
    decimal GoldenHourRupees = 0,
    // Cashback credited on delivery (0 until then, or when cashback is off).
    decimal CashbackAmount = 0);

/// <summary>Per-order alarm and test flags (admin order page, ops job detail).</summary>
public record OrderAlarmDto(
    string AlarmMode,          // Normal | Silent | Off (set on the order)
    bool IsTest,
    string EffectiveAlarm,     // ring | silent | off (what the phones do)
    string? ChangedBy,
    DateTime? ChangedAt,
    string? Reason,
    bool CustomerIsTest,
    bool PaidOnline,
    Guid CustomerId);

// One tagged garment as the customer sees it.
public record CustomerGarmentDto(
    Guid Id, string PieceCode, string Label, string? ComponentLabel, string? Colour,
    string? Description, string? CareNotes, string? ConditionNotes, string? CareLevelCode,
    List<string> PhotoUrls);

public record OrderItemDto(
    Guid Id, string ServiceName, string? GarmentTypeName,
    string? TreatmentName, decimal TreatmentMultiplier,
    int Quantity, decimal PricePerPiece, decimal Subtotal,
    string? CareLevelCode = null,
    // "Premium" and its short promise ("Hand finish · …", "Ready by 6 PM").
    string? CareLevelName = null,
    string? CarePromise = null);

// Date is contextual: in availability listings it's the queried date, in
// order details it's the booked pickup date. Templates themselves are
// date-less — see AdminSlotDto for the raw template view.
public record SlotDto(Guid Id, DateOnly? Date, TimeOnly StartTime, TimeOnly EndTime, int Available,
    // Golden hour: the one slot per day that earns bonus coins on delivery.
    bool IsGoldenHour = false, int GoldenHourCoins = 0,
    // Pezvo Cash bonus for a golden-hour pickup (GoldenHourCoins is legacy, 0).
    decimal GoldenHourRupees = 0);

public record AssignmentDto(Guid RiderId, string? RiderName, string Type, string Status, DateTime AssignedAt);

public record UpdateOrderStatusRequest(string Status);
// Body for PATCH /me/job/{id}/items (rider) and PATCH /facility/orders/{id}/items
// (facility staff). Replaces the order's items with the supplied list.
// CareLevel: level switched to at the door (applies to lines without their own
// level). Omitted = keep the level the customer booked.
public record UpdateOrderItemsRequest(List<OrderItemRequest> Items, string? CareLevel = null);
// Body for POST /api/orders/{id}/cancel — optional reason captured for
// analytics. Stored in FacilityNotes today; promote to a dedicated column
// when we want to slice by reason.
public record CancelOrderRequest(string? Reason);

public record RescheduleOrderRequest(Guid? PickupSlotId, DateOnly? PickupDate);
public record ChangeOrderAddressRequest(Guid AddressId);

public record RepeatOrderRequest(Guid OriginalOrderId, Guid AddressId, Guid? PickupSlotId, DateOnly? PickupDate, Guid? InstallationId = null);

public record OrderRatingRequest(int Rating, string? Comment);

// POST /api/orders/preview — the bill exactly as placing this order would
// compute it (same server code, rolled back). MinOrderTopUp > 0 when the items
// are below the minimum order value and SubTotal was raised to it; every
// discount, the wallet and TotalAmount are computed on the raised SubTotal.
public record OrderPreviewDto(
    decimal ItemsSubtotal,
    decimal MinOrderValue,
    decimal MinOrderTopUp,
    decimal SubTotal,
    decimal CoinDiscount,
    int CoinsRedeemed,
    decimal StudentDiscount,
    decimal AdminDiscount,
    decimal CouponDiscount,
    decimal ExpressCharge,
    decimal UrgentFee,
    decimal WalletDiscount,
    decimal TotalAmount,
    bool IsExpressDelivery,
    bool IsAwaitingCount,
    bool IsGoldenHour,
    int GoldenHourCoins,
    int CoinsToEarn,
    string? CareLevelCode,
    string? CareLevelName,
    int? CareTurnaroundHours,
    List<OrderPreviewLineDto> Lines,
    // Pezvo Cash: golden-hour bonus and the cashback this bill earns on
    // delivery (cashback_percent of TotalAmount × care multiplier, whole ₹).
    // CoinDiscount / CoinsRedeemed / GoldenHourCoins / CoinsToEarn are legacy (0).
    decimal GoldenHourRupees = 0,
    decimal CashbackToEarn = 0,
    decimal CashbackPercent = 0);

public record OrderPreviewLineDto(
    Guid ServiceId, Guid? GarmentTypeId, string ServiceName, string? GarmentTypeName,
    string? CareLevelCode, string? CareLevelName, int Quantity, decimal PricePerPiece, decimal Subtotal);
