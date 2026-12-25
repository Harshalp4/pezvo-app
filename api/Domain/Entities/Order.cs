namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class Order
{
    public Guid Id { get; set; }
    public string OrderNumber { get; set; } = string.Empty;
    public Guid UserId { get; set; }
    public Guid? LeadId { get; set; }
    public string? CampaignUtm { get; set; }
    public string? LeadSource { get; set; }
    public Guid? AttributionOperatorId { get; set; }
    public Guid AddressId { get; set; }
    public Guid? PickupSlotId { get; set; }
    // The actual day the customer booked the pickup template for. Slots
    // are date-less templates, so this column carries the date.
    public DateOnly? PickupDate { get; set; }
    // When the customer wants the clean clothes back. Same date-less slot
    // templates as pickup; the date lives here. Null = not chosen yet.
    public DateOnly? DeliveryDate { get; set; }
    public Guid? DeliverySlotId { get; set; }
    // Set once the "we received your garments" push went out (once per order).
    public DateTime? GarmentsReceivedNotifiedAt { get; set; }
    public OrderStatus Status { get; set; } = OrderStatus.Pending;
    public decimal SubTotal { get; set; }
    public decimal CoinDiscount { get; set; }
    public decimal StudentDiscount { get; set; }
    public decimal ExpressCharge { get; set; }
    public decimal TotalAmount { get; set; }
    public string? PickupOtpHash { get; set; }
    // Short-lived operational OTP displayed only inside the customer app
    // while the rider is at the doorstep. Cleared after pickup confirmation.
    public string? PickupOtp { get; set; }
    public string? DeliveryOtpHash { get; set; }
    // Plaintext delivery OTP. Only populated while the order is
    // OutForDelivery so the customer app can show it to the rider at the
    // door. Cleared on successful confirm-delivery.
    public string? DeliveryOtp { get; set; }
    public PaymentStatus PaymentStatus { get; set; } = PaymentStatus.Pending;
    // How the customer paid (Cash/Upi/Razorpay). Set by the rider's manual
    // collect-payment step while Razorpay isn't live. Null = not yet recorded.
    public PaymentMethod? PaymentMethod { get; set; }
    // When the payment was marked collected.
    public DateTime? PaidAt { get; set; }
    public string? RazorpayOrderId { get; set; }
    public string? RazorpayPaymentId { get; set; }
    public List<string> PickupPhotoUrls { get; set; } = new();
    public List<string> DeliveryPhotoUrls { get; set; } = new();
    public string? PickupPhotosBlobFolder { get; set; }
    public DateTime? PhotosUploadedAt { get; set; }
    public int PickupPhotoCount { get; set; }
    public bool IsExpressDelivery { get; set; }
    // Customer requested an ASAP / "pickup now" instead of a scheduled slot.
    // Urgent orders are broadcast loudly to every rider + operator and flagged
    // for the telecaller. No slot is required when this is true.
    public bool IsUrgent { get; set; }
    // Extra fee charged for an urgent pickup (admin-configurable; ₹0 by default
    // so it's free until switched on). Stored on the order for an audit trail.
    public decimal UrgentFee { get; set; }
    public string? SpecialInstructions { get; set; }
    // How the order was created: "app" (customer self-booked) or "walkin"
    // (operator created it at the counter for a walk-in drop-off).
    public string Source { get; set; } = "app";

    /// <summary>
    /// Old bill / order reference supplied when the order was imported from
    /// pre-app records (Source = "import"). Unique per reference so a re-run of
    /// the same file never creates duplicates.
    /// </summary>
    public string? ImportRef { get; set; }

    /// <summary>Import batch this order arrived in (null for live orders).</summary>
    public Guid? ImportBatchId { get; set; }
    // For walk-in orders, how the cleaned items go back: "collection" (customer
    // picks up from the shop) or "delivery" (delivered to an address). Null for
    // normal app orders (which always deliver).
    public string? ReturnMethod { get; set; }
    public string? FacilityNotes { get; set; }

    // ── Care & Service Terms consent (audit trail) ───────────────────────────
    // The version of the terms the customer accepted when placing this order,
    // and when — recorded per order so the consent is provable later.
    public string? AcceptedTermsVersion { get; set; }
    public DateTime? TermsAcceptedAt { get; set; }

    // ── Pickup reminder scheduler state (driven by PickupReminderWorker) ──────
    // Stage of pre-slot reminders already sent: 0=none, 1=T-30, 2=T-15, 3=T-5.
    public int PickupReminderStage { get; set; }
    // When the last reminder (pre-slot or overdue round) was pushed — gates the
    // every-5-min overdue repeat.
    public DateTime? PickupLastReminderAt { get; set; }
    // How many overdue (past-slot) reminder rounds have fired.
    public int PickupOverdueCount { get; set; }
    // Set once the pickup was escalated to the telecaller/admin (past threshold).
    public DateTime? PickupEscalatedAt { get; set; }
    // Set once the worker auto-assigned an available rider because the slot
    // arrived with nobody assigned. Guards against re-assigning every tick.
    public DateTime? PickupAutoAssignedAt { get; set; }
    // Set once when operators/admins were alerted that nobody accepted this
    // new pickup in time (PickupNoAcceptWorker), so it never repeats.
    public DateTime? PickupNoAcceptAlertedAt { get; set; }

    // Sub-stage within OrderStatus.InProcess used by the operations app facility
    // dashboard. Allowed values: "AtFacility", "Washing", "Ironing", "Ready".
    // Null means the facility hasn't checked the order in yet.
    public string? FacilityStage { get; set; }
    // ── Garment tracking (pilot) ─────────────────────────────────────────────
    // True once tagged pieces were generated for this order. From then on
    // every path that moves the order to Ready / out for delivery must pass
    // the garment gate (GarmentService). Never switched back off, even if the
    // feature flag is turned off, so history and gates stay intact.
    public bool GarmentTrackingEnabled { get; set; }
    // When / who confirmed the received counts matched the bill.
    public DateTime? GarmentCountCheckedAt { get; set; }
    public Guid? GarmentCountCheckedBy { get; set; }
    public string? RiderPickupNotes { get; set; }
    // True when the order was created without garment items — the customer
    // chose "skip count" and the rider/facility will add the items at pickup.
    // Flipped to false on the first successful items update.
    public bool IsAwaitingCount { get; set; }
    // ── Care level (snapshot at booking / last count) ────────────────────────
    // The level chosen for the whole order. Required for rider-count orders
    // (no items yet): lines the rider adds for a service with care levels are
    // priced at this level. Null = no level chosen (older app builds): plain
    // item prices, standard turnaround, normal coins.
    public string? CareLevelCode { get; set; }
    public string? CareLevelName { get; set; }
    public int? CareTurnaroundHours { get; set; }
    public decimal? CareCoinMultiplier { get; set; }
    public int CoinsEarned { get; set; }
    public int CoinsRedeemed { get; set; }
    // Coins the customer asked to redeem AT BOOKING (intent). For add-items
    // orders this equals CoinsToRedeem and coins are redeemed immediately.
    // For skip-count orders there's no bill yet, so we record the intent here
    // and actually redeem (capped at balance + max-redemption %) when the rider
    // finalizes the count in UpdateOrderItemsAsync.
    public int CoinsRequested { get; set; }
    public decimal CouponDiscount { get; set; }
    public Guid? CouponId { get; set; }
    // Campaign promo code used (PromoCodes), kept on the order so a cancelled
    // order still says which code produced CouponDiscount.
    public Guid? PromoCodeId { get; set; }
    public string? AppliedPromoCode { get; set; }
    public decimal AdminDiscount { get; set; }
    public Guid? UserDiscountId { get; set; }
    // ── Rewards wallet ───────────────────────────────────────────────────────
    // Customer asked to pay from the rewards wallet. Applied LAST, after every
    // other discount, whenever the bill is (re)computed. WalletDiscount is what
    // this order currently holds from the wallet (already debited).
    public bool WalletRequested { get; set; }
    public decimal WalletDiscount { get; set; }
    // ── Golden hour ──────────────────────────────────────────────────────────
    // Decided server-side at booking / reschedule. Coins are awarded once on
    // delivery (GoldenHourAwarded guards against double credit).
    public bool IsGoldenHour { get; set; }
    public int GoldenHourCoins { get; set; }
    public bool GoldenHourAwarded { get; set; }
    // Golden-hour bonus in whole rupees (Pezvo Cash), decided at booking from
    // golden_hour_rupees. GoldenHourCoins is legacy (orders booked before
    // rewards moved to rupees).
    public decimal GoldenHourRupees { get; set; }
    // Pezvo Cash cashback credited on delivery (cashback_percent of TotalAmount,
    // rounded down to whole rupees). 0 = none.
    public decimal CashbackAmount { get; set; }
    public Guid? AssignedStoreId { get; set; }
    public DateTime? PickedUpAt { get; set; }
    public DateTime? PickupCompletedAt { get; set; }
    public DateTime? FacilityReceivedAt { get; set; }
    public DateTime? ProcessingStartedAt { get; set; }
    public DateTime? ReadyAt { get; set; }
    public DateTime? OutForDeliveryAt { get; set; }
    public DateTime? DeliveredAt { get; set; }
    // Customer satisfaction rating (1–5) submitted from the order detail
    // screen after delivery. Null = not yet rated.
    public int? Rating { get; set; }
    public string? RatingComment { get; set; }
    public DateTime? RatedAt { get; set; }
    // ── Alarm control + test orders ──────────────────────────────────────────
    // Per-order alarm for the ops app (Normal / Silent / Off). Normal follows
    // the usual rules; a test order then uses the test_order_alarm_mode setting.
    public OrderAlarmMode AlarmMode { get; set; } = OrderAlarmMode.Normal;
    // Test order: left out of revenue, reports, rewards and rider earnings.
    // Set at creation for test customers / test phone numbers, or by staff.
    public bool IsTest { get; set; }
    // Who last changed AlarmMode (display name), when, and why.
    public string? AlarmChangedBy { get; set; }
    public DateTime? AlarmChangedAt { get; set; }
    public string? AlarmReason { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
    public Address Address { get; set; } = null!;
    public PickupSlot? PickupSlot { get; set; }
    public PickupSlot? DeliverySlot { get; set; }
    public Coupon? Coupon { get; set; }
    public UserDiscount? UserDiscount { get; set; }
    public StoreLocation? AssignedStore { get; set; }
    public ICollection<OrderItem> Items { get; set; } = new List<OrderItem>();
    public ICollection<OrderAssignment> Assignments { get; set; } = new List<OrderAssignment>();
}
