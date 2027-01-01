import 'dart:convert';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart'
    show CareLevelPrompt;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/domain/models/order_item_model.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';

// ─── Persistence keys ─────────────────────────────────────────────────────────

const _kSelectedServices = 'order_draft_services';
const _kGarmentCounts = 'order_draft_garment_counts';
const _kCareLevels = 'order_draft_care_levels';
const _kViewMode = 'garment_view_mode';

// ─── View mode enum ───────────────────────────────────────────────────────────

enum GarmentViewMode { list, grid, compact }

// ─── State ───────────────────────────────────────────────────────────────────

class CreateOrderFlowState {
  final List<ServiceModel> selectedServices;
  // Key: "{serviceId}_{garmentTypeId}" → quantity
  final Map<String, int> garmentCounts;
  final SlotModel? selectedSlot;
  final AddressModel? selectedAddress;
  final bool isExpressDelivery;
  // Customer chose "As soon as possible" instead of a scheduled slot. When true
  // no slot is required — the order is placed for immediate pickup.
  final bool isUrgent;
  // Spend Pezvo Cash on this order's bill (on by default).
  final bool useWallet;
  final String? specialInstructions;
  final String? paymentMethod; // 'online' | 'cash'
  final GarmentViewMode viewMode;

  /// Coupon / promo code the customer entered at checkout (validated server-side).
  final String? couponCode;

  /// One offer per order. A verified student keeps the student discount
  /// unless they pick the coupon in the order summary; only then is
  /// [couponCode] sent (see [CreateOrderFlowNotifier.buildRequest]). Goes back
  /// to false whenever the code changes.
  final bool couponOverStudent;

  // ─── Treatment selections ──────────────────────────────────────────────
  // Key: "{serviceId}_{garmentTypeId}" → treatmentId
  final Map<String, String> treatmentSelections;

  // ─── Care levels ───────────────────────────────────────────────────────
  // Key: serviceId → care level code ("regular" / "premium" / "express").
  // One level per service: every line of that service uses it. Services
  // without an entry use their default level (isDefault, from the API).
  // For a booking without items the levelled service's entry is the level
  // for the whole pickup.
  final Map<String, String> careLevels;

  // The customer has seen and confirmed the ironing level in this booking
  // (tapped a level, or confirmed it in the care level sheet). Until then
  // Confirm pickup opens the sheet first. In memory only: every new booking
  // asks again.
  final bool careLevelConfirmed;

  // "Not sending ironing": no level for this booking, and no sheet.
  final bool ironingDeclined;

  // The customer answered the ironing modal itself in this booking (confirmed
  // a level there). With care_level_prompt = always the modal shows until
  // this is true, even when a level was tapped on Home or the service page.
  final bool careLevelAsked;

  // Level of the order being repeated ("Same as last time: Premium").
  final String? lastTimeCareLevel;

  // ─── Delivery time (optional) ──────────────────────────────────────────
  // The delivery window sent with the order, and the GET /api/slots/delivery
  // query it was picked for. Only sent while that query still matches the
  // booking (see [deliveryChoiceFor]). [deliveryPicked]: the customer chose
  // it themselves (else it's the "Earliest available" suggestion).
  final DeliveryChoice? deliveryChoice;
  final DeliveryOptionsQuery? deliveryChoiceQuery;
  final bool deliveryPicked;

  const CreateOrderFlowState({
    this.selectedServices = const [],
    this.garmentCounts = const {},
    this.selectedSlot,
    this.selectedAddress,
    this.isExpressDelivery = false,
    this.isUrgent = false,
    this.useWallet = true,
    this.specialInstructions,
    this.paymentMethod = 'online',
    this.viewMode = GarmentViewMode.list,
    this.couponCode,
    this.couponOverStudent = false,
    this.treatmentSelections = const {},
    this.careLevels = const {},
    this.careLevelConfirmed = false,
    this.ironingDeclined = false,
    this.careLevelAsked = false,
    this.lastTimeCareLevel,
    this.deliveryChoice,
    this.deliveryChoiceQuery,
    this.deliveryPicked = false,
  });

  CreateOrderFlowState copyWith({
    List<ServiceModel>? selectedServices,
    Map<String, int>? garmentCounts,
    SlotModel? selectedSlot,
    AddressModel? selectedAddress,
    bool? isExpressDelivery,
    bool? isUrgent,
    bool? useWallet,
    String? specialInstructions,
    String? paymentMethod,
    GarmentViewMode? viewMode,
    String? couponCode,
    bool clearCoupon = false,
    bool? couponOverStudent,
    Map<String, String>? treatmentSelections,
    Map<String, String>? careLevels,
    bool? careLevelConfirmed,
    bool? ironingDeclined,
    bool? careLevelAsked,
    String? lastTimeCareLevel,
    bool clearSlot = false,
    bool clearAddress = false,
    DeliveryChoice? deliveryChoice,
    DeliveryOptionsQuery? deliveryChoiceQuery,
    bool? deliveryPicked,
    bool clearDelivery = false,
  }) {
    return CreateOrderFlowState(
      selectedServices: selectedServices ?? this.selectedServices,
      garmentCounts: garmentCounts ?? this.garmentCounts,
      selectedSlot: clearSlot ? null : (selectedSlot ?? this.selectedSlot),
      selectedAddress:
          clearAddress ? null : (selectedAddress ?? this.selectedAddress),
      isExpressDelivery: isExpressDelivery ?? this.isExpressDelivery,
      isUrgent: isUrgent ?? this.isUrgent,
      useWallet: useWallet ?? this.useWallet,
      specialInstructions: specialInstructions ?? this.specialInstructions,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      viewMode: viewMode ?? this.viewMode,
      couponCode: clearCoupon ? null : (couponCode ?? this.couponCode),
      couponOverStudent: couponOverStudent ?? this.couponOverStudent,
      treatmentSelections: treatmentSelections ?? this.treatmentSelections,
      careLevels: careLevels ?? this.careLevels,
      careLevelConfirmed: careLevelConfirmed ?? this.careLevelConfirmed,
      ironingDeclined: ironingDeclined ?? this.ironingDeclined,
      careLevelAsked: careLevelAsked ?? this.careLevelAsked,
      lastTimeCareLevel: lastTimeCareLevel ?? this.lastTimeCareLevel,
      deliveryChoice:
          clearDelivery ? null : (deliveryChoice ?? this.deliveryChoice),
      deliveryChoiceQuery:
          clearDelivery
              ? null
              : (deliveryChoiceQuery ?? this.deliveryChoiceQuery),
      deliveryPicked:
          clearDelivery ? false : (deliveryPicked ?? this.deliveryPicked),
    );
  }

  /// GET /api/slots/delivery inputs for this booking, or null until a
  /// pickup time is chosen. [careService] is the service whose level covers
  /// a booking without items; [standardHours] is the turnaround of lines
  /// without their own hours; [today] is used for urgent (ASAP) pickups.
  DeliveryOptionsQuery? deliveryQuery({
    ServiceModel? careService,
    int standardHours = 48,
    DateTime? today,
  }) {
    final String pickupDate;
    String? slotId;
    if (isUrgent) {
      final t = today ?? DateTime.now();
      pickupDate =
          '${t.year.toString().padLeft(4, '0')}-'
          '${t.month.toString().padLeft(2, '0')}-'
          '${t.day.toString().padLeft(2, '0')}';
    } else {
      final slot = selectedSlot;
      if (slot == null || slot.date.isEmpty) return null;
      pickupDate = slot.date;
      slotId = slot.id;
    }
    final ironing = ironingService(careService);
    final List<CareLevelModel> levels =
        isSkippingItems
            ? [
              if (ironing != null && careLevelFor(ironing) != null)
                careLevelFor(ironing)!,
            ]
            : [
              for (final s in careServicesInCart)
                if (careLevelFor(s) != null) careLevelFor(s)!,
            ];
    return DeliveryOptionsQuery(
      pickupDate: pickupDate,
      pickupSlotId: slotId,
      careLevel: deliveryCareLevelOf([
        for (final l in levels) (code: l.code, hours: l.turnaroundHours),
      ], standardHours: standardHours),
      express: effectiveExpress,
      urgent: isUrgent,
    );
  }

  /// The delivery window to send for [query]: the stored choice only when it
  /// was picked for exactly this booking (pickup time, level, express).
  DeliveryChoice? deliveryChoiceFor(DeliveryOptionsQuery? query) =>
      query != null && query == deliveryChoiceQuery ? deliveryChoice : null;

  // ─── Computed values ──────────────────────────────────────────────────────

  int get totalItemCount {
    return garmentCounts.values.fold(0, (sum, count) => sum + count);
  }

  /// Care level used for [service]'s lines: the chosen one, else the
  /// service's default. null for services without care levels.
  CareLevelModel? careLevelFor(ServiceModel service) =>
      service.careLevelOrDefault(careLevels[service.id]);

  /// Price of one [garment] of [service] at the service's chosen level (the
  /// plain price for services without care levels).
  double priceOf(ServiceModel service, GarmentTypeModel garment) =>
      service.priceAt(garment, careLevels[service.id]);

  /// Counted lines as (service, garment, quantity).
  Iterable<({ServiceModel service, GarmentTypeModel garment, int qty})>
  get _lines sync* {
    for (final service in selectedServices) {
      for (final garment in service.garmentTypes) {
        final count = garmentCounts['${service.id}_${garment.id}'] ?? 0;
        if (count > 0) yield (service: service, garment: garment, qty: count);
      }
    }
  }

  double get subtotal {
    double total = 0.0;
    for (final l in _lines) {
      total += priceOf(l.service, l.garment) * l.qty;
    }
    return total;
  }

  /// Items at their list prices (before price offers): the crossed total.
  double get listSubtotal {
    double total = 0.0;
    for (final l in _lines) {
      total += l.service.listPriceAt(l.garment, careLevels[l.service.id]) * l.qty;
    }
    return total;
  }

  /// What live price offers take off the items (already in [subtotal]).
  double get offerSavings {
    final s = listSubtotal - subtotal;
    return s > 0.004 ? s : 0;
  }

  /// Subtotal of lines WITHOUT a care level. The express surcharge applies
  /// only to these (a care level's speed is already in its price), same as
  /// the API.
  double get plainSubtotal {
    double total = 0.0;
    for (final l in _lines) {
      if (!l.service.hasCareLevels) {
        total += priceOf(l.service, l.garment) * l.qty;
      }
    }
    return total;
  }

  /// Subtotal of lines WITH a care level.
  double get careSubtotal => subtotal - plainSubtotal;

  /// True when a counted line is at the express care level (Premium
  /// Express): the order is express without the separate option.
  bool get hasExpressCareLine =>
      _lines.any((l) => careLevelFor(l.service)?.code == 'express');

  /// The bill's subtotal as the server computes it: an order with items is
  /// raised to the minimum order value (a booking without items is topped
  /// up after the rider's count instead).
  double billSubtotal({double minOrderValue = 0}) =>
      totalItemCount > 0 && subtotal < minOrderValue ? minOrderValue : subtotal;

  /// How much the minimum order value adds to an order with items.
  double minOrderTopUp({double minOrderValue = 0}) =>
      billSubtotal(minOrderValue: minOrderValue) - subtotal;

  /// True when the express surcharge applies: the express option (for lines
  /// without a care level) or an express care level line, same as the API.
  bool get chargesExpress => effectiveExpress || hasExpressCareLine;

  /// What the express % is charged on: the (raised) subtotal minus the care
  /// level lines, never below 0. Same as the API's ExpressChargeBase.
  double expressBase({double minOrderValue = 0}) {
    final base = billSubtotal(minOrderValue: minOrderValue) - careSubtotal;
    return base < 0 ? 0 : base;
  }

  /// True when at least one counted line has a care level.
  bool get hasCareLines => _lines.any((l) => l.service.hasCareLevels);

  /// True when there are counted lines and every one has a care level, so
  /// the separate express option doesn't apply.
  bool get allCareLines =>
      _lines.isNotEmpty && _lines.every((l) => l.service.hasCareLevels);

  /// Services in the basket that have counted lines and care levels.
  List<ServiceModel> get careServicesInCart => [
    for (final s in selectedServices)
      if (s.hasCareLevels &&
          s.garmentTypes.any(
            (g) => (garmentCounts['${s.id}_${g.id}'] ?? 0) > 0,
          ))
        s,
  ];

  /// The ironing (care level) service this booking's level applies to, or
  /// null when no level is needed: the customer said they're not sending
  /// ironing, the basket has no levelled lines, or a booking without items
  /// lists what's being sent and ironing isn't in it. [careService] is the
  /// service whose level covers bookings without items.
  ServiceModel? ironingService(ServiceModel? careService) {
    // Counted ironing lines always need their level (declining removes them).
    if (!isSkippingItems) return careServicesInCart.firstOrNull;
    if (ironingDeclined) return null;
    if (careService == null || !careService.hasCareLevels) return null;
    final sending = selectedServices;
    if (sending.isEmpty || sending.any((s) => s.id == careService.id)) {
      return careService;
    }
    return null;
  }

  /// Confirm pickup must first show the care level sheet (when the
  /// customer hasn't picked a level in this booking).
  bool needsCareLevelSheet(ServiceModel? careService) =>
      !careLevelConfirmed && ironingService(careService) != null;

  /// Whether to open the ironing modal now, per the admin setting
  /// care_level_prompt: [CareLevelPrompt.always] until the modal itself was
  /// answered in this booking; [CareLevelPrompt.ifNotChosen] only when no
  /// level was picked yet (Home, service page or the modal);
  /// [CareLevelPrompt.off] never (the pre-selected level is booked and the
  /// ironing row still lets the customer change it).
  bool shouldAskCareLevel(ServiceModel? careService, CareLevelPrompt prompt) {
    if (ironingService(careService) == null) return false;
    switch (prompt) {
      case CareLevelPrompt.always:
        return !careLevelAsked;
      case CareLevelPrompt.ifNotChosen:
        return !careLevelConfirmed;
      case CareLevelPrompt.off:
        return false;
    }
  }

  /// Turnaround of the basket's care levels (the slowest one), or null when
  /// no counted line has a level with its own hours.
  int? get careTurnaroundHours {
    int? hours;
    for (final s in careServicesInCart) {
      final h = careLevelFor(s)?.turnaroundHours;
      if (h != null && (hours == null || h > hours)) hours = h;
    }
    return hours;
  }

  /// Cashback multiplier for the basket (care levels, e.g. Premium 2× =
  /// double cashback): each line's level multiplier weighted by the line's
  /// money (lines without a level count as 1×). Same as the API.
  double get coinMultiplier {
    double weighted = 0, total = 0;
    for (final l in _lines) {
      final amount = priceOf(l.service, l.garment) * l.qty;
      weighted += amount * (careLevelFor(l.service)?.coinMultiplier ?? 1);
      total += amount;
    }
    return total <= 0 ? 1 : weighted / total;
  }

  /// Extra cost of moving [service]'s counted lines from their current level
  /// to [to] (e.g. Regular → Premium). 0 when nothing would change.
  double upgradeDifference(ServiceModel service, CareLevelModel to) {
    double diff = 0;
    for (final l in _lines) {
      if (l.service.id != service.id) continue;
      diff +=
          (service.priceAt(l.garment, to.code) -
              priceOf(l.service, l.garment)) *
          l.qty;
    }
    return diff;
  }

  /// The level worth suggesting for [service] ("Make it Premium"): its
  /// default level, when the chosen level is a cheaper one listed before it.
  CareLevelModel? upgradeTargetFor(ServiceModel service) {
    final target = service.defaultCareLevel;
    final current = careLevelFor(service);
    if (target == null || current == null || current.code == target.code) {
      return null;
    }
    if (current.sortOrder >= target.sortOrder &&
        current.priceMultiplier >= target.priceMultiplier) {
      return null;
    }
    return upgradeDifference(service, target) > 0 ? target : null;
  }

  /// Express as it is sent: the separate express option is off when every
  /// line has a care level (Premium Express carries its own speed).
  bool get effectiveExpress => isExpressDelivery && !allCareLines;

  /// Express charge in ₹ — pass AppConfigState.expressChargeFor(subtotal)
  /// (admin express_charge_percent). No made-up default.
  double expressChargeFor({double expressCharge = 0}) {
    return chargesExpress ? expressCharge : 0.0;
  }

  double get expressDeliveryCharge => expressChargeFor();

  /// Total using config values. Screens should prefer [totalFor].
  double totalFor({double expressCharge = 0, double minOrderValue = 0}) {
    return (billSubtotal(minOrderValue: minOrderValue) +
            expressChargeFor(expressCharge: expressCharge))
        .clamp(0.0, double.infinity);
  }

  double get totalAmount => totalFor();

  bool get isReadyToOrder {
    // Services AND items are both optional now — the rider tags both at
    // pickup. A booking needs an address plus EITHER a scheduled slot OR the
    // urgent (ASAP) choice — urgent orders have no slot.
    return (selectedSlot != null || isUrgent) && selectedAddress != null;
  }

  /// True when the customer chose to skip adding items upfront (and possibly
  /// services too). The order will be created with an empty items list and
  /// `IsAwaitingCount = true` on the server.
  bool get isSkippingItems => totalItemCount == 0;

  /// Item counting is OPTIONAL: the rider counts, confirms and adds any missing
  /// items at pickup (same as the zero-item "skip counting" path). So the
  /// customer can always proceed to slot selection regardless of how many items
  /// they entered — there is no upfront quantity minimum blocking checkout.
  bool get hasEnoughItems => true;

  List<OrderItemRequest> get orderItems {
    final items = <OrderItemRequest>[];
    for (final l in _lines) {
      final key = '${l.service.id}_${l.garment.id}';
      items.add(
        OrderItemRequest(
          serviceId: l.service.id,
          garmentTypeId: l.garment.id,
          quantity: l.qty,
          serviceTreatmentId: treatmentSelections[key],
          careLevel: careLevelFor(l.service)?.code,
        ),
      );
    }
    return items;
  }
}

// ─── Notifier with persistence ──────────────────────────────────────────────

class CreateOrderFlowNotifier extends StateNotifier<CreateOrderFlowState> {
  CreateOrderFlowNotifier() : super(_restoredState()) {
    _loadFromDisk();
  }

  /// The rest of a booking saved on the device (time, address, express,
  /// coupon), restored at start-up; the items come from [_loadFromDisk].
  static CreateOrderFlowState _restoredState() {
    final b = PendingCheckout.restored;
    if (b == null) return const CreateOrderFlowState();
    return CreateOrderFlowState(
      selectedSlot: b.urgent ? null : b.slot,
      isUrgent: b.urgent,
      isExpressDelivery: b.express,
      selectedAddress: b.address,
      couponCode: b.couponCode,
    );
  }

  // Turned off once the customer changes the basket, so the start-up restore
  // from disk (async) can't overwrite a choice made before it finished.
  bool _restoreAllowed = true;

  // ─── Persistence ────────────────────────────────────────────────────────

  Future<void> _loadFromDisk() async {
    final prefs = await SharedPreferences.getInstance();

    // Restore view mode
    final viewModeIndex = prefs.getInt(_kViewMode) ?? 0;
    final viewMode =
        GarmentViewMode.values[viewModeIndex.clamp(
          0,
          GarmentViewMode.values.length - 1,
        )];

    // Restore selected services
    final servicesJson = prefs.getString(_kSelectedServices);
    List<ServiceModel> services = [];
    if (servicesJson != null) {
      try {
        final list = jsonDecode(servicesJson) as List<dynamic>;
        services =
            list
                .whereType<Map<String, dynamic>>()
                .map(ServiceModel.fromJson)
                .toList();
      } catch (_) {}
    }

    // Restore garment counts
    final countsJson = prefs.getString(_kGarmentCounts);
    Map<String, int> counts = {};
    if (countsJson != null) {
      try {
        final map = jsonDecode(countsJson) as Map<String, dynamic>;
        counts = map.map((k, v) => MapEntry(k, (v as num).toInt()));
      } catch (_) {}
    }

    // Restore care levels
    final levelsJson = prefs.getString(_kCareLevels);
    Map<String, String> levels = {};
    if (levelsJson != null) {
      try {
        final map = jsonDecode(levelsJson) as Map<String, dynamic>;
        levels = map.map((k, v) => MapEntry(k, v.toString()));
      } catch (_) {}
    }

    if (!mounted || !_restoreAllowed) return;
    state = state.copyWith(
      selectedServices: services,
      garmentCounts: counts,
      viewMode: viewMode,
      careLevels: {...levels, ...state.careLevels},
    );
  }

  Future<void> _saveToDisk() async {
    final prefs = await SharedPreferences.getInstance();
    // Save services
    final servicesJson = jsonEncode(
      state.selectedServices.map((s) => s.toJson()).toList(),
    );
    await prefs.setString(_kSelectedServices, servicesJson);
    // Save garment counts (only non-zero)
    final nonZeroCounts = Map<String, int>.fromEntries(
      state.garmentCounts.entries.where((e) => e.value > 0),
    );
    await prefs.setString(_kGarmentCounts, jsonEncode(nonZeroCounts));
    await prefs.setString(_kCareLevels, jsonEncode(state.careLevels));
  }

  Future<void> _saveViewMode() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kViewMode, state.viewMode.index);
  }

  // ─── Cache validation ─────────────────────────────────────────────────

  /// Call this when fresh service data arrives from the API.
  /// Removes any cached selections whose IDs no longer exist in [freshServices].
  void validateCachedServices(List<ServiceModel> freshServices) {
    final freshIds = freshServices.map((s) => s.id).toSet();
    final staleServices =
        state.selectedServices.where((s) => !freshIds.contains(s.id)).toList();

    if (staleServices.isEmpty) {
      // Nothing removed, but swap in the fresh models so prices and care
      // levels are current (the draft may have been saved by an older build).
      final byId = {for (final s in freshServices) s.id: s};
      final refreshed = [
        for (final s in state.selectedServices) byId[s.id] ?? s,
      ];
      var changed = false;
      for (var i = 0; i < refreshed.length; i++) {
        if (!identical(refreshed[i], state.selectedServices[i])) {
          changed = true;
          break;
        }
      }
      if (changed) state = state.copyWith(selectedServices: refreshed);
      return;
    }

    debugPrint(
      '[OrderFlow] Clearing ${staleServices.length} stale cached service(s): '
      '${staleServices.map((s) => '${s.name} (${s.id})').join(', ')}',
    );

    // Replace cached ServiceModels with fresh versions (preserving selection)
    final updatedServices = <ServiceModel>[];
    final updatedCounts = Map<String, int>.from(state.garmentCounts);
    final updatedTreatments = Map<String, String>.from(
      state.treatmentSelections,
    );

    for (final cached in state.selectedServices) {
      final fresh = freshServices.where((s) => s.id == cached.id).firstOrNull;
      if (fresh != null) {
        updatedServices.add(fresh);
      } else {
        // Stale — remove garment counts & treatments for this service
        for (final g in cached.garmentTypes) {
          final key = '${cached.id}_${g.id}';
          updatedCounts.remove(key);
          updatedTreatments.remove(key);
        }
      }
    }

    state = state.copyWith(
      selectedServices: updatedServices,
      garmentCounts: updatedCounts,
      treatmentSelections: updatedTreatments,
    );
    _saveToDisk();
  }

  // ─── View mode ──────────────────────────────────────────────────────────

  void setViewMode(GarmentViewMode mode) {
    state = state.copyWith(viewMode: mode);
    _saveViewMode();
  }

  // ─── Service management ─────────────────────────────────────────────────

  void addService(ServiceModel service) {
    _restoreAllowed = false; // the customer's choice beats a late restore
    if (state.selectedServices.any((s) => s.id == service.id)) return;
    state = state.copyWith(
      selectedServices: [...state.selectedServices, service],
      // Sending ironing after all: ask for the level again.
      ironingDeclined: service.hasCareLevels ? false : null,
    );
    _saveToDisk();
  }

  void removeService(ServiceModel service) {
    _restoreAllowed = false; // the customer's choice beats a late restore
    final newServices =
        state.selectedServices.where((s) => s.id != service.id).toList();
    final newCounts = Map<String, int>.from(state.garmentCounts);
    for (final garment in service.garmentTypes) {
      newCounts.remove('${service.id}_${garment.id}');
    }
    state = state.copyWith(
      selectedServices: newServices,
      garmentCounts: newCounts,
    );
    _saveToDisk();
  }

  /// Drops services picked earlier when nothing was counted for them, so a
  /// fresh booking from home doesn't carry leftovers onto the summary.
  void clearUncountedServices() {
    _restoreAllowed = false; // the customer's choice beats a late restore
    if (state.totalItemCount > 0 || state.selectedServices.isEmpty) return;
    state = state.copyWith(selectedServices: const [], garmentCounts: const {});
    _saveToDisk();
  }

  void toggleService(ServiceModel service) {
    if (state.selectedServices.any((s) => s.id == service.id)) {
      removeService(service);
    } else {
      addService(service);
    }
  }

  void setGarmentCount({
    required String serviceId,
    required String garmentTypeId,
    required int count,
  }) {
    _restoreAllowed = false;
    final key = '${serviceId}_$garmentTypeId';
    final newCounts = Map<String, int>.from(state.garmentCounts);
    if (count <= 0) {
      newCounts.remove(key);
    } else {
      newCounts[key] = count;
    }
    state = state.copyWith(garmentCounts: newCounts);
    _saveToDisk();
  }

  void incrementGarment({
    required String serviceId,
    required String garmentTypeId,
  }) {
    final key = '${serviceId}_$garmentTypeId';
    final current = state.garmentCounts[key] ?? 0;
    setGarmentCount(
      serviceId: serviceId,
      garmentTypeId: garmentTypeId,
      count: current + 1,
    );
  }

  void decrementGarment({
    required String serviceId,
    required String garmentTypeId,
  }) {
    final key = '${serviceId}_$garmentTypeId';
    final current = state.garmentCounts[key] ?? 0;
    if (current <= 0) return;
    setGarmentCount(
      serviceId: serviceId,
      garmentTypeId: garmentTypeId,
      count: current - 1,
    );
  }

  void setSlot(SlotModel? slot) {
    state =
        slot == null
            // Choosing a real slot cancels an urgent request and vice-versa.
            ? state.copyWith(clearSlot: true)
            : state.copyWith(selectedSlot: slot, isUrgent: false);
  }

  /// Choose "As soon as possible" (urgent). Clears any selected slot since an
  /// urgent order is booked without one.
  void setUseWallet(bool value) {
    state = state.copyWith(useWallet: value);
  }

  void setUrgent(bool value) {
    state =
        value
            ? state.copyWith(isUrgent: true, clearSlot: true)
            : state.copyWith(isUrgent: false);
  }

  void setAddress(AddressModel? address) {
    state =
        address == null
            ? state.copyWith(clearAddress: true)
            : state.copyWith(selectedAddress: address);
  }

  void toggleExpress() {
    state = state.copyWith(isExpressDelivery: !state.isExpressDelivery);
  }

  void setExpressDelivery(bool value) {
    state = state.copyWith(isExpressDelivery: value);
  }

  void setSpecialInstructions(String? instructions) {
    state = state.copyWith(specialInstructions: instructions);
  }

  void setPaymentMethod(String method) {
    state = state.copyWith(paymentMethod: method);
  }

  /// Stores a coupon/promo code (uppercased). Pass null/empty to clear it.
  /// A new code starts on the student discount again for verified students
  /// (they choose in the order summary).
  void setCouponCode(String? code) {
    final trimmed = code?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      state = state.copyWith(clearCoupon: true, couponOverStudent: false);
    } else {
      final upper = trimmed.toUpperCase();
      state = state.copyWith(
        couponCode: upper,
        couponOverStudent:
            upper == state.couponCode ? state.couponOverStudent : false,
      );
    }
  }

  /// Verified students: use the coupon (true) or the student discount (false)
  /// on this order. One offer per order.
  void chooseCouponOverStudent(bool coupon) {
    state = state.copyWith(couponOverStudent: coupon);
  }

  // ─── Care levels ───────────────────────────────────────────────────────

  /// Chooses the care level for [serviceId]: every line of that service is
  /// repriced at it (and, with no items, it's the level for the pickup).
  /// A tap on a level counts as the customer's explicit choice.
  void setCareLevel(String serviceId, String code) {
    final same = state.careLevels[serviceId] == code;
    state = state.copyWith(
      careLevels: same ? null : {...state.careLevels, serviceId: code},
      careLevelConfirmed: true,
      ironingDeclined: false,
    );
    if (!same) _saveToDisk();
  }

  /// The customer confirmed [code] in the ironing modal itself.
  void answerCareLevelSheet(String serviceId, String code) {
    setCareLevel(serviceId, code);
    state = state.copyWith(careLevelAsked: true);
  }

  /// Pre-selects [code] without counting it as confirmed (e.g. the level of
  /// the order being repeated); the sheet still asks once.
  void suggestCareLevel(
    String serviceId,
    String code, {
    bool lastTime = false,
  }) {
    state = state.copyWith(
      careLevels: {...state.careLevels, serviceId: code},
      lastTimeCareLevel: lastTime ? code : null,
    );
    _saveToDisk();
  }

  /// "Not sending ironing": drops counted ironing lines and books without a
  /// level.
  void declineIroning() {
    _restoreAllowed = false;
    final cart = state.careServicesInCart;
    final services =
        state.selectedServices.where((s) => !s.hasCareLevels).toList();
    final counts = Map<String, int>.from(state.garmentCounts);
    for (final s in cart) {
      for (final g in s.garmentTypes) {
        counts.remove('${s.id}_${g.id}');
      }
    }
    state = state.copyWith(
      selectedServices: services,
      garmentCounts: counts,
      ironingDeclined: true,
      careLevelConfirmed: false,
      careLevelAsked: false,
    );
    _saveToDisk();
  }

  // ─── Treatment management ──────────────────────────────────────────────

  void setTreatment({
    required String serviceId,
    required String garmentTypeId,
    required String? treatmentId,
  }) {
    final key = '${serviceId}_$garmentTypeId';
    final newSelections = Map<String, String>.from(state.treatmentSelections);
    if (treatmentId == null) {
      newSelections.remove(key);
    } else {
      newSelections[key] = treatmentId;
    }
    state = state.copyWith(treatmentSelections: newSelections);
  }

  /// [careService] is the service with care levels whose level applies to a
  /// booking without items (the rider counts); ignored when items are listed
  /// (each line then carries its own level).
  ///
  /// [studentVerified]: one offer per order, so a verified student's coupon
  /// is only sent when they picked it over the student discount
  /// ([CreateOrderFlowState.couponOverStudent], or [couponOverStudent] to
  /// price the other option).
  CreateOrderRequest buildRequest({
    String? acceptedTermsVersion,
    ServiceModel? careService,
    bool studentVerified = false,
    bool? couponOverStudent,
    int deliveryStandardHours = 48,
  }) {
    if (state.selectedAddress == null) {
      throw StateError('No address selected');
    }
    // Urgent (ASAP) orders are booked WITHOUT a slot; scheduled orders require
    // one.
    if (!state.isUrgent && state.selectedSlot == null) {
      throw StateError('No pickup slot selected');
    }
    final ironing = state.ironingService(careService);
    final pickupLevel =
        state.isSkippingItems && ironing != null
            ? state.careLevelFor(ironing)
            : null;
    return CreateOrderRequest(
      addressId: state.selectedAddress!.id,
      pickupSlotId: state.isUrgent ? null : state.selectedSlot!.id,
      pickupDate: state.isUrgent ? null : state.selectedSlot!.date,
      items: state.orderItems,
      isExpressDelivery: state.effectiveExpress,
      isUrgent: state.isUrgent,
      useWallet: state.useWallet,
      specialInstructions: state.specialInstructions,
      // Coupon + Pezvo Cash *intent* is sent for both exact-estimate and
      // skip-count orders; the server caps Pezvo Cash to the per-order limit
      // once the bill is known. Coins are never sent any more.
      couponCode:
          !studentVerified || (couponOverStudent ?? state.couponOverStudent)
              ? state.couponCode
              : null,
      acceptedTermsVersion: acceptedTermsVersion,
      careLevel: pickupLevel?.code,
      careServiceId: pickupLevel == null ? null : ironing!.id,
      // Delivery window: only when it was picked for this exact booking (a
      // stale one, e.g. from before the pickup time changed, isn't sent).
      delivery: state.deliveryChoiceFor(
        state.deliveryQuery(
          careService: careService,
          standardHours: deliveryStandardHours,
        ),
      ),
    );
  }

  /// Stores the delivery window for [query]. [userPicked]: the customer
  /// chose it (kept while still offered); else it's the suggestion.
  void setDeliveryChoice(
    DeliveryChoice? choice, {
    required DeliveryOptionsQuery query,
    bool userPicked = false,
  }) {
    if (choice == null) {
      clearDeliveryChoice();
      return;
    }
    if (choice == state.deliveryChoice &&
        query == state.deliveryChoiceQuery &&
        userPicked == state.deliveryPicked) {
      return;
    }
    state = state.copyWith(
      deliveryChoice: choice,
      deliveryChoiceQuery: query,
      deliveryPicked: userPicked,
    );
  }

  /// Book without a delivery window (options failed or none offered).
  void clearDeliveryChoice() {
    if (state.deliveryChoice == null && state.deliveryChoiceQuery == null) {
      return;
    }
    state = state.copyWith(clearDelivery: true);
  }

  /// Pre-fills the basket (services + garment counts) from a past order so the
  /// customer can "reorder" / "book my usual". [OrderItemModel] only carries
  /// names, so we match them against the live [catalog] by name (exact first,
  /// then a loose contains). Starts from a clean flow — slot, address,
  /// coupon and express are intentionally reset, since a reorder always needs a
  /// fresh pickup and the old discounts may no longer apply. Returns how many
  /// item lines were matched (0 → nothing recognised, caller can fall back to a
  /// blank flow so the rider tags items at pickup).
  int prefillFromOrder(List<OrderItemModel> items, List<ServiceModel> catalog) {
    String norm(String s) => s.trim().toLowerCase();
    bool loose(String a, String b) =>
        a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));

    final services = <ServiceModel>[];
    final counts = <String, int>{};
    final levels = <String, String>{};
    var matched = 0;

    for (final item in items) {
      final svcName = norm(item.serviceName);
      ServiceModel? svc =
          catalog.where((s) => norm(s.name) == svcName).firstOrNull ??
          catalog.where((s) => norm(s.label) == svcName).firstOrNull ??
          catalog.where((s) => loose(norm(s.name), svcName)).firstOrNull;
      if (svc == null) continue;

      final gName = norm(item.garmentTypeName);
      final g =
          svc.garmentTypes.where((g) => norm(g.name) == gName).firstOrNull ??
          svc.garmentTypes.where((g) => loose(norm(g.name), gName)).firstOrNull;
      if (g == null) continue;

      if (!services.any((s) => s.id == svc.id)) services.add(svc);
      final level = item.careLevelCode?.toLowerCase();
      if (level != null &&
          svc.hasCareLevels &&
          svc.careLevels.any((l) => l.code == level)) {
        levels[svc.id] = level;
      }
      final key = '${svc.id}_${g.id}';
      counts[key] = (counts[key] ?? 0) + item.quantity;
      matched++;
    }

    state = CreateOrderFlowState(
      selectedServices: services,
      garmentCounts: counts,
      viewMode: state.viewMode,
      careLevels: {...state.careLevels, ...levels},
    );
    _saveToDisk();
    return matched;
  }

  void reset() {
    _restoreAllowed = false;
    state = const CreateOrderFlowState();
    _saveToDisk();
  }
}

// ─── Provider ────────────────────────────────────────────────────────────────

final createOrderFlowProvider =
    StateNotifierProvider<CreateOrderFlowNotifier, CreateOrderFlowState>((ref) {
      final notifier = CreateOrderFlowNotifier();
      ref.listen(authProvider.select((auth) => auth.user?.id), (
        previous,
        next,
      ) {
        if (previous != null && previous != next) notifier.reset();
      });
      return notifier;
    });

// ─── Addresses from API ──────────────────────────────────────────────────────

class AddressesNotifier extends StateNotifier<AsyncValue<List<AddressModel>>> {
  AddressesNotifier() : super(const AsyncValue.loading());

  Future<void> load(Future<List<AddressModel>> Function() fetcher) async {
    state = const AsyncValue.loading();
    try {
      final addresses = await fetcher();
      state = AsyncValue.data(addresses);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final savedAddressesProvider =
    StateNotifierProvider<AddressesNotifier, AsyncValue<List<AddressModel>>>((
      ref,
    ) {
      return AddressesNotifier();
    });
