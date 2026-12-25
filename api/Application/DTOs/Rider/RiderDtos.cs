namespace Pezvo.API.Application.DTOs.Rider;

public record RiderDto(
    Guid Id, Guid UserId, string? Name, string? Phone,
    string? VehicleNumber, bool IsActive, bool IsAvailable,
    double? CurrentLat, double? CurrentLng);

public record CreateRiderRequest(Guid UserId, string? VehicleNumber);

public record LocationUpdateRequest(double Lat, double Lng);

public record EarningsDto(decimal TodayEarnings, decimal WeekEarnings, decimal MonthEarnings, int TotalDeliveries);

// Shape consumed by the ops app rider Earnings tab (earnings_model.dart).
// Field names must match EarningsResponse.fromJson exactly or the client
// silently reads zeros.
public record RiderEarningsResponse(
    decimal TotalEarnings,
    int JobCount,
    int PickupCount,
    int DeliveryCount,
    List<DailyEarningDto> DailyBreakdown,
    List<RecentJobDto> RecentJobs);

public record DailyEarningDto(string Date, decimal Earnings, int JobCount);

public record RecentJobDto(
    string OrderId,
    string OrderNumber,
    string Type,
    decimal Amount,
    DateTime? CompletedAt,
    string? CustomerName);

public record RiderJobDto(
    Guid AssignmentId, Guid OrderId, string OrderNumber,
    string Type, string Status, string CustomerName, string CustomerPhone,
    string AddressLine1, string City, double Lat, double Lng,
    string? Area = null, string CareKind = "regular",
    int PremiumItemCount = 0, int TotalItemCount = 0);

// Rich shape consumed by the operations app (/api/riders/me/jobs).
//
// PickupJobs     = assignments the rider still needs to go and collect
//                  (Offered/Assigned/Accepted/InProgress — NOT yet in transit).
// ToDropJobs     = pickups the rider has already collected and is carrying
//                  back to the facility (InTransitToFacility).
// AtFacilityJobs = pickups the rider has already dropped off and the order
//                  is currently being processed at the facility (assignment
//                  Completed/ReceivedAtFacility, order not yet Delivered).
//                  Read-only visibility tab so the rider can track their
//                  in-flight pickups.
// DeliveryJobs   = active delivery assignments.
//
// The split is authoritative on the server so the dashboard tabs are a
// direct render of API lists — no client-side status filtering.
public record RiderJobsResponseDto(
    List<RiderAssignmentDto> PickupJobs,
    List<RiderAssignmentDto> ToDropJobs,
    List<RiderAssignmentDto> AtFacilityJobs,
    List<RiderAssignmentDto> DeliveryJobs,
    int CompletedToday,
    int PendingCount);

public record RiderAssignmentDto(
    Guid Id,
    string Type,
    string Status,
    DateTime? AssignedAt,
    DateTime? RiderArrivedAt,
    DateTime? CompletedAt,
    RiderAssignmentOrderDto Order,
    RiderAssignmentCustomerDto Customer,
    RiderAssignmentAddressDto Address,
    DateTime? OfferExpiresAt = null,
    int? SecondsRemaining = null,
    decimal? PayoutAmount = null);

public record RiderAssignmentOrderDto(
    Guid Id,
    string OrderNumber,
    string Status,
    int GarmentCount,
    string? ServiceSummary,
    string? SpecialInstructions,
    bool HasShoeItems,
    bool IsExpressDelivery,
    bool IsUrgent,
    string? PickupSlotDisplay,
    List<string>? PickupPhotoUrls = null,
    // Facility sub-stage ("AtFacility"/"Washing"/"Ironing"/"Ready") so the
    // rider history tracker can show the real facility progress rather than
    // collapsing everything after PickedUp into "InProcess".
    string? FacilityStage = null,
    DateTime? FacilityReceivedAt = null,
    DateTime? ProcessingStartedAt = null,
    DateTime? ReadyAt = null,
    DateTime? OutForDeliveryAt = null,
    DateTime? DeliveredAt = null,
    // True when the customer skipped items at booking and the rider is
    // expected to count + submit items at pickup. Drives the "Add items"
    // mode in the rider app.
    bool IsAwaitingCount = false,
    List<RiderAssignmentItemDto>? Items = null,
    // Bill + payment state so the rider can collect cash/UPI at the door
    // while Razorpay isn't live. PaymentStatus/PaymentMethod are enum names
    // ("Pending"/"Captured", "Cash"/"Upi"); PaymentMethod is null until paid.
    decimal TotalAmount = 0,
    string PaymentStatus = "Pending",
    string? PaymentMethod = null,
    // Wallet money already applied to this bill. TotalAmount already excludes
    // it, so TotalAmount is what the rider collects; the app shows this as
    // "Paid from Pezvo Wallet".
    decimal WalletDiscount = 0,
    // Golden-hour pickup: the customer earns GoldenHourRupees (Pezvo Cash) on delivery.
    bool IsGoldenHour = false,
    int GoldenHourCoins = 0,
    // When the customer booked (UTC), and the pickup slot as plain local
    // values ("2026-12-07", "08:00", "10:00") so the ops app can sort by
    // newest booking or by pickup time and flag overdue pickups.
    DateTime? BookedAt = null,
    string? PickupDate = null,
    string? PickupStart = null,
    string? PickupEnd = null,
    // Care level of the order ("regular" | "premium" | "express"; null = none
    // chosen) for the REGULAR / PREMIUM / EXPRESS tag, and its turnaround.
    string? CareLevelCode = null,
    string? CareLevelName = null,
    int? CareTurnaroundHours = null,
    // Ops list tags (OrderListTags): locality for the AREA filter, the whole
    // order's care kind ("regular" | "premium" | "express") for card styling
    // and sorting, and "N of M premium" piece counts.
    string? Area = null,
    string CareKind = "regular",
    int PremiumItemCount = 0,
    int TotalItemCount = 0,
    // Delivery time the customer / staff chose, plain local values like the
    // pickup ones ("2026-12-22", "10:00", "12:00"); null = not chosen.
    string? DeliveryDate = null,
    string? DeliveryStart = null,
    string? DeliveryEnd = null,
    // Test order (TEST chip) and the order's own alarm ("Normal" | "Silent" |
    // "Off") with who changed it, when and why.
    bool IsTest = false,
    string AlarmMode = "Normal",
    string? AlarmChangedBy = null,
    DateTime? AlarmChangedAt = null,
    string? AlarmReason = null,
    // Golden-hour bonus in Pezvo Cash (GoldenHourCoins is legacy, 0 for new orders).
    decimal GoldenHourRupees = 0);

// Body for POST /me/job/{id}/collect-payment — rider records how the
// customer paid (manual, pre-Razorpay). Method is "Cash" or "Upi".
public record CollectPaymentRequest(string Method);

public record RiderAssignmentItemDto(
    Guid ServiceId,
    Guid? GarmentTypeId,
    Guid? ServiceTreatmentId,
    string ServiceName,
    string? GarmentTypeName,
    string? TreatmentName,
    int Quantity,
    decimal PricePerPiece,
    string? CareLevelCode = null);

public record RiderAssignmentCustomerDto(
    string Name,
    string MaskedPhone,
    string? Phone = null);

public record RiderAssignmentAddressDto(
    string? Label,
    string AddressLine1,
    string? AddressLine2,
    string? City,
    string? Pincode,
    double? Latitude,
    double? Longitude);
