import 'dart:async';
import 'dart:convert';
import 'package:pezvo_app/core/errors/app_exception.dart' as errs;

import 'package:pezvo_app/core/utils/slot_format.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/care_promise.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/domain/models/create_order_request.dart';
import 'package:pezvo_app/features/orders/presentation/providers/delivery_slots_provider.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/delivery_time_picker.dart';
import 'package:pezvo_app/features/orders/domain/models/order_preview_model.dart';
import 'package:pezvo_app/core/widgets/pezvo_extras.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/core/services/analytics.dart';
import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_engagement.dart'
    show homeMomentProvider;
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import '../../../home/presentation/providers/care_preferences_provider.dart';
import '../../../home/presentation/widgets/care_preferences_sheet.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/features/orders/presentation/checkout_nav.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/profile/data/profile_repository.dart'
    show profileRepositoryProvider;
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/rewards/presentation/providers/rewards_provider.dart';
import 'package:pezvo_app/features/rewards/domain/models/rewards_models.dart';
import 'package:pezvo_app/features/rewards/domain/best_coupon.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart'
    show nextSlotsProvider;
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/offer_ribbon_bar.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/unlock_bar.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_compare.dart';

export 'package:pezvo_app/features/rewards/domain/best_coupon.dart'
    show couponDiscountFor;

/// Prices an order on the server (POST /api/orders/preview). Returns null
/// when the customer isn't signed in (the local estimate is shown then).
/// Overridable in tests.
final orderPreviewFetcherProvider =
    Provider<Future<OrderPreview?> Function(CreateOrderRequest)>((ref) {
      return (request) async {
        if (!ref.read(authProvider).isAuthenticated) return null;
        return ref.read(ordersRepositoryProvider).previewOrder(request);
      };
    });

/// Value of the "Student discount" bill line. Rider-count orders get the
/// discount when the items are counted, so they don't claim a coupon took it.
String studentDiscountLabel({
  required double discount,
  required bool hasCoupon,
  required bool awaitingCount,
}) {
  if (discount > 0) return '-\u{20B9}${discount.toStringAsFixed(0)}';
  if (hasCoupon) return 'Coupon used instead';
  if (awaitingCount) return 'Applied after the count';
  return '-\u{20B9}0';
}

class OrderSummaryScreen extends ConsumerStatefulWidget {
  const OrderSummaryScreen({super.key});

  @override
  ConsumerState<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends ConsumerState<OrderSummaryScreen> {
  bool _submitting = false;
  // Local tick state for the required Care & Service Terms consent. Only
  // relevant when the user hasn't already accepted the current terms version.
  bool _termsAccepted = PendingCheckout.termsAccepted;
  // Set when Place-order is tapped without consent — drives the inline red
  // error on the consent card (instead of a toast that overlaps the button).
  bool _termsError = false;
  final TextEditingController _couponController = TextEditingController();
  // Auto-apply the best coupon once per visit. If the customer removes it we
  // never re-apply, so their choice sticks.
  bool _autoCouponTried = false;
  String? _autoAppliedCode;
  // "About how many clothes?" on a booking without items (estimate only;
  // never sent — the rider counts).
  ClothesCount? _clothesCount;

  // Server bill (POST /api/orders/preview). [_previewSig] is the request the
  // latest call was for, [_shownSig] the request [_preview] belongs to.
  OrderPreview? _preview;
  String? _previewSig;
  String? _shownSig;
  Timer? _previewTimer;

  // Verified student with a coupon: the bill for the option NOT chosen (one
  // offer per order), so both savings can be shown. [_couponError] is why the
  // server won't take the coupon on this order, if it won't.
  OrderPreview? _altPreview;
  String? _altSig;
  String? _couponError;

  /// The request to price, plus (student + coupon) the option not chosen.
  (CreateOrderRequest, CreateOrderRequest?) _buildPreviewRequests(
    CreateOrderFlowNotifier notifier,
    CreateOrderFlowState flow,
    ServiceModel? careService, {
    required bool student,
    required int standardHours,
  }) {
    final request = notifier.buildRequest(
      careService: careService,
      studentVerified: student,
      deliveryStandardHours: standardHours,
    );
    if (!student || flow.couponCode == null) return (request, null);
    return (
      request,
      notifier.buildRequest(
        careService: careService,
        studentVerified: true,
        couponOverStudent: !flow.couponOverStudent,
        deliveryStandardHours: standardHours,
      ),
    );
  }

  /// Asks the server for the bill whenever the order's inputs change
  /// (items, levels, coupon, Pezvo Cash, express, urgent, slot), debounced.
  void _schedulePreview(
    CreateOrderFlowState flow,
    ServiceModel? careService, {
    bool student = false,
  }) {
    final address = flow.selectedAddress;
    if (address == null ||
        address.id.startsWith(PendingCheckout.guestAddressPrefix) ||
        (!flow.isUrgent && flow.selectedSlot == null)) {
      _previewSig = null;
      return;
    }
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final standardHours = ref.read(appConfigProvider).deliveryHoursStandard;
    // Built in a separate method and returned as a pair. The web compiler
    // (dart2js) mis-handled `other` when it was a local left unassigned inside
    // this try block: it reused another value there, so the summary crashed
    // on the web ("toJson not found") whenever student + coupon wasn't on.
    final (CreateOrderRequest, CreateOrderRequest?) built;
    try {
      built = _buildPreviewRequests(
        notifier,
        flow,
        careService,
        student: student,
        standardHours: standardHours,
      );
    } catch (_) {
      _previewSig = null;
      return;
    }
    final request = built.$1;
    final other = built.$2;
    Map<String, dynamic> bodyOf(CreateOrderRequest r) =>
        r.toJson()..remove('specialInstructions');
    final sig = jsonEncode([bodyOf(request), if (other != null) bodyOf(other)]);
    if (sig == _previewSig) return;
    _previewSig = sig;
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 350), () async {
      final fetch = ref.read(orderPreviewFetcherProvider);
      String? couponError;
      Future<OrderPreview?> price(CreateOrderRequest r) async {
        try {
          return await fetch(r);
        } on errs.NetworkException {
          return null;
        } on errs.TimeoutException {
          return null;
        } on errs.AppException catch (e) {
          // A 400 on the request carrying the coupon: say why.
          if (r.couponCode != null) couponError = e.message;
          return null;
        } catch (_) {
          return null; // Offline or a 400: keep the local figures.
        }
      }

      final result = await price(request);
      final alt = other == null ? null : await price(other);
      if (!mounted || _previewSig != sig) return;
      setState(() {
        _preview = result;
        _shownSig = result == null ? null : sig;
        _altPreview = alt;
        _altSig = sig;
        _couponError = couponError;
      });
    });
  }

  /// The service with care levels whose level covers a booking without
  /// items, or null when no service has care levels.
  ServiceModel? _pickupCareService() => firstCareService(
    ref.read(bookableServicesProvider).valueOrNull ?? const <ServiceModel>[],
  );

  void _maybeAutoApplyCoupon({
    required String? currentCode,
    required List<CouponModel>? coupons,
    required double? base,
    double? itemsTotal,
    double beats = 0,
    bool student = false,
  }) {
    if (_autoCouponTried || coupons == null) return;
    _autoCouponTried = true;
    if (currentCode != null) return;
    // Verified students keep the student discount unless they pick a coupon
    // themselves (one offer per order).
    if (student) return;
    final best = bestCoupon(coupons, base: base, itemsTotal: itemsTotal);
    if (best == null) return;
    // One offer per order: never swap a bigger student discount for a
    // smaller coupon.
    if (base != null && couponDiscountFor(best, base) <= beats) return;
    _autoAppliedCode = best.code;
    // Provider writes must happen after this frame, never during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(createOrderFlowProvider).couponCode != null) return;
      ref.read(createOrderFlowProvider.notifier).setCouponCode(best.code);
      Analytics().track('coupon_applied', {'code': best.code, 'auto': true});
    });
  }

  /// A guest's tick is kept with their saved booking (survives login and
  /// the app closing).
  void _keepGuestTerms() {
    if (!ref.read(authProvider).isAuthenticated) {
      PendingCheckout.termsAccepted = _termsAccepted;
    }
  }

  // Just logged in and brought back to this booking: welcome them, save the
  // address they typed as a guest, and re-check the pickup time once.
  bool _welcomeBack = false;
  bool _newCustomer = false;
  // "{slot} is no longer available…", when the guest's time has gone.
  String? _slotGone;

  Future<void> _afterLogin() async {
    if (!mounted || !ref.read(authProvider).isAuthenticated) return;
    final flow = ref.read(createOrderFlowProvider);
    final slot = flow.selectedSlot;
    if (!flow.isUrgent && slot != null) {
      final gone = await pickupSlotGone(
        slot,
        (date) => ref.refresh(slotsProvider(date).future),
      );
      if (!mounted) return;
      if (gone) {
        ref.read(createOrderFlowProvider.notifier).setSlot(null);
        setState(() => _slotGone = slotGoneMessage(slot));
      }
    }
    await _saveGuestAddress(quiet: true);
  }

  @override
  void initState() {
    super.initState();
    if (PendingCheckout.justLoggedIn) {
      PendingCheckout.justLoggedIn = false;
      _welcomeBack = true;
      _newCustomer = PendingCheckout.newCustomer;
      PendingCheckout.newCustomer = false;
    }
    // The coupon list may be from before the customer's last order (which
    // used a coupon). Refetch so we never auto-apply a used one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Reload the catalogue: an offer may have started (or prices changed)
      // since the app opened, and the summary must match the bill.
      unawaited(
        ref
            .read(servicesRepositoryProvider)
            .getServices(forceRefresh: true)
            .then((_) {
              if (mounted) ref.invalidate(bookableServicesProvider);
            }),
      );
      if (_welcomeBack) unawaited(_afterLogin());
      if (mounted) ref.invalidate(couponsProvider);
      if (!mounted) return;
      final f = ref.read(createOrderFlowProvider);
      Analytics().track('checkout_started', {
        'items': f.totalItemCount,
        'services': f.selectedServices.length,
        'subtotal': f.subtotal,
        'skip_items': f.isSkippingItems,
      });
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _couponController.dispose();
    super.dispose();
  }

  /// The one simple "add items" screen (type chips, steppers, switch
  /// between services). Continue there comes back to this summary with the
  /// same time and address.
  void _openItems(CreateOrderFlowState flowState) {
    final services = ref.read(bookableServicesProvider).valueOrNull ?? const [];
    final id =
        flowState.selectedServices.isNotEmpty
            ? flowState.selectedServices.first.id
            : (services.isNotEmpty ? services.first.id : null);
    if (id == null) {
      context.push('/order/services?mode=items');
      return;
    }
    context.push('/browse/$id');
  }

  /// A guest's typed address is saved to their account before the order
  /// (the order needs a real address id). False if saving failed.
  /// [quiet]: right after login; a failure is retried on Confirm pickup.
  Future<bool> _saveGuestAddress({bool quiet = false}) async {
    final a = ref.read(createOrderFlowProvider).selectedAddress;
    if (a == null || !a.id.startsWith(PendingCheckout.guestAddressPrefix)) {
      return true;
    }
    final body =
        a.toJson()
          ..remove('id')
          ..['label'] = a.label;
    final res = await ref.read(profileRepositoryProvider).createAddress(body);
    if (!mounted) return false;
    if (res.success && res.data != null) {
      // Only if the customer hasn't picked another address meanwhile.
      if (ref.read(createOrderFlowProvider).selectedAddress?.id == a.id) {
        ref
            .read(createOrderFlowProvider.notifier)
            .setAddress(AddressModel.fromJson(res.data!.toJson()));
      }
      return true;
    }
    if (quiet) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.message ?? 'Couldn’t save your address. Please try again.',
        ),
      ),
    );
    return false;
  }

  Future<void> _submitPickup() async {
    final flowState = ref.read(createOrderFlowProvider);
    if (!flowState.isReadyToOrder) return;
    final createNotifier = ref.read(createOrderProvider.notifier);
    final flowNotifier = ref.read(createOrderFlowProvider.notifier);
    final config = ref.read(appConfigProvider);
    final care = await ref.read(carePreferencesProvider.future);
    if (!mounted) return;
    flowNotifier.setSpecialInstructions(
      mergeSendingInstructions(
        mergeCareInstructions(flowState.specialInstructions, care),
        flowState.isSkippingItems
            ? flowState.selectedServices.map((s) => s.label).toList()
            : const [],
      ),
    );
    // Record the CURRENT terms version on the order so the accepted version is
    // auditable server-side.
    final request = flowNotifier.buildRequest(
      acceptedTermsVersion: config.careTermsVersion,
      careService: _pickupCareService(),
      studentVerified: ref.read(authProvider).user?.isStudentVerified ?? false,
      deliveryStandardHours: config.deliveryHoursStandard,
    );
    // Express surcharge only on lines without a care level (same as the API).
    final expressAmount = config.expressChargeFor(
      flowState.expressBase(minOrderValue: config.minOrderValue),
    );
    final order = await createNotifier.createOrder(
      request,
      paymentMethod: 'cash',
      totalAmount: flowState.totalFor(
        expressCharge: expressAmount,
        minOrderValue: config.minOrderValue,
      ),
      subtotal: flowState.billSubtotal(minOrderValue: config.minOrderValue),
      expressCharge: flowState.chargesExpress ? expressAmount : 0,
      selectedServices: flowState.selectedServices,
    );
    if (!mounted) return;
    if (order != null) {
      Analytics().track('order_placed', {
        // Joinable to the Orders table.
        'order_id': order.id,
        'order_number': order.orderNumber,
        'total': order.totalAmount,
        'coupon_code': request.couponCode,
        'items': flowState.totalItemCount,
        'services': flowState.selectedServices.length,
        'subtotal': flowState.subtotal,
        'coupon': request.couponCode != null,
        if (flowState.couponCode != null &&
            (ref.read(authProvider).user?.isStudentVerified ?? false))
          'offer_choice': request.couponCode != null ? 'coupon' : 'student',
        'wallet': flowState.useWallet,
        'skip_items': flowState.isSkippingItems,
        if (request.careLevel != null) 'care_level': request.careLevel,
        if (flowState.hasCareLines)
          'care_levels': flowState.careServicesInCart
              .map((s) => flowState.careLevelFor(s)?.code)
              .join(','),
      });
      // Best-effort: reflect acceptance locally so a second order this session
      // shows the passive notice rather than the checkbox. The backend has the
      // authoritative record (sent above); this just avoids re-prompting.
      ref
          .read(authProvider.notifier)
          .markTermsAccepted(config.careTermsVersion);
      flowNotifier.reset();
      // The order may have used a coupon and taken a slot place.
      ref.invalidate(couponsProvider);
      ref.invalidate(slotsProvider);
      ref.invalidate(nextSlotsProvider);
      ref.invalidate(homeMomentProvider);
      refreshEngagement(ref);
      context.push('/order/confirmed', extra: order.id);
    } else {
      final error = ref.read(createOrderProvider).error;
      Analytics().track('order_failed', {'reason': error?.toString()});
      if (error != null) {
        final appliedCode = request.couponCode;
        if (appliedCode != null && error.toLowerCase().contains('coupon')) {
          // The coupon is used, expired or not valid for this order. Remove
          // it so the next tap books without it, and refresh the list.
          flowNotifier.setCouponCode(null);
          _autoAppliedCode = null;
          ref.invalidate(couponsProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '$appliedCode can’t be used on this order, so we removed it. '
                'Tap Confirm pickup to book without it.',
              ),
              backgroundColor: context.colors.amber,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
            ),
          );
        } else if (error.contains('not found')) {
          flowNotifier.reset();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'Services were updated. Please re-select your items.',
                ),
                backgroundColor: context.colors.amber,
                behavior: SnackBarBehavior.floating,
                duration: Duration(seconds: 4),
              ),
            );
            context.go('/order/services');
          }
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(error),
              backgroundColor: context.colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _placeOrder(double total) async {
    // Care & Service Terms gate. If the user hasn't accepted the current terms
    // version, block until they tick the consent checkbox. We nudge with a
    // SnackBar (matching the app's other soft blocks) instead of disabling.
    final config = ref.read(appConfigProvider);
    // The customer ticks the Care & Service Terms on every order.
    const needsConsent = true;
    {
      final f = ref.read(createOrderFlowProvider);
      final couponOn =
          f.couponCode != null &&
          (f.couponOverStudent ||
              !(ref.read(authProvider).user?.isStudentVerified ?? false));
      if (config.walletCouponExclusive && couponOn && f.useWallet) {
        ref.read(createOrderFlowProvider.notifier).setUseWallet(false);
      }
    }
    if (needsConsent && !_termsAccepted) {
      // Flag the consent card in red inline — clearer than a toast, and it
      // never covers the Place-order button.
      setState(() => _termsError = true);
      return;
    }

    // Then the ironing level: confirmed once per booking before placing.
    if (!await _confirmIroningChoice()) return;

    // Guest: everything is chosen; log in now and come back here to confirm.
    if (!ref.read(authProvider).isAuthenticated) {
      PendingCheckout.next = '/order/summary';
      PendingCheckout.termsAccepted = _termsAccepted;
      Analytics().track('guest_login_at_checkout');
      context.push('/auth/email');
      return;
    }
    PendingCheckout.termsAccepted = false;

    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      if (!await _saveGuestAddress()) return;
      await _submitPickup();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t complete the booking. Please try again.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Centred modal for the ironing level on Confirm pickup, when the admin's
  /// care_level_prompt says so. Returns false when the customer closed it.
  bool _askingIroning = false;
  Future<bool> _confirmIroningChoice() async {
    if (_askingIroning) return false;
    _askingIroning = true;
    try {
      final careService = _pickupCareService();
      final flow = ref.read(createOrderFlowProvider);
      // Admin → Care levels → Booking questions decide when the modal shows.
      final config = ref.read(appConfigProvider);
      if (flow.shouldAskCareLevel(careService, config.careLevelPrompt)) {
        final ok = await _askIroningLevel(flow.ironingService(careService)!);
        if (!ok || !mounted) return false;
      }
      return true;
    } finally {
      _askingIroning = false;
    }
  }

  /// Opens "How should we iron your clothes?". Returns false when dismissed.
  Future<bool> _askIroningLevel(ServiceModel service) async {
    final flow = ref.read(createOrderFlowProvider);
    final choice = await showIroningLevelSheet(
      context,
      service: service,
      selected: flow.careLevelFor(service),
      standardHours: ref.read(appConfigProvider).deliveryHoursStandard,
      lastTimeCode: flow.lastTimeCareLevel,
    );
    if (choice == null || !mounted) return false;
    final notifier = ref.read(createOrderFlowProvider.notifier);
    if (choice.declined) {
      Analytics().track('ironing_declined', {'service_name': service.name});
      notifier.declineIroning();
    } else {
      Analytics().track('care_level_selected', {
        'service_name': service.name,
        'level': choice.level!.code,
        'surface': 'level_sheet',
      });
      notifier.answerCareLevelSheet(service.id, choice.level!.code);
    }
    return true;
  }

  // ─── Care & Service Terms consent ───────────────────────────────────────────

  /// Consent row shown just above the Place-order button. When [needsConsent]
  /// is true we render a required, unticked checkbox that gates checkout;
  /// otherwise a passive one-line notice. Both expose a tappable link that
  /// opens the full terms in a bottom sheet.
  Widget _buildTermsConsent({
    required bool needsConsent,
    required String title,
    required String body,
  }) {
    final linkStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: context.colors.primary,
      decoration: TextDecoration.underline,
      decorationColor: context.colors.primary,
    );

    void openSheet() => _showTermsSheet(title: title, body: body);

    // Both variants sit in a surface panel with a hairline top border. It reads
    // as one continuous bottom sheet with the payment bar directly below —
    // separating the agreement from the button so nothing feels cramped.
    Widget panel({required Widget child}) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(
          top: BorderSide(color: context.colors.border, width: 0.5),
        ),
      ),
      child: child,
    );

    if (!needsConsent) {
      // Passive notice — no checkbox, no block.
      return panel(
        child: Text.rich(
          TextSpan(
            style: TextStyle(
              fontSize: 12,
              color: context.colors.textSecondary,
              height: 1.4,
            ),
            children: [
              const TextSpan(text: 'By placing this order you agree to our '),
              TextSpan(
                text: 'Care & Service Terms',
                style: linkStyle,
                recognizer: TapGestureRecognizer()..onTap = openSheet,
              ),
            ],
          ),
        ),
      );
    }

    // Required, unticked checkbox that blocks Place-order until accepted. It
    // lives in a highlighted card (blue when idle, red when the user tried to
    // continue without ticking) so it clearly reads as "action needed here".
    final borderColor =
        _termsError
            ? context.colors.red
            : context.colors.primary.withValues(alpha: 0.35);
    final fillColor =
        _termsError
            ? context.colors.red.withValues(alpha: 0.06)
            : context.colors.primary.withValues(alpha: 0.04);

    return panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap:
                () => setState(() {
                  _termsAccepted = !_termsAccepted;
                  if (_termsAccepted) _termsError = false;
                  _keepGuestTerms();
                }),
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor, width: 1),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 30,
                    height: 30,
                    child: Checkbox(
                      value: _termsAccepted,
                      onChanged:
                          (v) => setState(() {
                            _termsAccepted = v ?? false;
                            if (_termsAccepted) _termsError = false;
                            _keepGuestTerms();
                          }),
                      activeColor: context.colors.primary,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textPrimary,
                          height: 1.4,
                        ),
                        children: [
                          const TextSpan(text: "I've read and agree to the "),
                          TextSpan(
                            text: 'Care & Service Terms',
                            style: linkStyle,
                            recognizer:
                                TapGestureRecognizer()..onTap = openSheet,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_termsError) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 14,
                  color: context.colors.red,
                ),
                const SizedBox(width: 5),
                Text(
                  'Please accept the terms to place your order',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: context.colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Opens the full Care & Service Terms in a bottom sheet. The body is split
  /// on newlines and rendered as bullets; a leading "Heading: rest" line bolds
  /// the text before the colon as a small inline heading.
  void _showTermsSheet({required String title, required String body}) {
    final lines =
        body
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.colors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: ctx.colors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: ctx.colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: lines.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _TermsBullet(line: lines[i]),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ctx.colors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text(
                      'Got it',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final flowState = ref.watch(createOrderFlowProvider);
    final createState = ref.watch(createOrderProvider);
    final authState = ref.watch(authProvider);
    final isStudentVerified = authState.user?.isStudentVerified ?? false;

    final config = ref.watch(appConfigProvider);
    final studentDiscountPct = config.studentDiscountPercent / 100.0;

    // Care & Service Terms consent. The user must (re)accept whenever their
    // last-accepted version differs from the current remote-config version.
    // Missing config/user defaults to requiring consent (the safer choice).
    final careTermsTitle = config.careTermsTitle;
    final careTermsText = config.careTermsText;
    // Required tick on every order (not only the first time).
    const needsConsent = true;

    // Items at their prices, then the bill's subtotal: an order with items is
    // raised to the minimum order value, same as the server. Every discount,
    // the wallet and "To pay" work on the raised amount.
    final itemsSubtotal = flowState.subtotal;
    final subtotal = flowState.billSubtotal(
      minOrderValue: config.minOrderValue,
    );
    var minOrderTopUp = flowState.minOrderTopUp(
      minOrderValue: config.minOrderValue,
    );
    // One offer per order: the student discount counts as the order's
    // offer, so an applied coupon replaces it (same as OrderService). A
    // verified student with a coupon chooses which one (default: student).
    final offerChoice = isStudentVerified && flowState.couponCode != null;
    final appliedCouponCode =
        !isStudentVerified || flowState.couponOverStudent
            ? flowState.couponCode
            : null;
    final studentFull = isStudentVerified ? subtotal * studentDiscountPct : 0.0;
    var studentDiscount = appliedCouponCode == null ? studentFull : 0.0;
    // Express: % of the items total from admin Settings (express_charge_percent),
    // same rule as OrderService. 0 = free. Lines with a care level are not
    // charged it (Premium Express has its speed in the price), and the option
    // is off when every line has a care level.
    var expressSelected = flowState.chargesExpress;
    var expressCharge =
        expressSelected && !flowState.isSkippingItems
            ? config.expressChargeFor(
              flowState.expressBase(minOrderValue: config.minOrderValue),
            )
            : 0.0;

    // Care levels: the level covering a booking without items, and the
    // turnaround to promise.
    // Keep the chosen services in step with the latest catalogue, so a
    // booking saved earlier shows today's prices and offers.
    ref.listen(bookableServicesProvider, (_, next) {
      final fresh = next.valueOrNull;
      if (fresh != null) {
        ref
            .read(createOrderFlowProvider.notifier)
            .validateCachedServices(fresh);
      }
    });
    final careService = firstCareService(
      ref.watch(bookableServicesProvider).valueOrNull ?? const <ServiceModel>[],
    );
    // The ironing service this booking's level applies to (null: no level
    // needed, e.g. only dry clean is being sent).
    final ironing = flowState.ironingService(careService);
    final pickupLevel =
        flowState.isSkippingItems && ironing != null
            ? flowState.careLevelFor(ironing)
            : null;
    final cartLevels = [
      for (final s in flowState.careServicesInCart)
        if (flowState.careLevelFor(s) != null) flowState.careLevelFor(s)!,
    ];
    final careLevelForDelivery =
        pickupLevel ?? (cartLevels.length == 1 ? cartLevels.first : null);
    var careHours =
        flowState.isSkippingItems
            ? pickupLevel?.turnaroundHours
            : flowState.careTurnaroundHours;

    // The server's bill for exactly these choices (debounced). While it
    // loads, or offline / signed out, the local figures below stand in.
    _schedulePreview(flowState, careService, student: isStudentVerified);
    final preview = _previewSig == _shownSig ? _preview : null;
    final altPreview = _previewSig == _altSig ? _altPreview : null;
    final couponError = _previewSig == _altSig ? _couponError : null;
    final serverBill = preview != null && !flowState.isSkippingItems;

    // Coupon preview. When the order already has items the backend applies the
    // coupon at creation (the bill is known), so we show the exact discount here
    // too. Skip-count orders have no bill yet, so we defer (see the coupon card).
    _maybeAutoApplyCoupon(
      currentCode: flowState.couponCode,
      student: isStudentVerified,
      // Wait for the refetch to finish: while refreshing, valueOrNull is
      // still the old list, which may include a coupon that's now used.
      coupons:
          ref.watch(couponsProvider).isLoading
              ? null
              : ref.watch(couponsProvider).valueOrNull,
      base: flowState.isSkippingItems ? null : subtotal.toDouble(),
      itemsTotal: subtotal,
      beats: studentFull,
    );
    var couponDiscount = 0.0;
    if (appliedCouponCode != null && !flowState.isSkippingItems) {
      final offer = _resolveOffer(
        appliedCouponCode,
        ref.watch(couponsProvider).valueOrNull ?? const <CouponModel>[],
        ref.watch(activePromosProvider).valueOrNull ?? const <ActivePromo>[],
      );
      if (offer != null) {
        final base = (subtotal - studentDiscount).clamp(0.0, double.infinity);
        couponDiscount = offer.discountFor(base.toDouble(), subtotal);
      }
    }

    var adminDiscount = 0.0;
    var urgentFee = 0.0;
    if (serverBill) {
      minOrderTopUp = preview.minOrderTopUp;
      studentDiscount = preview.studentDiscount;
      couponDiscount = preview.couponDiscount;
      adminDiscount = preview.adminDiscount;
      urgentFee = preview.urgentFee;
      expressCharge = preview.expressCharge;
      expressSelected = preview.isExpressDelivery;
      careHours = preview.careTurnaroundHours ?? careHours;
    }
    final billSubtotal = serverBill ? preview.subTotal : subtotal;

    // Student + coupon: what each option saves, from the server's bill for
    // each (local estimate while it loads). Null on rider-count orders (no
    // bill yet) and for a coupon the server won't take.
    double? studentSaves;
    double? couponSaves;
    _Offer? choiceOffer;
    if (offerChoice) {
      choiceOffer = _resolveOffer(
        flowState.couponCode!,
        ref.watch(couponsProvider).valueOrNull ?? const <CouponModel>[],
        ref.watch(activePromosProvider).valueOrNull ?? const <ActivePromo>[],
      );
      if (!flowState.isSkippingItems) {
        final studentPv = flowState.couponOverStudent ? altPreview : preview;
        final couponPv = flowState.couponOverStudent ? preview : altPreview;
        studentSaves = studentPv?.studentDiscount ?? studentFull;
        if (couponError == null) {
          couponSaves =
              couponPv?.couponDiscount ??
              choiceOffer?.discountFor(subtotal.toDouble(), subtotal);
        }
      }
    }

    final total =
        serverBill
            ? preview.totalBeforeWallet
            : (subtotal - studentDiscount - couponDiscount + expressCharge)
                .clamp(0.0, double.infinity);

    // Pezvo Cash goes last, after every other discount, same as the API
    // (WalletService.ApplyToOrderAsync): min(balance, bill, per-order limit),
    // rounded down to whole rupees.
    final walletBalance =
        ref.watch(rewardsSummaryProvider).valueOrNull?.walletBalance ?? 0.0;
    // Coupon OR Pezvo Cash (admin setting): a coupon parks Pezvo Cash.
    final exclusive = config.walletCouponExclusive;
    final walletBlocked = exclusive && appliedCouponCode != null;
    final walletActive = flowState.useWallet && !walletBlocked;
    final walletCap = config.walletCapFor(subtotal);
    var walletRoom = walletBalance < total ? walletBalance : total.toDouble();
    if (walletCap != null && walletCap < walletRoom) walletRoom = walletCap;
    final walletUsed =
        serverBill
            ? preview.walletDiscount
            : walletActive && !flowState.isSkippingItems
            ? walletRoom.floorToDouble().clamp(0.0, double.infinity).toDouble()
            : 0.0;
    final toPay =
        serverBill
            ? preview.totalAmount
            : (total - walletUsed).clamp(0.0, double.infinity).toDouble();

    final slot = flowState.selectedSlot;
    final address = flowState.selectedAddress;
    final isReady = flowState.isReadyToOrder;
    final isBusy = createState.isLoading || _submitting;

    // Cashback after delivery: cashback_percent of what is paid, care level
    // multiplier applied, rounded down to whole rupees (same as the API).
    // The server preview is authoritative once it has loaded.
    final cashbackPct =
        serverBill && preview.cashbackPercent > 0
            ? preview.cashbackPercent
            : config.cashbackPercent;
    final cashbackMultiplier = flowState.coinMultiplier;
    final cashbackToEarn =
        serverBill
            ? preview.cashbackToEarn
            : cashbackPct <= 0
            ? 0
            : (toPay * cashbackPct / 100 * cashbackMultiplier).floor();
    final goldenHourRupees =
        serverBill
            ? preview.goldenHourRupees
            : (slot != null && slot.isGoldenHour && !flowState.isUrgent
                ? slot.goldenHourRupees
                : 0);
    // What this order saves in total (discounts + Pezvo Cash).
    // Offer savings come from the app's prices; with a server bill they are
    // shown only while the server's item subtotal matches those prices.
    final offerGross =
        flowState.offerSavings > 0 &&
                (!serverBill ||
                    (preview.itemsSubtotal - itemsSubtotal).abs() < 1)
            ? flowState.offerSavings
            : 0.0;
    // Honest saving: when the minimum order top-up grows because items got
    // cheaper, that part of the offer is not a real saving for this order.
    final topUpAtList = (config.minOrderValue - flowState.listSubtotal)
        .clamp(0.0, double.infinity);
    final offerSaved = (offerGross - (minOrderTopUp - topUpAtList))
        .clamp(0.0, offerGross)
        .toDouble();
    final youSave =
        studentDiscount +
        couponDiscount +
        adminDiscount +
        walletUsed +
        offerSaved;

    // What's missing?
    final missingSlot = slot == null;
    final missingAddress = address == null;

    return LoadingOverlay(
      isLoading: createState.isLoading,
      message: 'Placing your order…',
      child: Scaffold(
        backgroundColor: context.colors.background,
        appBar: AppBar(
          backgroundColor: context.colors.background,
          elevation: 0,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: context.colors.textPrimary,
              size: 20,
            ),
            onPressed: () => context.pop(),
          ),
          title: const Text('Order Summary', style: AppTextStyles.heading3),
          titleSpacing: 0,
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),

                    // ── BACK FROM LOGIN: booking kept as they left it ──
                    if (_welcomeBack && authState.isAuthenticated)
                      _WelcomeBackBanner(
                        firstName:
                            (authState.user?.name ?? '').trim().split(' ').first,
                        welcomeCash:
                            _newCustomer
                                ? (ref
                                            .watch(walletProvider)
                                            .valueOrNull
                                            ?.welcomeRemaining ??
                                        0)
                                    .floor()
                                : 0,
                      ),
                    if (_slotGone != null)
                      _SlotGoneBanner(
                        message: _slotGone!,
                        onChooseTime: () {
                          setState(() => _slotGone = null);
                          context.push('/order/slots');
                        },
                      ),

                    // ── OFFER RIBBON (green "You're saving" once applied) ──
                    OfferRibbonBar(
                      screen: 'summary',
                      appliedSaving: couponDiscount,
                      navigateOnApply: false,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    ),

                    // ── MISSING ITEMS BANNER ──
                    if (missingSlot || missingAddress)
                      _MissingItemsBanner(
                        missingSlot: missingSlot,
                        missingAddress: missingAddress,
                        onSelectSlot: () => context.push('/order/slots'),
                        onSelectAddress:
                            () => context.push('/order/address?return=1'),
                      ),

                    // ── PICKUP DETAILS (each row has its own Change link) ──
                    const _SectionTitle(title: 'PICKUP DETAILS'),

                    _PickupDetailsCard(
                      slotLabel:
                          slot == null ? null : _slotHeadline(slot.date, slot),
                      addressLabel: address?.fullAddress,
                      addressIcon:
                          address?.type == 'work'
                              ? Icons.work_outline_rounded
                              : Icons.home_outlined,
                      deliveryLabel:
                          expressSelected
                              ? 'Express delivery · ${config.deliveryHoursExpress} hrs'
                              : (careHours != null ||
                                  careLevelForDelivery != null)
                              ? '${careLevelForDelivery != null ? 'Ironing · ${careLevelForDelivery.name} · ' : ''}'
                                  'Ready in ${hoursLabel(careHours ?? config.deliveryHoursStandard)}'
                              : 'Standard delivery · ${config.deliveryHoursStandard} hrs',
                      deliveryTime: _DeliveryTimeRow(
                        query: flowState.deliveryQuery(
                          careService: careService,
                          standardHours: config.deliveryHoursStandard,
                        ),
                      ),
                      onChangeSlot: () => context.push('/order/slots'),
                      onChangeAddress:
                          () => context.push('/order/address?return=1'),
                    ),

                    const SizedBox(height: 14),

                    // ── ORDER ITEMS (grouped by service) ──
                    _SectionTitle(
                      title:
                          flowState.isSkippingItems
                              ? 'OPTIONAL DETAILS'
                              : 'ORDER ITEMS',
                      action:
                          flowState.isSkippingItems
                              ? null
                              : 'Add items or services',
                      onAction: () => _openItems(flowState),
                    ),

                    // Skip-items flow: show a placeholder explaining the
                    // rider will count at pickup, plus a tap-target to add
                    // items now if the customer wants an exact estimate.
                    // A plain message about ironing (the level modal only
                    // opens on Confirm pickup).
                    // The "not included" card follows the admin's
                    // no-ironing reminder setting, like the modal.
                    if (careService != null &&
                        careService.hasCareLevels &&
                        (ironing != null || config.careNoIroningReminder))
                      _IroningNotice(
                        included: ironing != null,
                        levelName:
                            ironing == null
                                ? null
                                : flowState.careLevelFor(ironing)?.name,
                        willAsk: flowState.shouldAskCareLevel(
                          careService,
                          config.careLevelPrompt,
                        ),
                      ),
                    // Ironing level: always visible, tap to change.
                    if (ironing != null &&
                        flowState.careLevelFor(ironing) != null)
                      IroningLevelRow(
                        service: ironing,
                        level: flowState.careLevelFor(ironing)!,
                        lastTimeCode: flowState.lastTimeCareLevel,
                        onChange: () => _askIroningLevel(ironing),
                      ),

                    if (flowState.isSkippingItems && ironing != null)
                      _PickupCareCard(
                        service: ironing,
                        selected: pickupLevel,
                        standardHours: config.deliveryHoursStandard,
                        count: _clothesCount,
                        onCount: (v) {
                          setState(() => _clothesCount = v);
                          Analytics().track('pickup_clothes_estimate', {
                            'bucket': v.label,
                          });
                        },
                      ),

                    if (flowState.isSkippingItems)
                      _SendingCard(
                        selectedIds:
                            flowState.selectedServices.map((s) => s.id).toSet(),
                        onAddNow: () => _openItems(flowState),
                      ),

                    if (!flowState.isSkippingItems)
                      ...flowState.selectedServices
                          .where((service) {
                            return service.garmentTypes.any((g) {
                              final key = '${service.id}_${g.id}';
                              return (flowState.garmentCounts[key] ?? 0) > 0;
                            });
                          })
                          .map((service) {
                            final items =
                                service.garmentTypes.where((g) {
                                  final key = '${service.id}_${g.id}';
                                  return (flowState.garmentCounts[key] ?? 0) >
                                      0;
                                }).toList();

                            double serviceTotal = 0;
                            for (final g in items) {
                              final key = '${service.id}_${g.id}';
                              final qty = flowState.garmentCounts[key] ?? 0;
                              final basePrice = flowState.priceOf(service, g);
                              final treatmentId =
                                  flowState.treatmentSelections[key];
                              final treatment =
                                  treatmentId != null
                                      ? service.treatments
                                          .cast<dynamic>()
                                          .firstWhere(
                                            (t) => t.id == treatmentId,
                                            orElse: () => null,
                                          )
                                      : null;
                              final multiplier =
                                  treatment?.priceMultiplier ?? 1.0;
                              serviceTotal += basePrice * multiplier * qty;
                            }

                            return Container(
                              margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                              decoration: BoxDecoration(
                                color: context.colors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: context.colors.cardBorder,
                                  width: 0.5,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Service header
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: context.colors.primary.withOpacity(
                                        0.05,
                                      ),
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(14),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                flowState.careLevelFor(
                                                          service,
                                                        ) !=
                                                        null
                                                    ? '${service.label} · ${flowState.careLevelFor(service)!.name}'
                                                    : service.label,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: context.colors.primary,
                                                ),
                                              ),
                                              // What the level promises.
                                              if (carePromiseFor(
                                                    code:
                                                        flowState
                                                            .careLevelFor(
                                                              service,
                                                            )
                                                            ?.code,
                                                    turnaroundHours:
                                                        flowState
                                                            .careLevelFor(
                                                              service,
                                                            )
                                                            ?.turnaroundHours,
                                                  )
                                                  case final promise?)
                                                Text(
                                                  promise,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color:
                                                        context
                                                            .colors
                                                            .textSecondary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          '\u{20B9}${serviceTotal.toStringAsFixed(0)}',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: context.colors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Garment rows
                                  ...items.map((g) {
                                    final key = '${service.id}_${g.id}';
                                    final qty =
                                        flowState.garmentCounts[key] ?? 0;
                                    final basePrice = flowState.priceOf(
                                      service,
                                      g,
                                    );
                                    final treatmentId =
                                        flowState.treatmentSelections[key];
                                    final treatment =
                                        treatmentId != null
                                            ? service.treatments
                                                .cast<dynamic>()
                                                .firstWhere(
                                                  (t) => t.id == treatmentId,
                                                  orElse: () => null,
                                                )
                                            : null;
                                    final multiplier =
                                        treatment?.priceMultiplier ?? 1.0;
                                    final itemTotal =
                                        basePrice * multiplier * qty;
                                    final label =
                                        treatment != null
                                            ? '${g.name} (${treatment.name})'
                                            : g.name;

                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            '${qty}x ',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: context.colors.textPrimary,
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              label,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color:
                                                    context
                                                        .colors
                                                        .textSecondary,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '\u{20B9}${itemTotal.toStringAsFixed(0)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: context.colors.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                  const SizedBox(height: 4),
                                  if (flowState.upgradeTargetFor(service)
                                      case final target?)
                                    _UpgradeCard(
                                      cashbackOn: config.cashbackPercent > 0,
                                      target: target,
                                      extra: flowState.upgradeDifference(
                                        service,
                                        target,
                                      ),
                                      onUpgrade: () {
                                        Analytics()
                                            .track('care_level_upgraded', {
                                              'service_name': service.name,
                                              'from':
                                                  flowState
                                                      .careLevelFor(service)
                                                      ?.code,
                                              'to': target.code,
                                            });
                                        ref
                                            .read(
                                              createOrderFlowProvider.notifier,
                                            )
                                            .setCareLevel(
                                              service.id,
                                              target.code,
                                            );
                                      },
                                    ),
                                ],
                              ),
                            );
                          }),

                    // Care requests: one compact row, edited in a sheet.
                    Builder(
                      builder: (context) {
                        final care =
                            ref.watch(carePreferencesProvider).valueOrNull ??
                            const <String>[];
                        return _SummaryRow(
                          icon: Icons.tune_rounded,
                          title: 'Care requests',
                          value:
                              care.isEmpty
                                  ? 'None · optional'
                                  : care.join(' · '),
                          action: care.isEmpty ? 'Add' : 'Edit',
                          onTap: () => showCarePreferencesSheet(context, ref),
                        );
                      },
                    ),
                    const SizedBox(height: 14),

                    // ── PRICE BREAKDOWN ──
                    const _SectionTitle(title: 'PRICE BREAKDOWN'),

                    if (flowState.isSkippingItems)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.colors.primary.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: context.colors.primary,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: context.colors.textPrimary,
                              ),
                            ),
                            Text(
                              'To be calculated at pickup',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: context.colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (!flowState.isSkippingItems)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.colors.primary.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: context.colors.primary,
                            width: 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            _PriceRow(
                              label:
                                  'Subtotal (${flowState.totalItemCount} items)',
                              value:
                                  '\u{20B9}${(serverBill ? preview.itemsSubtotal : itemsSubtotal).toStringAsFixed(0)}',
                            ),
                            // Price offers are already in the subtotal; this
                            // line only shows how much they took off.
                            if (offerSaved > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label:
                                    'Offer prices (was \u{20B9}${flowState.listSubtotal.toStringAsFixed(0)})',
                                value:
                                    'You save \u{20B9}${offerSaved.toStringAsFixed(0)}',
                                valueColor: context.colors.green,
                              ),
                            ],
                            if (minOrderTopUp > 0.004) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'Minimum order top-up',
                                value:
                                    '+\u{20B9}${minOrderTopUp.toStringAsFixed(0)}',
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Orders start at \u{20B9}${billSubtotal.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            _PriceRow(
                              label: 'Delivery',
                              value: 'FREE',
                              valueColor: context.colors.green,
                            ),
                            // The server's bill decides: show the line
                            // whenever it gives the discount, even if the
                            // cached profile hasn't caught up with approval.
                            if (isStudentVerified || studentDiscount > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label:
                                    'Student discount (${config.studentDiscountPercent}%)',
                                value: studentDiscountLabel(
                                  discount: studentDiscount,
                                  hasCoupon: appliedCouponCode != null,
                                  awaitingCount: flowState.isSkippingItems,
                                ),
                                valueColor:
                                    studentDiscount > 0
                                        ? context.colors.green
                                        : context.colors.textSecondary,
                              ),
                            ],
                            if (adminDiscount > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'Special discount',
                                value:
                                    '-\u{20B9}${adminDiscount.toStringAsFixed(0)}',
                                valueColor: context.colors.green,
                              ),
                            ],
                            if (couponDiscount > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'Coupon ($appliedCouponCode)',
                                value:
                                    '-\u{20B9}${couponDiscount.toStringAsFixed(0)}',
                                valueColor: context.colors.green,
                              ),
                            ],
                            if (walletUsed > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'Pezvo Cash used',
                                value:
                                    '-\u{20B9}${walletUsed.toStringAsFixed(0)}',
                                valueColor: context.colors.green,
                              ),
                            ],
                            if (expressSelected) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'Express delivery \u{26A1}',
                                value:
                                    expressCharge > 0
                                        ? '+\u{20B9}${expressCharge.toStringAsFixed(0)}'
                                        : config.expressPriceLabel,
                                valueColor:
                                    expressCharge > 0
                                        ? null
                                        : context.colors.green,
                              ),
                            ],
                            if (urgentFee > 0) ...[
                              const SizedBox(height: 6),
                              _PriceRow(
                                label: 'ASAP pickup',
                                value:
                                    '+\u{20B9}${urgentFee.toStringAsFixed(0)}',
                              ),
                            ],
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.only(top: 8),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(
                                    color: context.colors.border,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    walletUsed > 0 ? 'To pay' : 'Total',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: context.colors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '\u{20B9}${toPay.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: context.colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (youSave >= 1) ...[
                              const SizedBox(height: 6),
                              Text(
                                'You save \u{20B9}${youSave.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.colors.green,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                    // ── COUPON, right under the bill so it's easy to find (Swiggy/Zomato-style accordion) ──
                    // Shown for BOTH exact-estimate and skip-count orders. On
                    // skip-count bookings the coupon is recorded and applied by
                    // the backend to the final bill once the rider counts items.
                    const SizedBox(height: 12),
                    // Offer minimum not met yet: "Add ₹X more to use CODE".
                    UnlockBar(
                      subtotal: subtotal,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    ),
                    if (offerChoice)
                      OfferChoiceCard(
                        studentPercent: config.studentDiscountPercent,
                        couponCode: flowState.couponCode!,
                        couponChosen: flowState.couponOverStudent,
                        awaitingCount: flowState.isSkippingItems,
                        studentSaves: studentSaves,
                        couponSaves: couponSaves,
                        couponDescription: choiceOffer?.describe(),
                        couponError: couponError,
                        onChoose: (coupon) {
                          ref
                              .read(createOrderFlowProvider.notifier)
                              .chooseCouponOverStudent(coupon);
                          Analytics().track('offer_choice', {
                            'choice': coupon ? 'coupon' : 'student',
                            'code': flowState.couponCode,
                          });
                        },
                        onRemoveCoupon: () {
                          ref
                              .read(createOrderFlowProvider.notifier)
                              .setCouponCode(null);
                          _couponController.clear();
                        },
                      )
                    else
                      _CouponAccordion(
                        controller: _couponController,
                        autoAppliedCode: _autoAppliedCode,
                        walletBalance: walletBalance,
                        walletOn: walletActive && !flowState.isSkippingItems,
                        exclusive: exclusive,
                        student: isStudentVerified,
                      ),
                    const SizedBox(height: 12),

                    // ── PEZVO CASH (on by default) ──
                    _WalletRow(
                      used: walletUsed,
                      cap: walletCap,
                      blockedBy: walletBlocked ? appliedCouponCode : null,
                    ),

                    // Minimum-order note (config-driven) for skip-count orders.
                    if (flowState.isSkippingItems && config.minOrderValue > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                        child: Text(
                          'Minimum order \u{20B9}${config.minOrderValue.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ),

                    const SizedBox(height: 14),

                    // ── BACK AFTER DELIVERY: cashback + golden hour (₹) ──
                    if (cashbackToEarn > 0 || goldenHourRupees > 0) ...[
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.gold.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.gold.withValues(alpha: .4),
                          ),
                        ),
                        child: Row(
                          children: [
                            const GoldCoin(size: 26),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "You'll get \u{20B9}${cashbackToEarn + goldenHourRupees} back after delivery",
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: context.colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                          if (cashbackToEarn > 0)
                                            '${_pctLabel(cashbackPct)} cashback${cashbackMultiplier > 1.001 ? ' × ${_multLabel(cashbackMultiplier)} care bonus' : ''}: \u{20B9}$cashbackToEarn',
                                          if (goldenHourRupees > 0)
                                            'Golden hour bonus: \u{20B9}$goldenHourRupees',
                                        ].join(' · ') +
                                        '. Added to your Pezvo Cash.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Care promise (web admin → Settings).
                    const CarePromiseSeal(
                      margin: EdgeInsets.fromLTRB(14, 4, 14, 0),
                    ),
                    const SizedBox(height: 60),
                  ],
                ),
              ),
            ),

            // ── CARE & SERVICE TERMS CONSENT ──
            _buildTermsConsent(
              needsConsent: needsConsent,
              title: careTermsTitle,
              body: careTermsText,
            ),

            // ── BOTTOM PAYMENT BAR ──
            _PaymentBar(
              total: toPay,
              isReady: isReady,
              isBusy: isBusy,
              missingSlot: missingSlot,
              missingAddress: missingAddress,
              isAwaitingCount: flowState.isSkippingItems,
              careLevelName: pickupLevel?.name,
              careSummary: _careSummary(
                level: careLevelForDelivery,
                service:
                    flowState.isSkippingItems
                        ? careService
                        : flowState.careServicesInCart
                            .where((s) => flowState.careLevelFor(s) != null)
                            .firstOrNull,
                hours: careHours ?? config.deliveryHoursStandard,
              ),
              showChangeAtDoor:
                  pickupLevel != null ||
                  flowState.careServicesInCart.isNotEmpty,
              onPayCash: () => _placeOrder(toPay),
              onSelectSlot: () => context.push('/order/slots'),
              onSelectAddress: () => context.push('/order/address'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Skip items placeholder card ─────────────────────────────────────────────

/// One compact tappable row in a card: icon, title, current value and an
/// action word ("Add" / "Edit"). Used for optional extras on the summary so
/// they don't take over the screen.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.action,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String value;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Semantics(
            button: true,
            label: '$title: $value. $action',
            excludeSemantics: true,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.cardBorder, width: 0.5),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: c.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: onTap,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(56, 44),
                      foregroundColor: c.primary,
                    ),
                    child: Text(
                      action,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "What are you sending?" on a count-at-pickup booking, as one compact row.
/// Tapping opens a sheet with the service chips. Optional: the choice only
/// tells the rider what to expect (sent as a "Sending:" note).
class _SendingCard extends ConsumerWidget {
  final Set<String> selectedIds;
  final VoidCallback onAddNow;

  const _SendingCard({required this.selectedIds, required this.onAddNow});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names =
        ref
            .watch(createOrderFlowProvider)
            .selectedServices
            .map((s) => s.label)
            .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          _SummaryRow(
            icon: Icons.checklist_rounded,
            title: 'What are you sending?',
            value: names.isEmpty ? 'Not sure · optional' : names.join(', '),
            action: names.isEmpty ? 'Choose' : 'Change',
            onTap:
                () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  backgroundColor: context.colors.surface,
                  builder: (_) => _SendingSheet(onSeePrices: onAddNow),
                ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: _AddItemsButton(
              label: 'Add items · see the exact price',
              onTap: onAddNow,
            ),
          ),
        ],
      ),
    );
  }
}

class _SendingSheet extends ConsumerWidget {
  const _SendingSheet({required this.onSeePrices});
  final VoidCallback onSeePrices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final services =
        (ref.watch(bookableServicesProvider).valueOrNull ?? const [])
            .where((s) => s.isActive)
            .toList();
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final flow = ref.watch(createOrderFlowProvider);
    final selectedIds = flow.selectedServices.map((s) => s.id).toSet();

    Widget chip(String label, bool on, VoidCallback onTap) => FilterChip(
      label: Text(label),
      selected: on,
      showCheckmark: true,
      onSelected: (_) => onTap(),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
        color: on ? c.primary : c.textPrimary,
      ),
      checkmarkColor: c.primary,
      selectedColor: c.primary.withValues(alpha: 0.12),
      backgroundColor: c.surface,
      side: BorderSide(color: on ? c.primary : c.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What are you sending?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Optional. The rider counts everything at your door; this just '
              'helps them come prepared.',
              style: TextStyle(
                fontSize: 13,
                color: c.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final s in services)
                  chip(s.label, selectedIds.contains(s.id), () {
                    notifier.toggleService(s);
                  }),
                chip('Not sure', selectedIds.isEmpty, () {
                  for (final s in [...flow.selectedServices]) {
                    notifier.removeService(s);
                  }
                }),
              ],
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onSeePrices();
              },
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: const Text('See prices and add items'),
              style: TextButton.styleFrom(
                foregroundColor: c.primary,
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Student discount or coupon ──────────────────────────────────────────────

/// One offer per order. A verified student who adds a coupon picks which one
/// this order uses; the student discount stays on until they switch. Shows
/// what each saves on this bill (from the server), or on rider-count orders
/// (no bill yet) what each will take off.
class OfferChoiceCard extends StatelessWidget {
  const OfferChoiceCard({
    super.key,
    required this.studentPercent,
    required this.couponCode,
    required this.couponChosen,
    required this.awaitingCount,
    required this.onChoose,
    required this.onRemoveCoupon,
    this.studentSaves,
    this.couponSaves,
    this.couponDescription,
    this.couponError,
  });

  final int studentPercent;
  final String couponCode;

  /// True: the coupon is applied. False: the student discount is.
  final bool couponChosen;

  /// Rider-count order: the bill is worked out at pickup.
  final bool awaitingCount;
  final double? studentSaves;
  final double? couponSaves;

  /// "10% off · min ₹299", when the code is one of ours we can describe.
  final String? couponDescription;

  /// Why the coupon can't be used on this order (server's words).
  final String? couponError;
  final ValueChanged<bool> onChoose;
  final VoidCallback onRemoveCoupon;

  static String _rs(double v) => '\u{20B9}${v.toStringAsFixed(0)}';

  @override
  Widget build(BuildContext context) {
    final studentText =
        awaitingCount
            ? '$studentPercent% off your bill after the count'
            : studentSaves == null
            ? '$studentPercent% off'
            : 'saves ${_rs(studentSaves!)}';
    final couponText =
        couponError != null
            ? 'Can\u2019t be used: $couponError'
            : awaitingCount || couponSaves == null
            ? (couponDescription == null
                ? 'Taken off your bill'
                : '$couponDescription${awaitingCount ? ', after the count' : ''}')
            : 'saves ${_rs(couponSaves!)}';

    // Nudge when the other option saves more on this bill.
    String? better;
    if (!awaitingCount &&
        couponError == null &&
        studentSaves != null &&
        couponSaves != null) {
      final diff =
          couponChosen
              ? studentSaves! - couponSaves!
              : couponSaves! - studentSaves!;
      if (diff >= 1) {
        better =
            couponChosen
                ? 'Student discount saves ${_rs(diff)} more'
                : '$couponCode saves ${_rs(diff)} more';
      }
    }

    Widget option({
      required Key key,
      required bool selected,
      required String title,
      required String detail,
      required bool enabled,
      required VoidCallback onTap,
      bool error = false,
    }) {
      final c = context.colors;
      return InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: selected || !enabled ? null : onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: selected ? c.green.withOpacity(0.08) : Colors.transparent,
            border: Border.all(
              color: selected ? c.green : c.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? c.green : c.textHint,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: enabled ? c.textPrimary : c.textHint,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 11.5,
                        color:
                            error
                                ? c.amber
                                : selected
                                ? c.green
                                : c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.green,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Applied',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final canSwitch = couponChosen || couponError == null;
    return Container(
      key: const Key('offer-choice'),
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.local_offer_rounded,
                size: 18,
                color: context.colors.green,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose your offer',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    Text(
                      'One offer per order',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (canSwitch)
                TextButton(
                  key: const Key('offer-switch'),
                  onPressed: () => onChoose(!couponChosen),
                  child: const Text('Switch'),
                ),
              IconButton(
                key: const Key('offer-remove-coupon'),
                tooltip: 'Remove $couponCode',
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: context.colors.textHint,
                ),
                onPressed: onRemoveCoupon,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              children: [
                option(
                  key: const Key('offer-student'),
                  selected: !couponChosen,
                  title: 'Student discount $studentPercent%',
                  detail: studentText,
                  enabled: true,
                  onTap: () => onChoose(false),
                ),
                const SizedBox(height: 6),
                option(
                  key: const Key('offer-coupon'),
                  selected: couponChosen,
                  title: 'Coupon $couponCode',
                  detail: couponText,
                  enabled: couponChosen || couponError == null,
                  error: couponError != null,
                  onTap: () => onChoose(true),
                ),
                if (better != null) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      better,
                      key: const Key('offer-better'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.colors.amber,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Coupon accordion ────────────────────────────────────────────────────────

class _CouponAccordion extends ConsumerStatefulWidget {
  final TextEditingController controller;
  const _CouponAccordion({
    required this.controller,
    this.autoAppliedCode,
    this.walletBalance = 0,
    this.walletOn = false,
    this.exclusive = true,
    this.student = false,
  });
  final String? autoAppliedCode;

  /// Verified student: a new code doesn't replace the student discount until
  /// they choose it (see [OfferChoiceCard]), so the wallet isn't parked here.
  final bool student;

  /// Customer's wallet balance, and whether it's paying this bill.
  final double walletBalance;
  final bool walletOn;

  /// Coupon OR wallet (admin setting). Off: the coupon comes off first and
  /// the wallet pays the rest, so a coupon keeps money in the wallet.
  final bool exclusive;

  @override
  ConsumerState<_CouponAccordion> createState() => _CouponAccordionState();
}

class _CouponAccordionState extends ConsumerState<_CouponAccordion> {
  bool _expanded = false;

  void _apply(String code) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return;
    ref.read(createOrderFlowProvider.notifier).setCouponCode(trimmed);
    Analytics().track('coupon_applied', {'source': 'typed'});
    FocusScope.of(context).unfocus();
    _parkWallet(trimmed.toUpperCase());
  }

  /// Coupon OR wallet: applying a coupon switches the wallet off and says
  /// so. The balance isn't lost; it's kept for the next order.
  void _parkWallet(String code) {
    if (!widget.exclusive || !widget.walletOn || widget.student) return;
    ref.read(createOrderFlowProvider.notifier).setUseWallet(false);
    Analytics().track('wallet_parked_for_coupon', {'code': code});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            '$code applied. Your Pezvo Cash ${rupees(widget.walletBalance)} '
            'is saved for your next order.',
          ),
        ),
      );
  }

  /// Bill the coupon is taken from (before student), or null when
  /// the bill isn't known yet (count at pickup).
  double? _base() {
    final flowState = ref.watch(createOrderFlowProvider);
    if (flowState.isSkippingItems) return null;
    final config = ref.watch(appConfigProvider);
    final subtotal = flowState.billSubtotal(
      minOrderValue: config.minOrderValue,
    );
    // Bill a coupon works on: no student discount (a coupon replaces it).
    return subtotal.clamp(0.0, double.infinity).toDouble();
  }

  /// How much of a saving stays in the wallet instead of coming off cash.
  double _keptInWallet(double base, double disc) {
    if (widget.exclusive || !widget.walletOn) return 0;
    final w = widget.walletBalance;
    if (w <= 0) return 0;
    final before = w < base ? w : base;
    final after = w < base - disc ? w : base - disc;
    return before - after;
  }

  Widget _card({required Widget child}) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.border),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final appliedCode = ref.watch(
      createOrderFlowProvider.select((s) => s.couponCode),
    );
    final couponsAsync = ref.watch(couponsProvider);

    // ── Applied state ──
    if (appliedCode != null) {
      final applied = _resolveOffer(
        appliedCode,
        couponsAsync.valueOrNull ?? const <CouponModel>[],
        ref.watch(activePromosProvider).valueOrNull ?? const <ActivePromo>[],
      );
      final minText =
          applied != null && applied.min > 0
              ? ' (min \u{20B9}${applied.min.toInt()})'
              : '';

      // Work out the subtitle. On item-orders the bill is known, so we show the
      // actual saving (or a "spend ₹X more" hint if under the minimum). On
      // skip-count orders the bill is unknown, so we say it applies at pickup.
      final flowState = ref.watch(createOrderFlowProvider);
      String subtitle = 'Will apply to your final bill$minText';
      Color subtitleColor = context.colors.textSecondary;
      if (!flowState.isSkippingItems && applied != null) {
        final config = ref.watch(appConfigProvider);
        final subtotal = flowState.billSubtotal(
          minOrderValue: config.minOrderValue,
        );
        // A coupon replaces the student discount (one offer per order).
        final base = subtotal.clamp(0.0, double.infinity);
        if (subtotal >= applied.min) {
          final disc = applied.discountFor(base.toDouble(), subtotal);
          if (disc > 0) {
            final kept = _keptInWallet(base.toDouble(), disc);
            subtitle =
                kept >= disc - 0.01 && kept > 0
                    ? 'You save \u{20B9}${disc.toStringAsFixed(0)} · it stays in your Pezvo Cash'
                    : widget.exclusive && widget.walletBalance > 0
                    ? 'You save \u{20B9}${disc.toStringAsFixed(0)} · Pezvo Cash saved for later'
                    : 'You save \u{20B9}${disc.toStringAsFixed(0)} on this order';
            subtitleColor = context.colors.green;
          } else {
            subtitle = 'Applied to your order';
          }
        } else {
          final need = (applied.min - subtotal).ceil();
          subtitle =
              'Add \u{20B9}$need more to use this coupon (min \u{20B9}${applied.min.toInt()})';
          subtitleColor = context.colors.amber;
        }
      }

      return _card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Row(
            children: [
              Icon(
                Icons.local_offer_rounded,
                color: context.colors.green,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.autoAppliedCode != null &&
                        widget.autoAppliedCode!.toUpperCase() ==
                            appliedCode.toUpperCase())
                      Text(
                        'Best coupon for this order',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accent,
                        ),
                      ),
                    Text(
                      '$appliedCode applied',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11, color: subtitleColor),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: context.colors.textHint,
                ),
                onPressed: () {
                  ref
                      .read(createOrderFlowProvider.notifier)
                      .setCouponCode(null);
                  widget.controller.clear();
                },
              ),
            ],
          ),
        ),
      );
    }

    // ── Collapsed / expanded accordion ──
    // Everything the customer can use: their own unused coupons plus the
    // public offers (PEZVO20, banner codes…), as on the Offers screen.
    final now = DateTime.now();
    final usable =
        (couponsAsync.valueOrNull ?? const <CouponModel>[])
            .where((c) => !c.isUsed && c.expiresAt.isAfter(now))
            .toList();
    final promos =
        (ref.watch(activePromosProvider).valueOrNull ?? const <ActivePromo>[])
            .where((p) => !usable.any((c) => c.code == p.code))
            .toList();
    final count = usable.length + promos.length;

    // Best saving the customer could get right now, for a one-tap nudge.
    final base = _base();
    String? bestCode;
    double bestDisc = 0;
    if (base != null) {
      final allPromos =
          ref.watch(activePromosProvider).valueOrNull ?? const <ActivePromo>[];
      for (final code in [
        ...usable.map((c) => c.code),
        ...promos.map((p) => p.code),
      ]) {
        final d =
            _resolveOffer(
              code,
              usable,
              allPromos,
            )?.discountFor(base, ref.watch(createOrderFlowProvider).subtotal) ??
            0;
        if (d > bestDisc) {
          bestDisc = d;
          bestCode = code;
        }
      }
    }
    final walletOn = widget.walletOn && widget.walletBalance > 0;
    return _card(
      child: Column(
        children: [
          // Header
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.local_offer_outlined,
                    size: 18,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Apply coupon',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        if (count > 0)
                          Text(
                            '$count ${count == 1 ? 'offer' : 'offers'} available',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: context.colors.textHint,
                  ),
                ],
              ),
            ),
          ),
          if (bestCode != null && bestDisc >= 1)
            _CouponNudge(
              code: bestCode,
              saving: bestDisc,
              walletOn: walletOn,
              exclusive: widget.exclusive,
              keptInWallet:
                  walletOn && _keptInWallet(base!, bestDisc) >= bestDisc - 0.01,
              onApply: () {
                ref
                    .read(createOrderFlowProvider.notifier)
                    .setCouponCode(bestCode);
                Analytics().track('coupon_applied', {
                  'code': bestCode,
                  'source': 'nudge',
                  'wallet_on': walletOn,
                });
                _parkWallet(bestCode!);
              },
            ),
          if (_expanded) ...[
            Divider(height: 1, color: context.colors.border),
            couponsAsync.when(
              loading:
                  () => const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: AppLoader(size: 20, strokeWidth: 2)),
                  ),
              error:
                  (_, __) => Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      "Couldn't load your coupons.",
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
              data: (_) {
                if (count == 0) {
                  return Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'No offers available right now.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final c in usable)
                      _CouponRow(
                        code: c.code,
                        headline: c.displayValue,
                        line:
                            c.minOrderAmount > 0
                                ? 'Your coupon · min order \u{20B9}${c.minOrderAmount.toInt()}'
                                : 'Your coupon',
                        applied: appliedCode == c.code,
                        onApply: () => _apply(c.code),
                      ),
                    for (final p in promos)
                      _CouponRow(
                        code: p.code,
                        headline: p.headline,
                        line: [
                          if (p.title.isNotEmpty) p.title,
                          if (p.minOrderAmount > 0)
                            'min \u{20B9}${p.minOrderAmount.toInt()}',
                          if (p.maxDiscountAmount != null)
                            'up to \u{20B9}${p.maxDiscountAmount!.toInt()}',
                        ].join(' · '),
                        applied: appliedCode == p.code,
                        onApply: () => _apply(p.code),
                      ),
                  ],
                );
              },
            ),
            // Manual code entry for codes not in the list.
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        hintText: 'Have another code?',
                        isDense: true,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  _ApplyPill(onTap: () => _apply(widget.controller.text)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CouponRow extends StatelessWidget {
  final String code, headline, line;
  final bool applied;
  final VoidCallback onApply;
  const _CouponRow({
    required this.code,
    required this.headline,
    required this.line,
    required this.applied,
    required this.onApply,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        code,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        headline,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (line.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    line,
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          if (applied)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: GoldTones.text(context),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Applied',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: GoldTones.text(context),
                    ),
                  ),
                ],
              ),
            )
          else
            _ApplyPill(onTap: onApply),
        ],
      ),
    );
  }
}

/// A clearly-tappable coral pill used for applying coupons. Plain text buttons
/// were being mistaken for disabled labels, so this gives APPLY real button
/// chrome (filled accent, white bold label, ink ripple).
/// Gold strip under "Apply coupon": the best saving with one-tap Apply.
/// When the wallet is on it explains that both work together.
class _CouponNudge extends StatelessWidget {
  const _CouponNudge({
    required this.code,
    required this.saving,
    required this.walletOn,
    required this.keptInWallet,
    required this.onApply,
    this.exclusive = true,
  });
  final String code;
  final double saving;
  final bool walletOn, keptInWallet, exclusive;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final amount = '\u{20B9}${saving.toStringAsFixed(0)}';
    final line =
        !walletOn
            ? 'Tap apply to take it off your bill'
            : exclusive
            ? 'Use it instead of Pezvo Cash. Your Pezvo Cash is saved for later'
            : keptInWallet
            ? 'Works with Pezvo Cash. $amount stays in your Pezvo Cash'
            : 'Works with Pezvo Cash. Pezvo Cash pays the rest';
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.gold.withValues(alpha: .6)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.savings_outlined,
            size: 20,
            color: GoldTones.text(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Save $amount with $code',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: GoldTones.text(context),
                  ),
                ),
                Text(
                  line,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          _ApplyPill(onTap: onApply),
        ],
      ),
    );
  }
}

class _ApplyPill extends StatelessWidget {
  final VoidCallback onTap;
  const _ApplyPill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Material(
        color: context.colors.accent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            child: Text(
              'APPLY',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Missing items banner ────────────────────────────────────────────────────

class _MissingItemsBanner extends StatelessWidget {
  final bool missingSlot;
  final bool missingAddress;
  final VoidCallback onSelectSlot;
  final VoidCallback onSelectAddress;

  const _MissingItemsBanner({
    required this.missingSlot,
    required this.missingAddress,
    required this.onSelectSlot,
    required this.onSelectAddress,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.amber.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.colors.amber.withOpacity(0.4),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('\u{26A0}\u{FE0F}', style: TextStyle(fontSize: 14)),
              SizedBox(width: 6),
              Text(
                'Complete before placing order',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (missingSlot)
            GestureDetector(
              onTap: onSelectSlot,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: context.colors.amber.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Center(
                        child: Text(
                          '\u{1F4C5}',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Select a pickup slot',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.amber,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 12,
                      color: context.colors.amber,
                    ),
                  ],
                ),
              ),
            ),
          if (missingAddress)
            GestureDetector(
              onTap: onSelectAddress,
              child: Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: context.colors.amber.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Center(
                      child: Text('\u{1F4CD}', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Select a delivery address',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.amber,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 12,
                    color: context.colors.amber,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Section title ───────────────────────────────────────────────────────────

class _SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const _SectionTitle({required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final label = Text(
      title,
      style: TextStyle(
        color: context.colors.textHint,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
      ),
    );
    if (action == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: label,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        children: [
          Expanded(child: label),
          Padding(
            padding: const EdgeInsets.only(right: 10, bottom: 6),
            child: _AddItemsButton(
              label: action!,
              onTap: onAction ?? () {},
              compact: true,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Care & Service Terms bullet ─────────────────────────────────────────────

class _TermsBullet extends StatelessWidget {
  final String line;
  const _TermsBullet({required this.line});

  @override
  Widget build(BuildContext context) {
    // "Heading: rest" → bold the part before the first colon as a small heading.
    final colon = line.indexOf(':');
    final hasHeading = colon > 0 && colon < line.length - 1;
    final heading = hasHeading ? line.substring(0, colon).trim() : null;
    final rest = hasHeading ? line.substring(colon + 1).trim() : line;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 8),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: context.colors.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: context.colors.textSecondary,
              ),
              children: [
                if (heading != null)
                  TextSpan(
                    text: '$heading: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                TextSpan(text: rest),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Price row ───────────────────────────────────────────────────────────────

class _PriceRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _PriceRow({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: valueColor ?? context.colors.textPrimary,
          ),
        ),
      ],
    );
  }
}

// ─── Payment bar ─────────────────────────────────────────────────────────────

/// "Premium: Steam press, Crisp collar & cuffs, … · Ready in 48 hrs" for the
/// chosen level, from the catalogue's features (benefits on older servers).
String? _careSummary({
  required CareLevelModel? level,
  required ServiceModel? service,
  required int hours,
}) {
  if (level == null) return null;
  final features =
      service == null
          ? level.features
          : resolvedFeatures(level, service.sortedCareLevels);
  final included = [
    for (final f in features)
      if (f.included) f.label,
  ];
  final what = included.isNotEmpty ? included.join(', ') : level.benefits;
  return [
    what.isEmpty ? 'Ironing · ${level.name}' : 'Ironing · ${level.name}: $what',
    'Ready in ${hoursLabel(hours)}',
  ].join(' · ');
}

class _PaymentBar extends StatelessWidget {
  final double total;
  final bool isReady, isBusy, missingSlot, missingAddress, isAwaitingCount;
  // Level chosen for a booking without items ("Confirm pickup · Premium").
  final String? careLevelName;
  // What the chosen level includes and its turnaround (see _careSummary).
  final String? careSummary;
  // "You can change the level at the door…" when a care level applies.
  final bool showChangeAtDoor;
  final VoidCallback onPayCash, onSelectSlot, onSelectAddress;
  const _PaymentBar({
    this.careLevelName,
    this.careSummary,
    this.showChangeAtDoor = false,
    required this.total,
    required this.isReady,
    required this.isBusy,
    required this.missingSlot,
    required this.missingAddress,
    required this.isAwaitingCount,
    required this.onPayCash,
    required this.onSelectSlot,
    required this.onSelectAddress,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (careSummary != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  careSummary!,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
            if (showChangeAtDoor)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  'You can change the level at the door before the rider counts.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            // Helper line sits above the button so the bar stays short.
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                isAwaitingCount
                    ? 'Pay after your items and price are confirmed'
                    : 'Estimated ₹${total.toStringAsFixed(0)} · confirmed after inspection',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
            if (!isReady && !isBusy)
              TextButton(
                onPressed: missingSlot ? onSelectSlot : onSelectAddress,
                child: Text(
                  missingSlot
                      ? 'Choose a pickup time to continue'
                      : 'Choose an address to continue',
                ),
              ),
            FilledButton.icon(
              onPressed: isReady && !isBusy ? onPayCash : null,
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(
                isBusy
                    ? 'Booking your pickup…'
                    : careLevelName != null
                    ? 'Confirm pickup · $careLevelName'
                    : 'Confirm pickup',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Today · 4–6 PM", "Tomorrow · 8–10 AM" or "Thu 3 Dec · 6–8 PM".
String _slotHeadline(String date, SlotModel slot) =>
    friendlySlot(date, slot.startTime, slot.endTime);

// ─── Pickup details ──────────────────────────────────────────────────────────

class _PickupDetailsCard extends StatelessWidget {
  final String? slotLabel;
  final String? addressLabel;
  final IconData addressIcon;
  final String deliveryLabel;
  final VoidCallback onChangeSlot;
  final VoidCallback onChangeAddress;
  // Optional "Delivery time" row (hidden when there's nothing to show).
  final Widget? deliveryTime;

  const _PickupDetailsCard({
    required this.slotLabel,
    required this.addressLabel,
    required this.addressIcon,
    required this.deliveryLabel,
    this.deliveryTime,
    required this.onChangeSlot,
    required this.onChangeAddress,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final missing = slotLabel == null || addressLabel == null;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: missing ? c.amber : c.cardBorder,
          width: missing ? 1.5 : 0.5,
        ),
      ),
      child: Column(
        children: [
          _PickupRow(
            icon: Icons.schedule_rounded,
            label: 'Pickup time',
            value: slotLabel ?? 'Choose a pickup time',
            missing: slotLabel == null,
            action: slotLabel == null ? 'Choose' : 'Change',
            onTap: onChangeSlot,
          ),
          Divider(height: 1, thickness: 0.5, color: c.cardBorder, indent: 50),
          _PickupRow(
            icon: addressIcon,
            label: 'Pickup address',
            value: addressLabel ?? 'Add a pickup address',
            missing: addressLabel == null,
            action: addressLabel == null ? 'Add' : 'Change',
            onTap: onChangeAddress,
            footnote: addressLabel == null ? null : 'or add a new address',
          ),
          if (deliveryTime != null) deliveryTime!,
          Divider(height: 1, thickness: 0.5, color: c.cardBorder, indent: 50),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  size: 20,
                  color: c.textSecondary,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    deliveryLabel,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Delivery time" row of the pickup card: fetches the delivery windows for
/// this booking, pre-selects the server's "Earliest available" one and lets
/// the customer pick another. Hidden (and nothing is sent) when the windows
/// can't be loaded or none are offered.
class _DeliveryTimeRow extends ConsumerWidget {
  final DeliveryOptionsQuery? query;
  const _DeliveryTimeRow({required this.query});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query;
    final notifier = ref.read(createOrderFlowProvider.notifier);
    if (q == null) return const SizedBox.shrink();
    final flow = ref.watch(createOrderFlowProvider);
    final async = ref.watch(bookingDeliveryOptionsProvider(q));
    final c = context.colors;

    void sync(void Function() change) =>
        WidgetsBinding.instance.addPostFrameCallback((_) => change());

    if (async.hasError && !async.isLoading) {
      sync(notifier.clearDeliveryChoice);
      return const SizedBox.shrink();
    }
    final options = async.valueOrNull;
    if (options == null) {
      return Column(
        children: [
          Divider(height: 1, thickness: 0.5, color: c.cardBorder, indent: 50),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Row(
              children: [
                Icon(Icons.event_available_rounded, size: 20, color: c.primary),
                const SizedBox(width: 16),
                Text(
                  'Finding the earliest delivery time\u2026',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final choice = resolveDeliveryChoice(
      options,
      current: flow.deliveryChoice,
      userPicked: flow.deliveryPicked,
    );
    if (choice == null) {
      sync(notifier.clearDeliveryChoice);
      return const SizedBox.shrink();
    }
    if (flow.deliveryChoiceFor(q) != choice) {
      sync(
        () => notifier.setDeliveryChoice(
          choice,
          query: q,
          // A picked window that's no longer offered falls back to the
          // suggestion, which the customer hasn't picked.
          userPicked: flow.deliveryPicked && choice == flow.deliveryChoice,
        ),
      );
    }
    return Column(
      children: [
        Divider(height: 1, thickness: 0.5, color: c.cardBorder, indent: 50),
        _PickupRow(
          icon: Icons.event_available_rounded,
          label: 'Delivery time',
          value: choice.displayLabel(),
          missing: false,
          action: 'Change',
          footnote: choice.isEarliest ? 'Earliest available' : null,
          onTap: () async {
            final picked = await showBookingDeliveryPicker(
              context,
              options: options,
              current: choice,
            );
            if (picked == null) return;
            notifier.setDeliveryChoice(picked, query: q, userPicked: true);
          },
        ),
      ],
    );
  }
}

class _PickupRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool missing;
  final String action;
  final VoidCallback onTap;
  final String? footnote;

  const _PickupRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.missing,
    required this.action,
    required this.onTap,
    this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: '$label: $value. $action',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: missing ? c.amber : c.primary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: missing ? c.amber : c.textPrimary,
                        ),
                      ),
                      if (footnote != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          footnote!,
                          style: TextStyle(fontSize: 11, color: c.textHint),
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton(
                  onPressed: onTap,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 44),
                    foregroundColor: c.primary,
                  ),
                  child: Text(
                    action,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Use Pezvo Cash" on the summary (on by default; switch it off to save
/// it). Shown only when there's a balance.
/// For count-at-pickup orders the amount used is decided once the bill is
/// known (up to the balance), so we say "up to".
class _WalletRow extends ConsumerWidget {
  const _WalletRow({this.used = 0, this.cap, this.blockedBy});

  /// Most wallet money this order may use (admin limit); null = no limit.
  final double? cap;

  /// Coupon that parks the wallet (coupon OR wallet), if any.
  final String? blockedBy;

  /// Rupees taken from the wallet on this bill (0 on count-at-pickup).
  final double used;

  /// The per-order limit from admin (Settings → Rewards (₹)), e.g.
  /// "Up to ₹75 per order" or "Up to 20% of the bill, max ₹75 per order".
  /// Null when there's no limit.
  static String? limitText(AppConfigState cfg) {
    final pct = cfg.walletMaxPercentPerOrder;
    final max = cfg.walletMaxRupeesPerOrder;
    if (pct <= 0 && max <= 0) return null;
    if (pct > 0 && max > 0) {
      return 'Up to ${pct.toStringAsFixed(0)}% of the bill, max ${rupees(max)} per order';
    }
    if (pct > 0)
      return 'Up to ${pct.toStringAsFixed(0)}% of the bill per order';
    return 'Up to ${rupees(max)} per order';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balance =
        ref.watch(rewardsSummaryProvider).valueOrNull?.walletBalance ?? 0;
    if (balance <= 0) return const SizedBox.shrink();
    final c = context.colors;
    final on =
        ref.watch(createOrderFlowProvider.select((s) => s.useWallet)) &&
        blockedBy == null;
    final skip = ref.watch(
      createOrderFlowProvider.select((s) => s.isSkippingItems),
    );
    final limit = limitText(ref.watch(appConfigProvider));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: on ? AppColors.gold : c.cardBorder,
            width: on ? 1.2 : 0.5,
          ),
        ),
        child: Row(
          children: [
            const GoldCoin(size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Use Pezvo Cash',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    on
                        ? (skip
                            // Nothing is held now: the wallet is used on the
                            // final bill at pickup, from whatever is left then.
                            ? 'You have ${rupees(balance)} · used on your final bill after the rider counts'
                            : used > 0
                            ? '${rupees(used)} used on this bill · ${rupees(balance - used)} left for next orders'
                            : 'You have ${rupees(balance)}')
                        : blockedBy != null
                        ? '${rupees(balance)} saved for later · not used with a coupon'
                        : '${rupees(balance)} saved for later',
                    style: TextStyle(
                      fontSize: 12,
                      color: on ? GoldTones.text(context) : c.textSecondary,
                    ),
                  ),
                  if (on && limit != null && (skip || balance > used))
                    Text(
                      limit,
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                ],
              ),
            ),
            Switch.adaptive(
              value: on,
              onChanged: (v) {
                Analytics().track(v ? 'wallet_applied' : 'wallet_removed');
                final notifier = ref.read(createOrderFlowProvider.notifier);
                final code = blockedBy;
                if (v && code != null) {
                  // Coupon OR wallet: choosing the wallet takes the coupon
                  // off, with Undo to go back.
                  notifier
                    ..setCouponCode(null)
                    ..setUseWallet(true);
                  Analytics().track('coupon_removed_for_wallet', {
                    'code': code,
                  });
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text(
                          'Pezvo Cash on, $code removed. One order can use '
                          'a coupon or Pezvo Cash, not both.',
                        ),
                        action: SnackBarAction(
                          label: 'UNDO',
                          onPressed:
                              () =>
                                  notifier
                                    ..setUseWallet(false)
                                    ..setCouponCode(code),
                        ),
                      ),
                    );
                  return;
                }
                notifier.setUseWallet(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Clearly visible "+ Add items" button: teal outline, tinted fill, plus
/// icon in a filled circle.
class _AddItemsButton extends StatelessWidget {
  const _AddItemsButton({
    required this.label,
    required this.onTap,
    this.compact = false,
  });
  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final button = OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: c.primary,
        backgroundColor: c.primary.withValues(alpha: .07),
        side: BorderSide(color: c.primary, width: 1.4),
        minimumSize: Size(compact ? 0 : double.infinity, compact ? 38 : 48),
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(compact ? 20 : 14),
        ),
        textStyle: TextStyle(
          fontFamily: 'Rubik',
          fontSize: compact ? 13.5 : 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: compact ? 20 : 22,
            height: compact ? 20 : 22,
            decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
            child: Icon(
              Icons.add_rounded,
              size: compact ? 16 : 18,
              color: c.surface,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    return button;
  }
}

/// A code the customer applied: their own coupon or a public offer
/// (PEZVO20, banner codes…), with what's needed to price it like the server.
class _Offer {
  const _Offer(this.code, this.percent, this.value, this.min, this.max);
  final String code;
  final bool percent;
  final double value, min;
  final double? max;

  /// Same maths as the API (OrderService): % rounded to 2dp, capped at max;
  /// flat never more than the bill. The minimum is checked on the items
  /// total ([itemsTotal], defaults to [base]).
  double discountFor(double base, [double? itemsTotal]) {
    if ((itemsTotal ?? base) < min) return 0;
    var d =
        percent
            ? double.parse((base * value / 100).toStringAsFixed(2))
            : (value < base ? value : base);
    if (max != null && d > max!) d = max!;
    return d < 0 ? 0 : d;
  }

  /// "10% off (up to ₹100) · min ₹299" — for bills not known yet.
  String describe() {
    final what =
        percent
            ? '${_n(value)}% off${max != null ? ' (up to \u{20B9}${_n(max!)})' : ''}'
            : value > 0
            ? '\u{20B9}${_n(value)} off'
            : 'Free delivery';
    return min > 0 ? '$what \u00B7 min \u{20B9}${_n(min)}' : what;
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

_Offer? _resolveOffer(
  String code,
  List<CouponModel> coupons,
  List<ActivePromo> promos,
) {
  final up = code.toUpperCase();
  for (final c in coupons) {
    if (c.code.toUpperCase() == up) {
      if (c.type == '2' || c.type == 'FreeDelivery') {
        return _Offer(c.code, false, 0, c.minOrderAmount, null);
      }
      return _Offer(
        c.code,
        c.type == '0' || c.type == 'PercentDiscount',
        c.value,
        c.minOrderAmount,
        null,
      );
    }
  }
  for (final p in promos) {
    if (p.code.toUpperCase() == up) {
      return _Offer(
        p.code,
        p.type == 'PercentDiscount',
        p.value,
        p.minOrderAmount,
        p.maxDiscountAmount,
      );
    }
  }
  return null;
}

// ─── Care levels ─────────────────────────────────────────────────────────────

/// "1%" or "1.5%".
String _pctLabel(double p) =>
    p == p.roundToDouble()
        ? '${p.toStringAsFixed(0)}%'
        : '${p.toStringAsFixed(1)}%';

String _multLabel(double m) =>
    m == m.roundToDouble()
        ? '${m.toStringAsFixed(0)}×'
        : '${m.toStringAsFixed(1)}×';

/// Gold card under a service booked at a cheaper care level: "Make it
/// Premium for ₹49 more". One tap moves that service's lines to [target].
class _UpgradeCard extends StatelessWidget {
  const _UpgradeCard({
    required this.target,
    required this.extra,
    required this.onUpgrade,
    this.cashbackOn = true,
  });

  final CareLevelModel target;
  final double extra;
  final VoidCallback onUpgrade;
  final bool cashbackOn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Care level multiplier = more cashback; only worth saying when
    // cashback is on.
    final cashback = cashbackOn ? target.cashbackText : null;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: GoldTones.tint.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.gold.withValues(alpha: .7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Make it ${target.name} for ${rupees(extra)} more',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: GoldTones.deep,
            ),
          ),
          if (target.benefits.isNotEmpty || cashback != null) ...[
            const SizedBox(height: 3),
            Text(
              [
                if (target.benefits.isNotEmpty) target.benefits,
                if (cashback != null) '$cashback.',
              ].join(target.benefits.endsWith('.') ? ' ' : '. '),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: c.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: FilledButton(
              onPressed: onUpgrade,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: GoldTones.deep,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text('Upgrade all to ${target.name}'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Booking without items: one care level for the whole pickup (per-piece
/// rates on each card), plus an optional "About how many clothes?" for a
/// rough estimate. The rider counts at the door.
class _PickupCareCard extends StatelessWidget {
  const _PickupCareCard({
    required this.service,
    required this.selected,
    required this.standardHours,
    required this.count,
    required this.onCount,
  });

  final ServiceModel service;
  final CareLevelModel? selected;
  final int standardHours;
  final ClothesCount? count;
  final ValueChanged<ClothesCount> onCount;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final level = selected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.inventory_2_outlined, size: 18, color: c.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No need to count. The rider counts at your door and you '
                    'approve the bill.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: c.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 4),
          Text(
            'About how many clothes?',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ClothesCount>(
              segments: [
                for (final v in ClothesCount.values)
                  ButtonSegment(value: v, label: Text(v.label)),
              ],
              selected: {if (count != null) count!},
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: (set) {
                if (set.isNotEmpty) onCount(set.first);
              },
              // Brand teal when selected (not the Material default purple),
              // matching the app's other selected chips.
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: c.primary,
                selectedForegroundColor: Colors.white,
                foregroundColor: c.textPrimary,
                side: BorderSide(color: c.border),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            count != null && level != null
                ? 'Estimate ${estimateRange(count!, typicalPiecePrice(service, level))} '
                    'at ${level.name}. Final bill after the rider\'s count.'
                : 'Optional. Final bill after the rider\'s count.',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// One line at the top of the order details so nobody is unsure about
/// ironing: what level it will be, or that ironing isn't in this order.
class _IroningNotice extends StatelessWidget {
  const _IroningNotice({
    required this.included,
    this.levelName,
    this.willAsk = true,
  });

  final bool included;
  final String? levelName;

  /// The level modal still opens on Confirm pickup (admin care_level_prompt).
  final bool willAsk;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text =
        included
            ? 'Ironing in this order: ${levelName ?? 'choose a level'}. '
                'Care levels are for ironing only.'
                '${willAsk ? ' You\'ll confirm the level before booking.' : ''}'
            : 'Ironing is not included in this order. Your clothes come back '
                'cleaned as listed, not ironed.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: included ? c.primary.withValues(alpha: .08) : c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: included ? c.primary.withValues(alpha: .35) : c.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              included ? Icons.iron_outlined : Icons.info_outline,
              size: 20,
              color: c.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Back from login ─────────────────────────────────────────────────────────

/// True when the guest's pickup [slot] can no longer be booked: its start
/// time has passed, or the day's slots (from [fetch]) list it as full or
/// don't list it. If the slots can't be loaded it's kept (the server checks
/// again when the order is placed).
Future<bool> pickupSlotGone(
  SlotModel slot,
  Future<List<SlotModel>> Function(String date) fetch, {
  DateTime? now,
}) async {
  if (!slotStillAhead(slot.date, slot.startTime, now: now)) return true;
  try {
    final day = await fetch(slot.date);
    final match = day.where((s) => s.id == slot.id).firstOrNull;
    return match == null || !match.isSelectable;
  } catch (_) {
    return false;
  }
}

/// "Sat 10–12 is no longer available. Pick another time, everything else is
/// kept."
String slotGoneMessage(SlotModel slot) {
  final d = DateTime.tryParse(slot.date);
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final day = d == null ? '' : '${days[d.weekday - 1]} ';
  return '$day${slot.shortLabel} is no longer available. '
      'Pick another time, everything else is kept.';
}

class _WelcomeBackBanner extends StatelessWidget {
  const _WelcomeBackBanner({required this.firstName, required this.welcomeCash});

  final String firstName;

  /// Welcome Pezvo Cash actually in the wallet (0: don't mention it).
  final int welcomeCash;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.primary,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            firstName.isEmpty
                ? 'Welcome! Your booking is just as you left it.'
                : 'Welcome, $firstName! Your booking is just as you left it.',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          if (welcomeCash >= 1) ...[
            const SizedBox(height: 4),
            Text(
              '\u{20B9}$welcomeCash Pezvo Cash added',
              style: const TextStyle(
                color: Color(0xFFE2B877),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SlotGoneBanner extends StatelessWidget {
  const _SlotGoneBanner({required this.message, required this.onChooseTime});

  final String message;
  final VoidCallback onChooseTime;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: c.amber.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(color: c.textPrimary, fontSize: 13, height: 1.4),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onChooseTime,
              child: const Text('Choose time'),
            ),
          ),
        ],
      ),
    );
  }
}
