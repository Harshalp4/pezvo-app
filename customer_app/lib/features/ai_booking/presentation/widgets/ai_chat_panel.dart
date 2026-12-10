import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../../../core/constants/api_constants.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/services/callback_service.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../../../home/presentation/providers/rebook_provider.dart';
import '../../../orders/domain/models/address_model.dart';
import '../../../orders/domain/models/order_model.dart';
import '../../../orders/domain/models/slot_model.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../../orders/presentation/providers/order_provider.dart';
import '../../../rewards/domain/models/rewards_models.dart';
import '../../../rewards/presentation/providers/rewards_provider.dart';
import '../../../services/data/services_repository.dart';
import '../../../services/domain/models/garment_type_model.dart';
import '../../../services/domain/models/service_model.dart';
import '../../../services/presentation/widgets/care_level_compare.dart'
    show showIroningLevelSheet;
import '../../../services/presentation/widgets/care_level_picker.dart'
    show firstCareService;
import '../../../orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import '../../domain/models/ai_models.dart';
import '../providers/ai_booking_provider.dart';
import 'bubbles_face.dart';

/// The Book-with-AI conversation UI (chat + voice + photo + confirm hand-off).
/// Reused both as a full screen ([AiBookingScreen]) and inside the global
/// floating-bubble bottom sheet, so the behaviour is identical everywhere.
///
/// When [inSheet] is true, navigating away first dismisses the sheet so the
/// user lands cleanly on the booking flow.
class AiChatPanel extends ConsumerStatefulWidget {
  final bool inSheet;

  /// When true (e.g. opened by tapping the droplet), Bubbles starts listening
  /// immediately — one-tap-to-talk, no typing needed.
  final bool autoListen;

  /// The header droplet's mood is driven through this: the panel flips it to
  /// listening (mic on), thinking (parsing) or talking (replying) so the face
  /// reacts live to the conversation.
  final ValueNotifier<BubblesMode>? modeNotifier;

  const AiChatPanel({
    super.key,
    this.inSheet = false,
    this.autoListen = false,
    this.modeNotifier,
  });

  @override
  ConsumerState<AiChatPanel> createState() => _AiChatPanelState();
}

/// One line in the transcript.
class _Msg {
  final String? text;
  final bool fromMe;
  final ResolvedBooking? booking; // renders a confirm card
  final List<AiGarment>? garments; // renders a garment list (photo→order)
  final String? orderId; // set on a "booked!" message → renders a Track button
  final bool manual; // renders a "Request pickup manually" fallback button
  const _Msg({
    this.text,
    this.fromMe = false,
    this.booking,
    this.garments,
    this.orderId,
    this.manual = false,
  });
}

/// A counted garment line in the working booking (optional itemisation).
class _ItemLine {
  final GarmentTypeModel g;
  int count;
  _ItemLine(this.g, this.count);
}

class _AiChatPanelState extends ConsumerState<AiChatPanel> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final stt.SpeechToText _speech = stt.SpeechToText();

  late final List<_Msg> _msgs;
  bool _thinking = false;
  bool _listening = false;
  bool _speechReady = false;
  bool _micBusy = false; // re-entrancy guard around the native speech plugin
  bool _handingOff = false; // guards the confirm placement from double-taps

  // ── In-chat editable booking (single active confirm card) ──────────────────
  bool _bkActive = false;
  final List<ServiceModel> _bkServices = []; // multiple services allowed
  final List<_ItemLine> _bkItems = []; // optional itemised counts (voice/tap)
  SlotModel? _bkSlot;
  String? _bkSlotLabel, _bkDate;
  AddressModel? _bkAddress;
  String? _bkCoupon; // applied coupon/promo code (uppercased), null = none
  int _bkCoins = 0; // coins to redeem on this booking
  String?
  _editField; // 'service' | 'slot' | 'address' | 'items' | 'coupon' | 'coins' | null
  bool _loadingOptions = false;
  List<ServiceModel>? _svcOptions;
  List<SlotModel>? _slotOptions;
  List<AddressModel>? _addrOptions;
  List<CouponModel>? _couponOptions;
  int _coinBalance = 0;
  final _couponController = TextEditingController();

  // A booking is placeable with just a slot + address — the rider tags the
  // service and counts the items at pickup (service is optional).
  bool get _bkComplete => _bkSlot != null && _bkAddress != null;

  String get _serviceLabel =>
      _bkServices.isEmpty
          ? 'Tap to choose'
          : _bkServices.map((s) => '${s.emoji ?? '🧺'} ${s.name}').join(', ');

  String get _itemsLabel =>
      _bkItems.isEmpty
          ? 'Rider counts at pickup'
          : '${_bkItems.map((it) => '${it.count} ${it.g.name}').join(', ')} · ~₹${_itemsEstimate.round()}';

  String get _couponLabel => _bkCoupon == null ? 'Add a code' : _bkCoupon!;

  String get _coinsLabel =>
      _bkCoins <= 0
          ? 'Tap to redeem'
          : '$_bkCoins coins · −₹${_coinDiscountValue().round()}';

  // ── Coupon + coins discount math (all client-side, no AI, mirrors server) ──
  double _coinDiscountValue() =>
      _bkCoins * ref.read(appConfigProvider).coinValueRupees;

  /// Coins the customer may redeem here: capped at their balance and — once we
  /// have an item estimate — at the backend's max-redemption-% of the bill. For
  /// a rider-counts order (no estimate yet) we allow up to the balance and let
  /// the server cap it against the final bill at pickup.
  int _redeemableCoins() {
    final cfg = ref.read(appConfigProvider);
    if (_bkItems.isEmpty) return _coinBalance;
    final maxByBill =
        (_itemsEstimate *
                cfg.maxCoinRedemptionPercent /
                100 *
                cfg.coinsPerRupee)
            .floor();
    return _coinBalance < maxByBill ? _coinBalance : maxByBill;
  }

  static double _couponDiscountFor(CouponModel c, double base) {
    switch (c.type) {
      case '0':
      case 'PercentDiscount':
        return double.parse((base * c.value / 100).toStringAsFixed(2));
      case '2':
      case 'FreeDelivery':
        return 0; // delivery is already free
      case '1':
      case 'FlatDiscount':
      default:
        return c.value < base ? c.value : base;
    }
  }

  /// The coupon's rupee value on this booking. Only computable when we have an
  /// item estimate AND the code is one of the customer's known coupons; a typed
  /// promo code or a rider-counts order is confirmed at checkout instead.
  double _couponDiscountValue() {
    if (_bkCoupon == null || _bkItems.isEmpty) return 0;
    final coupon =
        (_couponOptions ?? [])
            .where((c) => c.code.toUpperCase() == _bkCoupon!.toUpperCase())
            .firstOrNull;
    if (coupon == null) return 0;
    final base = (_itemsEstimate - _coinDiscountValue()).clamp(
      0.0,
      double.infinity,
    );
    if (base < coupon.minOrderAmount) return 0;
    return _couponDiscountFor(coupon, base.toDouble());
  }

  /// Estimated net total (items − coins − coupon), floored at 0.
  double _estimatedNet() =>
      (_itemsEstimate - _coinDiscountValue() - _couponDiscountValue()).clamp(
        0.0,
        double.infinity,
      );

  @override
  void initState() {
    super.initState();
    // Greet the customer by first name so it feels personal on open.
    final full = ref.read(authProvider).user?.name?.trim() ?? '';
    final first = full.isEmpty ? '' : full.split(RegExp(r'\s+')).first;
    final hi = first.isEmpty ? 'Hi there' : 'Hi $first';
    _msgs = [
      _Msg(
        text:
            '$hi 👋 I\'m $kAiAssistantName, your laundry assistant. Tell me what to pick up and when — type it or tap 🎤 to speak. 🧺',
      ),
    ];
    // One-tap-to-talk: if opened by the droplet, start listening right away.
    if (widget.autoListen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toggleMic();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _couponController.dispose();
    _scroll.dispose();
    _speech.cancel();
    super.dispose();
  }

  /// Drive the header droplet's mood.
  void _setMode(BubblesMode m) => widget.modeNotifier?.value = m;

  /// After a talking/thinking burst, settle back to a calm "awake" look.
  void _settleMood() {
    Future.delayed(const Duration(milliseconds: 2600), () {
      if (mounted && !_listening && !_thinking) _setMode(BubblesMode.looking);
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Leave the assistant for the booking flow, dismissing the sheet if needed.
  void _goto(String location) {
    if (widget.inSheet && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    context.push(location);
  }

  // ── text / voice booking ───────────────────────────────────────────────────

  /// Show the customer's latest order with a live Track button, right in chat.
  Future<void> _handleTrackOrder(String text) async {
    setState(() {
      _msgs.add(_Msg(text: text, fromMe: true));
      _thinking = true;
    });
    _setMode(BubblesMode.thinking);
    _scrollToEnd();
    OrderModel? order;
    try {
      order = await ref.read(mostRecentOrderProvider.future);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _thinking = false;
      if (order == null) {
        _msgs.add(
          const _Msg(
            text:
                "You don't have any orders yet — book a pickup and I'll help you track it. 🧺",
          ),
        );
      } else {
        _msgs.add(
          _Msg(
            text:
                'Your latest order ${order.orderNumber} — tap below to track it live. 🚚',
            orderId: order.id,
          ),
        );
      }
    });
    _setMode(BubblesMode.talking);
    _settleMood();
    _scrollToEnd();
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _thinking) return;
    _controller.clear();

    // "Track order" / "where is my order" — handled locally (no AI, which would
    // reject it as off-topic). Surfaces the latest order with a live Track button.
    final lowAll = text.toLowerCase();
    final wantsTrack =
        lowAll == 'track' ||
        (lowAll.contains('track') &&
            (lowAll.contains('order') ||
                lowAll.contains('pickup') ||
                lowAll.contains('delivery'))) ||
        lowAll.contains('where is my order') ||
        lowAll.contains('where s my order') ||
        lowAll.contains('order status') ||
        lowAll.contains('status of my order');
    if (wantsTrack) {
      await _handleTrackOrder(text);
      return;
    }

    // Typed control words ("confirm", "book", "yes"…) should press the Confirm
    // button — not go to the AI, which would reject them as off-topic.
    if (_bkActive &&
        RegExp(
          r'^(confirm|book(\s?it)?|place(\s?the)?(\s?order)?|yes|done|go)$',
        ).hasMatch(text.toLowerCase())) {
      _confirmInChat();
      return;
    }

    // Coupon + coins by voice/text — handled locally (no AI cost) while a
    // booking card is on screen. "use/redeem coins" opens the coins editor;
    // "apply DIWALI50" / "use coupon FLASH30" applies the code straight away.
    if (_bkActive) {
      final low = text.toLowerCase();
      if (RegExp(r'^(use|redeem|apply)\s+(my\s+)?coins?$').hasMatch(low)) {
        _openEditor('coins');
        return;
      }
      final m = RegExp(
        r'^(?:apply|use|add)\s+(?:coupon\s+|code\s+|promo\s+)?([a-z0-9]{4,20})$',
      ).firstMatch(low);
      if (m != null && m.group(1) != 'coins' && m.group(1) != 'coin') {
        final code = m.group(1)!.toUpperCase();
        _applyCoupon(code);
        setState(() => _msgs.add(_Msg(text: 'Applied coupon $code 🎟️')));
        _scrollToEnd();
        return;
      }
    }

    setState(() {
      _msgs.add(_Msg(text: text, fromMe: true));
      _thinking = true;
    });
    _setMode(BubblesMode.thinking);
    _scrollToEnd();

    final ParseBookingResult res;
    try {
      res = await ref.read(aiBookingServiceProvider).parseBooking(text);
    } catch (_) {
      // Network/server hiccup — never leave the customer stuck. Offer manual.
      if (!mounted) return;
      setState(() {
        _thinking = false;
        _msgs.add(
          const _Msg(
            text:
                "I couldn't reach the assistant just now — no problem, you can request your pickup manually. 🧺",
            manual: true,
          ),
        );
      });
      _setMode(BubblesMode.talking);
      _settleMood();
      _scrollToEnd();
      return;
    }
    if (!mounted) return;
    final understood = res.understood && res.booking != null;
    setState(() {
      _thinking = false;
      // Show a fresh confirm card only the first time; later parses update the
      // existing card in place (so corrections don't stack up new cards).
      final showCard = understood && !_bkActive;
      _msgs.add(
        _Msg(
          text: res.reply.isEmpty ? null : res.reply,
          booking: showCard ? res.booking : null,
          // If the AI couldn't turn this into a booking (didn't understand, is
          // off, rate-limited, or capped), always offer the manual path so the
          // customer is never stuck — unless a card is already in progress.
          manual: !understood && !_bkActive,
        ),
      );
    });
    if (understood) await _seedBooking(res.booking!, userText: text);
    // The AI now returns structured items (applied in _seedBooking). Only fall
    // back to the client-side text parser if the API didn't send any (old API).
    if ((res.booking?.items.isEmpty ?? true)) _applyItemsFromText(text);
    _setMode(BubblesMode.talking);
    _settleMood();
    _scrollToEnd();
    // Free-text address (has a 6-digit pincode) → map-confirm on the add screen.
    await _captureFreeTextAddress(text);
  }

  /// Seed / refresh the working booking from a parse result, then hydrate the
  /// real slot + address so the card shows them and Confirm can place.
  ///
  /// MERGE semantics: each parse is stateless, so a correction like "make it
  /// evening" only mentions the time. We therefore only overwrite the fields
  /// the new parse actually resolved, keeping everything already chosen (by
  /// voice, chip, or an earlier turn).
  Future<void> _seedBooking(ResolvedBooking b, {String? userText}) async {
    setState(() {
      _bkActive = true;
      _editField = null;
      _bkDate = (b.date?.isNotEmpty ?? false) ? b.date : _bkDate;
      // NB: we deliberately don't show the AI's slot label until we've hydrated
      // a REAL, bookable slot below — otherwise a past/expired time would look
      // "selected" while Confirm stays (correctly) disabled.
    });
    // Ensure the services catalog is loaded up front — it's needed to resolve
    // BOTH the service AND the items (garments live under services), even on an
    // older API build that doesn't return structured data.
    if (_svcOptions == null || _svcOptions!.isEmpty) {
      try {
        _svcOptions =
            (await ref.read(servicesRepositoryProvider).getServices()).data ??
            [];
      } catch (_) {
        _svcOptions ??= [];
      }
    }
    final opts = _svcOptions ?? [];
    // Service — resolve by id, then by a normalized NAME/token match so
    // "wash and iron" matches "Wash & Iron" (the plain compare missed "&" vs
    // "and"). Accumulates for multi-service; duplicates ignored.
    if ((b.serviceId != null && b.serviceId != 'demo') ||
        (b.serviceName?.trim().isNotEmpty ?? false)) {
      ServiceModel? svc;
      if (b.serviceId != null && b.serviceId != 'demo') {
        final byId = opts.where((s) => s.id == b.serviceId);
        if (byId.isNotEmpty) svc = byId.first;
      }
      if (svc == null && (b.serviceName?.trim().isNotEmpty ?? false)) {
        svc = _matchService(b.serviceName!, opts);
      }
      if (svc != null && !_bkServices.any((x) => x.id == svc!.id) && mounted) {
        setState(() {
          _bkServices.add(svc!);
          _remapItems();
        });
      }
    }
    // If the AI didn't name a service we recognise, fall back to the customer's
    // own words ("…wash and iron…" → Steam Press) so items attach to the
    // intended service rather than defaulting to the first catalog match.
    if (_bkServices.isEmpty && (userText?.trim().isNotEmpty ?? false)) {
      final svc = _matchService(userText!, opts);
      if (svc != null && mounted) {
        setState(() {
          _bkServices.add(svc);
          _remapItems();
        });
      }
    }
    // Structured items from the AI (no regex) — mapped to the service's catalog.
    _applyAiItems(b.items);
    // A part-of-day hint from the AI's label OR the customer's own words, so we
    // can auto-pick a slot even when the API didn't pin a specific one.
    final hint = '${b.slotLabel ?? ''} ${userText ?? ''}'.toLowerCase();
    final hasPart =
        hint.contains('morning') ||
        hint.contains('afternoon') ||
        hint.contains('2nd half') ||
        hint.contains('evening') ||
        hint.contains('night');
    if (_bkSlot == null &&
        (b.slotId != null || b.slotLabel != null || hasPart) &&
        (_bkDate?.isNotEmpty ?? false)) {
      try {
        final all = await ref.read(slotsProvider(_bkDate!).future);
        final open = all.where((s) => s.available && !s.isExpired).toList();
        SlotModel? pick;

        // 1) exact id from the AI.
        final byId = open.where((s) => s.id == b.slotId);
        if (byId.isNotEmpty) pick = byId.first;

        // 2) by start time — format-robust (minutes), so "2:00 PM" == "02:00 PM".
        if (pick == null && b.slotLabel != null) {
          final target = _labelStartMinutes(b.slotLabel!);
          if (target != null) {
            final byTime = open.where(
              (s) => _timeToMinutes(s.startTime) == target,
            );
            if (byTime.isNotEmpty) pick = byTime.first;
          }
        }

        // 3) by part-of-day from the label OR the customer's words ("evening").
        if (pick == null && hasPart) {
          int lo = 0, hi = 24 * 60;
          if (hint.contains('morning')) {
            lo = 0;
            hi = 12 * 60;
          } else if (hint.contains('afternoon') || hint.contains('2nd half')) {
            lo = 12 * 60;
            hi = 17 * 60;
          } else if (hint.contains('evening') || hint.contains('night')) {
            lo = 17 * 60;
            hi = 24 * 60;
          }
          final byPart = open.where((s) {
            final mm = _timeToMinutes(s.startTime);
            return mm != null && mm >= lo && mm < hi;
          });
          if (byPart.isNotEmpty) pick = byPart.first;
        }

        if (pick != null && mounted) {
          setState(() {
            _bkSlot = pick;
            _bkSlotLabel = _slotChipLabel(pick!);
          });
        } else if (_bkSlot == null && mounted) {
          // Couldn't map to a real slot. Only call it "passed" when it truly is;
          // otherwise just open the picker with the real, bookable slots.
          final todayIso = DateFormat('yyyy-MM-dd').format(DateTime.now());
          final nowMin = DateTime.now().hour * 60 + DateTime.now().minute;
          final target =
              b.slotLabel != null ? _labelStartMinutes(b.slotLabel!) : null;
          final passed =
              _bkDate == todayIso && target != null && target <= nowMin;
          setState(
            () => _msgs.add(
              _Msg(
                text:
                    passed
                        ? '⏰ ${b.slotLabel} has already passed — pick another time 👇'
                        : 'Let\'s pick your pickup time 👇',
              ),
            ),
          );
          _openEditor('slot');
        }
      } catch (_) {}
    }
    if (b.addressLabel?.trim().isNotEmpty ?? false) {
      try {
        final a = await _findAddressByLabel(b.addressLabel!.trim());
        if (a != null && mounted) setState(() => _bkAddress = a);
      } catch (_) {}
    }
  }

  // ── inline field editors (all in-chat, no redirect) ────────────────────────
  Future<void> _openEditor(String field) async {
    setState(() => _editField = _editField == field ? null : field);
    if (_editField == null) return;
    if (field == 'service' && (_svcOptions == null || _svcOptions!.isEmpty)) {
      setState(() => _loadingOptions = true);
      try {
        _svcOptions =
            (await ref.read(servicesRepositoryProvider).getServices()).data ??
            [];
      } catch (_) {
        _svcOptions = [];
      }
      if (mounted) setState(() => _loadingOptions = false);
    } else if (field == 'slot') {
      _bkDate ??= DateFormat('yyyy-MM-dd').format(DateTime.now());
      setState(() => _loadingOptions = true);
      try {
        _slotOptions = await ref.read(slotsProvider(_bkDate!).future);
      } catch (_) {
        _slotOptions = [];
      }
      if (mounted) setState(() => _loadingOptions = false);
    } else if (field == 'address' && _addrOptions == null) {
      setState(() => _loadingOptions = true);
      try {
        _addrOptions = await _fetchAddresses();
      } catch (_) {
        _addrOptions = [];
      }
      if (mounted) setState(() => _loadingOptions = false);
    } else if (field == 'coupon' && _couponOptions == null) {
      setState(() => _loadingOptions = true);
      try {
        final all = await ref.read(couponsProvider.future);
        _couponOptions = all.where((c) => !c.isUsed).toList();
      } catch (_) {
        _couponOptions = [];
      }
      if (mounted) setState(() => _loadingOptions = false);
    } else if (field == 'coins') {
      setState(() => _loadingOptions = true);
      try {
        // Refresh so the balance reflects coins spent on earlier orders.
        ref.invalidate(coinBalanceProvider);
        _coinBalance = (await ref.read(coinBalanceProvider.future)).balance;
        if (_bkCoins > _coinBalance) _bkCoins = _redeemableCoins();
      } catch (_) {}
      if (mounted) setState(() => _loadingOptions = false);
    }
  }

  // ── coupon + coins pickers ─────────────────────────────────────────────────
  void _applyCoupon(String code) => setState(() {
    final c = code.trim().toUpperCase();
    _bkCoupon = c.isEmpty ? null : c;
    _couponController.clear();
    _editField = null;
  });

  void _clearCoupon() => setState(() => _bkCoupon = null);

  void _setCoins(int coins) => setState(() {
    final max = _redeemableCoins();
    _bkCoins = coins.clamp(0, max < 0 ? 0 : max);
  });

  // Toggle a service in/out — the editor stays open so several can be picked.
  void _pickService(ServiceModel s) => setState(() {
    final i = _bkServices.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      _bkServices.removeAt(i);
    } else {
      _bkServices.add(s);
    }
    _remapItems();
  });

  /// Garment prices are per-service, so when the selected services change we
  /// re-point each item to the same-named garment in a currently-selected
  /// service (re-pricing it), and drop items no service offers. This keeps the
  /// estimate correct after a service change.
  void _remapItems() {
    if (_bkItems.isEmpty) return;
    final byName = <String, GarmentTypeModel>{};
    for (final svc in _bkServices) {
      for (final g in svc.garmentTypes.where((g) => g.isActive)) {
        byName.putIfAbsent(g.name.toLowerCase(), () => g);
      }
    }
    for (var i = _bkItems.length - 1; i >= 0; i--) {
      final ng = byName[_bkItems[i].g.name.toLowerCase()];
      if (ng != null) {
        _bkItems[i] = _ItemLine(ng, _bkItems[i].count);
      } else {
        _bkItems.removeAt(i);
      }
    }
  }

  void _pickSlot(SlotModel s) => setState(() {
    _bkSlot = s;
    _bkSlotLabel = _slotChipLabel(s);
    _bkDate = s.date;
    _editField = null;
  });

  void _pickAddress(AddressModel a) => setState(() {
    _bkAddress = a;
    _editField = null;
  });

  // ── items (optional) — from voice/text like "2 pants, 9 shirts" ────────────

  /// The selected service that owns [g]. Garment ids are globally unique, so we
  /// match by id — the API's nested garments don't carry a serviceId, so we
  /// must NOT rely on g.serviceId (it's empty for catalog garments).
  ServiceModel? _serviceForGarment(GarmentTypeModel g) {
    for (final s in _bkServices) {
      if (s.garmentTypes.any((x) => x.id == g.id)) return s;
    }
    return null;
  }

  double _unitPrice(GarmentTypeModel g) {
    if (g.priceOverride != null) return g.priceOverride!;
    return _serviceForGarment(g)?.pricePerPiece ?? 0;
  }

  double get _itemsEstimate =>
      _bkItems.fold(0.0, (sum, it) => sum + it.count * _unitPrice(it.g));

  /// Extract "count + garment" pairs from an utterance and match them to the
  /// selected services' garment types. Needs a service chosen (garments belong
  /// to a service); unmatched words are ignored.
  /// Preferred path: the AI already extracted structured items ({name,count}).
  /// We just map each name to a real garment type — no regex needed.
  void _applyAiItems(List<AiGarment> aiItems) {
    if (aiItems.isEmpty) return;
    var changed = false;
    for (final ai in aiItems) {
      if (ai.count <= 0) continue;
      if (_addItemFromPhrase(ai.name.toLowerCase().trim(), ai.count)) {
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  /// Fallback for an older API that doesn't return AI items: extract from text.
  void _applyItemsFromText(String text) {
    // "count + 1–2 word garment" — the 2nd word is skipped if it's a stopword
    // ("and"/"for"…), so "5 shirts and 1 soft toy" → shirts, then soft toy.
    final re = RegExp(
      r'(\d+)\s+([a-zA-Z]+(?:\s+(?!and\b|for\b|to\b|at\b|the\b|in\b|of\b|with\b|please\b|item\b|items\b|piece\b|pieces\b)[a-zA-Z]+)?)',
      caseSensitive: false,
    );
    var changed = false;
    for (final m in re.allMatches(text)) {
      final count = int.tryParse(m.group(1)!) ?? 0;
      if (count <= 0) continue;
      if (_addItemFromPhrase(m.group(2)!.toLowerCase().trim(), count)) {
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  /// Normalize a service/label for matching: lowercase, "&" → "and", strip
  /// punctuation, collapse spaces. So "Wash & Iron" and "wash and iron" agree.
  String _normService(String s) =>
      s
          .toLowerCase()
          .replaceAll('&', ' and ')
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim();

  Set<String> _serviceTokens(String s) =>
      _normService(
        s,
      ).split(' ').where((w) => w.length > 1 && w != 'and').toSet();

  /// Resolve a spoken/typed service name to a catalog service — exact, then
  /// substring, then best shared-token overlap (so partial/renamed matches
  /// still attach instead of leaving "Tap to choose").
  ServiceModel? _matchService(String query, List<ServiceModel> opts) {
    if (opts.isEmpty) return null;
    final q = _normService(query);
    for (final s in opts) {
      if (_normService(s.name) == q) return s;
    }
    for (final s in opts) {
      final n = _normService(s.name);
      if (n.contains(q) || q.contains(n)) return s;
    }
    // Everyday laundry words → the real service they mean. Customers say
    // "iron"/"press" (there's no "Wash & Iron" — it's "Steam Press"), "toy",
    // "shoe", etc. First keyword found in the query wins.
    const synonyms = {
      'steam press': ['iron', 'press', 'ironing', 'steam'],
      'dry clean': ['dry clean', 'dryclean', 'dry cleaning'],
      'soft toy cleaning': ['soft toy', 'teddy'],
      'shoe cleaning': ['shoe', 'sneaker', 'boot'],
      'leather care': ['leather'],
      'home linen': ['linen', 'blanket', 'bedsheet', 'curtain', 'pillow'],
      'carpet & sofa': ['carpet', 'sofa'],
    };
    for (final entry in synonyms.entries) {
      if (entry.value.any((kw) => q.contains(kw))) {
        final target = _normService(entry.key);
        final hit = opts.where((s) => _normService(s.name) == target);
        if (hit.isNotEmpty) return hit.first;
      }
    }
    final qt = _serviceTokens(query);
    ServiceModel? best;
    var bestScore = 0;
    for (final s in opts) {
      final overlap = _serviceTokens(s.name).intersection(qt).length;
      if (overlap > bestScore) {
        bestScore = overlap;
        best = s;
      }
    }
    return bestScore > 0 ? best : null;
  }

  /// Match a garment phrase and add/update it. Searches already-selected
  /// services first, then the WHOLE catalog — auto-selecting the garment's
  /// service when nothing is chosen yet — so "2 shirts, 8 pants" fills the card
  /// even if the service intent didn't resolve on its own. Returns true if it
  /// added or updated a line.
  bool _addItemFromPhrase(String phrase, int count) {
    final found = _findGarment(phrase);
    if (found == null) return false;
    final (g, svc) = found;
    if (!_bkServices.any((x) => x.id == svc.id)) _bkServices.add(svc);
    final i = _bkItems.indexWhere((x) => x.g.id == g.id);
    if (i >= 0) {
      _bkItems[i].count = count;
    } else {
      _bkItems.add(_ItemLine(g, count));
    }
    return true;
  }

  /// Fuzzy-match a spoken garment phrase ("soft toy", "pants") to a garment +
  /// its service. Prefers currently-selected services, then the full catalog.
  (GarmentTypeModel, ServiceModel)? _findGarment(String phrase) {
    for (final s in _bkServices) {
      final g = _matchGarmentIn(phrase, s);
      if (g != null) return (g, s);
    }
    for (final s in (_svcOptions ?? [])) {
      final g = _matchGarmentIn(phrase, s);
      if (g != null) return (g, s);
    }
    return null;
  }

  GarmentTypeModel? _matchGarmentIn(String phrase, ServiceModel s) {
    final words =
        phrase.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return null;
    final last = words.last;
    final singular =
        last.endsWith('s') ? last.substring(0, last.length - 1) : last;
    final cands =
        <String>{
          phrase,
          singular,
          last,
          words.first,
        }.where((c) => c.length >= 3).toList();
    for (final g in s.garmentTypes.where((g) => g.isActive)) {
      final gn = g.name.toLowerCase();
      for (final c in cands) {
        if (gn == c || gn.contains(c) || c.contains(gn)) return g;
      }
    }
    return null;
  }

  void _bumpItem(GarmentTypeModel g, int delta) => setState(() {
    final i = _bkItems.indexWhere((x) => x.g.id == g.id);
    if (i >= 0) {
      _bkItems[i].count += delta;
      if (_bkItems[i].count <= 0) _bkItems.removeAt(i);
    } else if (delta > 0) {
      _bkItems.add(_ItemLine(g, delta));
    }
  });

  /// Add a new address without leaving Bubbles: the add-address screen is
  /// pushed OVER the sheet (the sheet stays underneath), and on return the
  /// address chips refresh so the new one can be tapped.
  Future<void> _addNewAddress() async {
    final added = await context.push('/profile/add-address');
    if (!mounted) return;
    if (added == true) {
      try {
        _addrOptions = await _fetchAddresses();
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  /// Free-text address: if the utterance carries a 6-digit pincode it's almost
  /// certainly an address, so open the add-address screen (map + geocoding)
  /// prefilled, then select the saved address on return — all over the sheet.
  Future<void> _captureFreeTextAddress(String text) async {
    final pin = RegExp(r'\b(\d{6})\b').firstMatch(text)?.group(1);
    if (pin == null) return;
    var line1 = text.replaceAll(RegExp(r'\b\d{6}\b'), '').trim();
    line1 = line1.replaceFirst(
      RegExp(
        r'^(?:deliver|pick\s?up|book)?\s*(?:to|at|from)?\s*',
        caseSensitive: false,
      ),
      '',
    );
    line1 = line1.replaceAll(RegExp(r'^[\s,]+|[\s,]+$'), '').trim();

    setState(
      () => _msgs.add(
        const _Msg(
          text: '📍 That looks like a new address — confirm it on the map 👇',
        ),
      ),
    );
    _scrollToEnd();

    final added = await context.push(
      '/profile/add-address',
      extra: {'line1': line1, 'pincode': pin},
    );
    if (!mounted || added != true) return;

    try {
      _addrOptions = await _fetchAddresses();
    } catch (_) {}
    final match = _addrOptions?.where((a) => a.pincode == pin).toList();
    final picked = (match != null && match.isNotEmpty) ? match.last : null;
    setState(() {
      if (picked != null && _bkActive) _bkAddress = picked;
      _msgs.add(
        _Msg(
          text:
              _bkActive
                  ? '📍 Address set${picked != null ? ' to ${picked.label}' : ''}.${_bkComplete ? ' Tap Confirm to book.' : ''}'
                  : 'Saved! 📍 Now — what would you like to pick up?',
        ),
      );
    });
    _scrollToEnd();
  }

  String _slotChipLabel(SlotModel s) {
    final t = '${s.startTime}–${s.endTime}';
    return s.date.isEmpty ? t : '${_dayLabelFor(s.date)} · $t';
  }

  /// Parse any time string ("2:00 PM", "02:00 PM", "14:00", "2 pm") to minutes
  /// since midnight — so slot matching is robust to formatting differences.
  int? _timeToMinutes(String? s) {
    if (s == null) return null;
    final m = RegExp(
      r'(\d{1,2})[:.]?(\d{2})?\s*([AaPp][Mm])?',
    ).firstMatch(s.trim());
    if (m == null) return null;
    var h = int.tryParse(m.group(1)!) ?? 0;
    final min = int.tryParse(m.group(2) ?? '0') ?? 0;
    final ap = m.group(3)?.toUpperCase();
    if (ap == 'PM' && h != 12) h += 12;
    if (ap == 'AM' && h == 12) h = 0;
    return h * 60 + min;
  }

  /// The start time (minutes) mentioned in a slot label, if any.
  int? _labelStartMinutes(String label) {
    final m =
        RegExp(r'\d{1,2}[:.]?\d{0,2}\s*[AaPp][Mm]').firstMatch(label) ??
        RegExp(r'\d{1,2}[:.]\d{2}').firstMatch(label);
    return m == null ? null : _timeToMinutes(m.group(0));
  }

  /// The next 7 days as (label, iso) — "Today", "Tomorrow", then "Wed 13".
  List<(String, String)> _dayOptions() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fmt = DateFormat('yyyy-MM-dd');
    final out = <(String, String)>[];
    for (var i = 0; i < 7; i++) {
      final d = today.add(Duration(days: i));
      final label =
          i == 0
              ? 'Today'
              : i == 1
              ? 'Tomorrow'
              : DateFormat('EEE d').format(d);
      out.add((label, fmt.format(d)));
    }
    return out;
  }

  /// Friendly label for a yyyy-MM-dd date (used in the slot summary line).
  String _dayLabelFor(String iso) {
    for (final d in _dayOptions()) {
      if (d.$2 == iso) return d.$1;
    }
    try {
      return DateFormat('EEE d').format(DateTime.parse(iso));
    } catch (_) {
      return iso;
    }
  }

  /// Switch the pickup day → reload that day's slots (clears the chosen time).
  Future<void> _selectDay(String iso) async {
    setState(() {
      _bkDate = iso;
      _slotOptions = null;
      _loadingOptions = true;
    });
    try {
      _slotOptions = await ref.read(slotsProvider(iso).future);
    } catch (_) {
      _slotOptions = [];
    }
    if (mounted) setState(() => _loadingOptions = false);
  }

  Future<void> _toggleMic() async {
    // Guard against rapid double-taps / long-press repeats: re-entering the
    // native speech plugin mid-transition is what crashes iOS.
    if (_micBusy) return;
    _micBusy = true;
    try {
      // Already listening → stop.
      if (_listening || _speech.isListening) {
        await _speech.stop();
        if (mounted) setState(() => _listening = false);
        _setMode(BubblesMode.looking);
        return;
      }

      // Initialize the plugin ONCE. Re-initializing on every mic tap is a known
      // iOS native-crash trigger, so we only do it until it succeeds.
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (s) {
            if ((s == 'done' || s == 'notListening') && mounted) {
              setState(() => _listening = false);
              if (!_thinking) _setMode(BubblesMode.looking);
            }
          },
          onError: (_) {
            if (mounted) {
              setState(() => _listening = false);
              _setMode(BubblesMode.looking);
            }
          },
        );
      }
      if (!_speechReady) {
        _snack('Microphone not available. Please type instead.');
        return;
      }

      if (mounted) setState(() => _listening = true);
      _setMode(BubblesMode.listening);
      await _speech.listen(
        onResult: (r) {
          if (!mounted) return;
          _controller.text = r.recognizedWords;
          if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
            _send(r.recognizedWords);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: 'en_IN',
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      // Never let a plugin error take down the app — fall back to typing.
      if (mounted) {
        setState(() => _listening = false);
        _setMode(BubblesMode.looking);
        _snack('Voice input isn’t available right now. Please type instead.');
      }
    } finally {
      _micBusy = false;
    }
  }

  // ── photo → order (Phase 3) & care/stain advisor (Phase 4) ──────────────────
  // Parked behind "Coming soon" in the menu; kept for when vision is re-enabled.
  // ignore: unused_element
  Future<void> _pickImage(String mode) async {
    final XFile? file = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (file == null || !mounted) return;

    final bytes = await file.readAsBytes();
    final b64 = base64Encode(bytes);
    setState(() {
      _msgs.add(
        _Msg(
          text:
              mode == 'care'
                  ? '📷 (photo of care label / stain)'
                  : '📷 (photo of laundry)',
          fromMe: true,
        ),
      );
      _thinking = true;
    });
    _setMode(BubblesMode.thinking);
    _scrollToEnd();

    final res = await ref
        .read(aiBookingServiceProvider)
        .parseImage(imageBase64: b64, mode: mode, mediaType: 'image/jpeg');
    if (!mounted) return;
    setState(() {
      _thinking = false;
      if (mode == 'care') {
        _msgs.add(_Msg(text: res.advice ?? res.reply));
      } else {
        _msgs.add(
          _Msg(
            text: res.reply.isEmpty ? 'Here\'s what I spotted:' : res.reply,
            garments: res.items.isEmpty ? null : res.items,
          ),
        );
      }
    });
    _setMode(BubblesMode.talking);
    _settleMood();
    _scrollToEnd();
  }

  // ── confirm handoff into the existing booking flow ──────────────────────────

  /// EDIT — opens the first field that still needs a value (or the service),
  /// revealing inline chips right in the card. No messages, no redirect.
  void _startEdit() {
    final field =
        _bkServices.isEmpty
            ? 'service'
            : _bkSlot == null
            ? 'slot'
            : _bkAddress == null
            ? 'address'
            : 'service';
    _openEditor(field);
  }

  /// CONFIRM — books the pickup right here in the chat from the working state.
  Future<void> _confirmInChat() async {
    if (_handingOff) return;
    if (!_bkComplete) {
      final missing = <String>[];
      if (_bkSlot == null) missing.add('a pickup time');
      if (_bkAddress == null) missing.add('an address');
      setState(
        () => _msgs.add(
          _Msg(
            text:
                'Almost there — tap ${_joinNaturally(missing)} above, or just tell me.',
          ),
        ),
      );
      _scrollToEnd();
      return;
    }
    _handingOff = true;
    setState(() {
      _msgs.add(const _Msg(text: 'Confirm ✓', fromMe: true));
      _thinking = true;
    });
    _setMode(BubblesMode.thinking);
    _scrollToEnd();
    try {
      final flow = ref.read(createOrderFlowProvider.notifier);
      flow.reset();
      for (final s in _bkServices) {
        flow.addService(s);
      }
      // Optional itemisation — if the user gave counts, place an itemised order;
      // otherwise it stays a rider-counts order. Use the OWNING service (garment
      // ids are unique) — catalog garments have no serviceId, so keying on it
      // would silently drop every item at buildRequest time.
      for (final it in _bkItems) {
        final svc = _serviceForGarment(it.g);
        if (svc == null) continue;
        flow.setGarmentCount(
          serviceId: svc.id,
          garmentTypeId: it.g.id,
          count: it.count,
        );
      }
      flow.setSlot(_bkSlot);
      flow.setAddress(_bkAddress);
      flow.setCoins(_bkCoins);
      flow.setCouponCode(_bkCoupon);

      final config = ref.read(appConfigProvider);
      // Ironing level: seen and confirmed before anything is booked, same as
      // the order summary.
      ServiceModel? careService;
      try {
        careService = firstCareService(
          await ref.read(bookableServicesProvider.future),
        );
      } catch (_) {}
      if (!mounted) return;
      final draft = ref.read(createOrderFlowProvider);
      if (draft.shouldAskCareLevel(careService, config.careLevelPrompt)) {
        final ironing = draft.ironingService(careService)!;
        final choice = await showIroningLevelSheet(
          context,
          service: ironing,
          selected: draft.careLevelFor(ironing),
          standardHours: config.deliveryHoursStandard,
        );
        if (!mounted) return;
        if (choice == null) {
          setState(() {
            _thinking = false;
            _msgs.add(
              const _Msg(
                text: 'No problem. Tap Confirm when you’re ready to book.',
              ),
            );
          });
          _setMode(BubblesMode.talking);
          return;
        }
        if (choice.declined) {
          flow.declineIroning();
        } else {
          flow.answerCareLevelSheet(ironing.id, choice.level!.code);
        }
      }
      final flowState = ref.read(createOrderFlowProvider);
      final request = flow.buildRequest(
        acceptedTermsVersion: config.careTermsVersion,
        careService: careService,
      );
      final order = await ref
          .read(createOrderProvider.notifier)
          .createOrder(
            request,
            paymentMethod: 'cash',
            totalAmount: flowState.totalFor(
              coinValueRupees: config.coinValueRupees,
              expressCharge: 0,
            ),
            subtotal: flowState.subtotal,
            expressCharge: 0,
            coinsRedeemed: flowState.coinsToRedeem,
            selectedServices: flowState.selectedServices,
          );
      if (!mounted) return;
      if (order != null) {
        ref
            .read(authProvider.notifier)
            .markTermsAccepted(config.careTermsVersion);
        flow.reset();
        // Refresh coins + coupons + orders so a follow-up booking sees the new
        // balance, the used coupon disappears, and "track order" finds this one.
        ref.invalidate(coinBalanceProvider);
        ref.invalidate(couponsProvider);
        ref.invalidate(mostRecentOrderProvider);
        _coinBalance = 0;
        final name = _bkServices.map((s) => s.name).join(', ');
        final slotLabel = _bkSlotLabel, addr = _bkAddress?.label;
        setState(() {
          _thinking = false;
          _bkActive = false;
          _editField = null;
          _bkServices.clear();
          _bkItems.clear();
          _bkSlot = null;
          _bkAddress = null;
          _bkCoupon = null;
          _bkCoins = 0;
          _msgs.add(
            _Msg(
              text:
                  '✅ Pickup booked!${name.isEmpty ? '' : ' $name ·'} ${slotLabel ?? 'scheduled'} · $addr.\nOur rider counts your items at pickup — you pay after. 🎉',
              orderId: order.id,
            ),
          );
        });
        _setMode(BubblesMode.talking);
        _settleMood();
      } else {
        final err =
            ref.read(createOrderProvider).error ??
            'Something went wrong placing that.';
        setState(() {
          _thinking = false;
          _msgs.add(_Msg(text: 'I couldn’t book that: $err Please try again.'));
        });
      }
      _scrollToEnd();
    } finally {
      _handingOff = false;
    }
  }

  /// "a, b and c" — natural list joining for the "still need…" prompt.
  String _joinNaturally(List<String> parts) {
    if (parts.length == 1) return parts.first;
    if (parts.length == 2) return '${parts[0]} and ${parts[1]}';
    return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  }

  /// Finds a saved address whose label (or type) matches what Bubbles resolved.
  /// Returns null when there's no confident match (the review then shows the
  /// "add address" prompt rather than guessing).
  Future<List<AddressModel>> _fetchAddresses() async {
    final res = await ref.read(dioProvider).get(ApiConstants.addresses);
    final data = res.data as Map<String, dynamic>;
    final raw =
        (data['data'] as List<dynamic>?) ??
        (data['addresses'] as List<dynamic>?) ??
        const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(AddressModel.fromJson)
        .toList();
  }

  Future<AddressModel?> _findAddressByLabel(String label) async {
    final list = _addrOptions ?? await _fetchAddresses();
    final want = label.toLowerCase();
    for (final a in list) {
      if (a.label.toLowerCase() == want) return a;
    }
    for (final a in list) {
      if (a.type.toLowerCase() == want) return a; // "home"/"work"
    }
    return null;
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(m), duration: const Duration(seconds: 2)),
    );
  }

  /// Ask the ops team to ring the customer back (lands in Website Enquiries).
  Future<void> _requestCallback() async {
    setState(() {
      _msgs.add(const _Msg(text: '📞 Please call me back', fromMe: true));
      _thinking = true;
    });
    _scrollToEnd();
    final ok = await ref
        .read(callbackServiceProvider)
        .request(
          source: 'app-bubble',
          notes: 'Requested a callback via Bubbles',
        );
    if (!mounted) return;
    setState(() {
      _thinking = false;
      _msgs.add(
        _Msg(
          text:
              ok
                  ? 'Done! Our team will call you back shortly. 📞'
                  : 'Couldn\'t place the request just now — please try again in a moment.',
        ),
      );
    });
    _scrollToEnd();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            itemCount: _msgs.length + (_thinking ? 1 : 0),
            itemBuilder: (ctx, i) {
              if (_thinking && i == _msgs.length) {
                return _TypingDots(color: c.textSecondary);
              }
              return _bubble(_msgs[i], c);
            },
          ),
        ),
        _composer(c),
      ],
    );
  }

  Widget _bubble(_Msg m, AppColorScheme c) {
    final children = <Widget>[];
    if (m.text != null) {
      children.add(
        Align(
          alignment: m.fromMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.82,
            ),
            decoration: BoxDecoration(
              color: m.fromMe ? AppColors.brandBlue : c.surfaceLight,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(m.fromMe ? 14 : 4),
                bottomRight: Radius.circular(m.fromMe ? 4 : 14),
              ),
              border: m.fromMe ? null : Border.all(color: c.border),
            ),
            child: Text(
              m.text!,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: m.fromMe ? Colors.white : c.textPrimary,
              ),
            ),
          ),
        ),
      );
    }
    if (m.orderId != null) {
      children.add(
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: OutlinedButton.icon(
              onPressed: () => _goto('/order/${m.orderId}/track'),
              icon: const Icon(Icons.local_shipping_outlined, size: 16),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.brandBlue,
                side: BorderSide(color: context.colors.brandBlue),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              label: const Text('Track order'),
            ),
          ),
        ),
      );
    }
    if (m.manual) {
      children.add(
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: OutlinedButton.icon(
              onPressed: () => _goto('/order/services'),
              icon: const Icon(Icons.shopping_basket_outlined, size: 16),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.brandBlue,
                side: BorderSide(color: context.colors.brandBlue),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              label: const Text('Request pickup manually'),
            ),
          ),
        ),
      );
    }
    if (m.garments != null) children.add(_garmentCard(m.garments!, c));
    // The confirm card reads the live working state, so only render it while a
    // booking is in progress. Once it's placed (or cancelled) _bkActive goes
    // false and the card gives way to the success message instead of lingering
    // as an empty "Tap to choose" shell.
    if (m.booking != null && _bkActive) children.add(_confirmCard(c));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  /// The interactive confirm card — every line is tappable to edit inline; the
  /// whole thing lives in the chat (no redirect).
  Widget _confirmCard(AppColorScheme c) {
    // A tappable field row that reveals inline chips when open.
    Widget field(String label, String value, bool isSet, String key) {
      final open = _editField == key;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _openEditor(key),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 72,
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isSet ? c.textPrimary : c.brandBlue,
                      ),
                    ),
                  ),
                  Text(
                    open ? 'Close' : 'Change',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.brandBlue,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (open) _editorChips(key, c),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.brandBlue, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🧺 ', style: TextStyle(fontSize: 14)),
              Text(
                'Your pickup',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                'Tap a line to change',
                style: TextStyle(fontSize: 10.5, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          field('Service', _serviceLabel, _bkServices.isNotEmpty, 'service'),
          Divider(height: 1, color: c.border),
          field(
            'Pickup',
            _bkSlot == null ? 'Tap to choose' : (_bkSlotLabel ?? 'Selected'),
            _bkSlot != null,
            'slot',
          ),
          Divider(height: 1, color: c.border),
          field(
            'Address',
            _bkAddress?.label ?? 'Tap to choose',
            _bkAddress != null,
            'address',
          ),
          Divider(height: 1, color: c.border),
          field('Items', _itemsLabel, _bkItems.isNotEmpty, 'items'),
          Divider(height: 1, color: c.border),
          field('Coupon', _couponLabel, _bkCoupon != null, 'coupon'),
          Divider(height: 1, color: c.border),
          field('Coins', _coinsLabel, _bkCoins > 0, 'coins'),
          _totalLine(c),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _handingOff ? null : _startEdit,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: c.border),
                    foregroundColor: c.textPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Edit'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed:
                      (_handingOff || !_bkComplete) ? null : _confirmInChat,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.brandBlue,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: c.border,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Confirm ✓',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// A compact total line under the fields. With an item estimate it shows the
  /// net (items − coins − coupon) and notes the bill is confirmed at pickup;
  /// with no items it just reassures the customer they pay after pickup, still
  /// surfacing any coins/coupon that will apply then.
  Widget _totalLine(AppColorScheme c) {
    final hasItems = _bkItems.isNotEmpty;
    final coins = _coinDiscountValue();
    final coupon = _couponDiscountValue();
    final savings = coins + coupon;
    final String right;
    final String sub;
    if (hasItems) {
      right = '~₹${_estimatedNet().round()}';
      sub =
          savings > 0
              ? 'You save ~₹${savings.round()} · final bill confirmed at pickup'
              : 'Estimate · final bill confirmed at pickup';
    } else {
      right = 'At pickup';
      sub =
          (_bkCoins > 0 || _bkCoupon != null)
              ? '${[if (_bkCoins > 0) 'coins', if (_bkCoupon != null) 'coupon $_bkCoupon'].join(' + ')} applied at checkout'
              : 'Rider counts your items — you pay after';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: c.brandBlue.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Text(
                  'Estimated total',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  right,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: c.brandBlue,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 2),
            child: Text(
              sub,
              style: TextStyle(fontSize: 10.5, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  /// Inline chip picker for the open field (service / slot / address).
  Widget _editorChips(String key, AppColorScheme c) {
    Widget chip(String label, bool on, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: on ? c.brandBlue : c.background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: on ? c.brandBlue : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? Colors.white : c.textPrimary,
          ),
        ),
      ),
    );

    Widget note(String t) =>
        Text(t, style: TextStyle(fontSize: 11.5, color: c.textSecondary));

    const loader = Row(
      children: [
        SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(width: 8),
        Text('Loading…', style: TextStyle(fontSize: 11.5)),
      ],
    );

    Widget body;
    if (key == 'slot') {
      // Day switcher (always visible) + that day's time slots below.
      final dayRow = Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final d in _dayOptions())
            chip(d.$1, _bkDate == d.$2, () => _selectDay(d.$2)),
        ],
      );
      Widget times;
      if (_loadingOptions) {
        times = const Padding(padding: EdgeInsets.only(top: 2), child: loader);
      } else {
        final opts =
            (_slotOptions ?? [])
                .where((s) => s.available && !s.isExpired)
                .toList();
        times =
            opts.isEmpty
                ? note('No times left for this day — pick another above.')
                : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in opts)
                      chip(
                        '${s.startTime}–${s.endTime}',
                        _bkSlot?.id == s.id,
                        () => _pickSlot(s),
                      ),
                  ],
                );
      }
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [dayRow, const SizedBox(height: 8), times],
      );
    } else if (_loadingOptions) {
      body = loader;
    } else if (key == 'service') {
      final opts = _svcOptions ?? [];
      body =
          opts.isEmpty
              ? note('Couldn’t load services — try again.')
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in opts)
                        chip(
                          '${s.emoji ?? '🧺'} ${s.name}',
                          _bkServices.any((x) => x.id == s.id),
                          () => _pickService(s),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  note('Pick one or more, then tap Close.'),
                ],
              );
    } else if (key == 'items') {
      if (_bkServices.isEmpty) {
        body = note(
          'Pick a service first, then add items — or leave it and the rider counts at pickup.',
        );
      } else {
        Widget stepBtn(String label, VoidCallback onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: c.brandBlue),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.brandBlue,
              ),
            ),
          ),
        );
        final garments = <GarmentTypeModel>[
          for (final s in _bkServices)
            ...s.garmentTypes.where((g) => g.isActive),
        ];
        final chosen = _bkItems.map((it) => it.g.id).toSet();
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final it in _bkItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${it.g.emoji ?? '👕'} ${it.g.name}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    stepBtn('−', () => _bumpItem(it.g, -1)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '${it.count}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    stepBtn('+', () => _bumpItem(it.g, 1)),
                  ],
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in garments.where((g) => !chosen.contains(g.id)))
                  chip(
                    '＋ ${g.emoji ?? '👕'} ${g.name}',
                    false,
                    () => _bumpItem(g, 1),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            note(
              _bkItems.isEmpty
                  ? 'Tap a garment, or say "2 pants, 9 shirts". Leave empty = rider counts at pickup.'
                  : 'Estimate ~₹${_itemsEstimate.round()} · final bill confirmed at pickup.',
            ),
          ],
        );
      }
    } else if (key == 'coupon') {
      final opts =
          (_couponOptions ?? [])
              .where((c) => !c.expiresAt.isBefore(DateTime.now()))
              .toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (opts.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cp in opts)
                  chip(
                    '🎟️ ${cp.code} · ${cp.displayValue}',
                    _bkCoupon?.toUpperCase() == cp.code.toUpperCase(),
                    () => _applyCoupon(cp.code),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          // Type any code (promo campaigns aren't in the list above).
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _couponController,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Enter code',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onSubmitted: _applyCoupon,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              chip('Apply', false, () => _applyCoupon(_couponController.text)),
            ],
          ),
          if (_bkCoupon != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: note(
                    _couponDiscountValue() > 0
                        ? '$_bkCoupon applied · −₹${_couponDiscountValue().round()}'
                        : '$_bkCoupon applied · discount confirmed at checkout',
                  ),
                ),
                InkWell(
                  onTap: _clearCoupon,
                  child: Text(
                    'Remove',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.brandBlue,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      );
    } else if (key == 'coins') {
      final max = _redeemableCoins();
      if (_coinBalance <= 0) {
        body = note(
          'You have no coins to redeem yet — earn them on every order.',
        );
      } else if (max <= 0) {
        body = note('Add a few items first to redeem coins on this order.');
      } else {
        Widget stepBtn(String label, VoidCallback onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: c.brandBlue),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.brandBlue,
              ),
            ),
          ),
        );
        final step = (max / 5).ceil().clamp(1, 50);
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                stepBtn('−', () => _setCoins(_bkCoins - step)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    '$_bkCoins coins',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                stepBtn('+', () => _setCoins(_bkCoins + step)),
                const Spacer(),
                chip('None', _bkCoins == 0, () => _setCoins(0)),
                const SizedBox(width: 6),
                chip('Max', _bkCoins == max, () => _setCoins(max)),
              ],
            ),
            const SizedBox(height: 6),
            note(
              _bkItems.isEmpty
                  ? 'Balance $_coinBalance · redeemed against the final bill at pickup.'
                  : 'Balance $_coinBalance · redeem up to $max here (−₹${(max * ref.read(appConfigProvider).coinValueRupees).round()}).',
            ),
          ],
        );
      }
    } else {
      final opts = _addrOptions ?? [];
      body = Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final a in opts)
            chip(
              '${_addrEmoji(a)} ${a.label}',
              _bkAddress?.id == a.id,
              () => _pickAddress(a),
            ),
          // Always offer adding a new one (opens over the sheet, no context lost).
          chip('➕ New address', false, _addNewAddress),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(72, 2, 0, 10),
      child: body,
    );
  }

  String _addrEmoji(AddressModel a) {
    switch (a.type.toLowerCase()) {
      case 'home':
        return '🏠';
      case 'work':
        return '🏢';
      default:
        return '📍';
    }
  }

  Widget _garmentCard(List<AiGarment> items, AppColorScheme c) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...items.map(
            (g) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${g.count}× ${g.name}',
                      style: TextStyle(
                        fontSize: 13,
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (g.service != null)
                    Text(
                      _prettyService(g.service!),
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'The rider re-counts at pickup — this is just a head start.',
            style: TextStyle(fontSize: 11, color: c.textSecondary),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _goto('/order/services'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brandBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Book a pickup',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _prettyService(String key) => switch (key) {
    'dry_clean' => 'Dry clean',
    'wash_iron' => 'Wash & Iron',
    'wash_fold' => 'Wash & Fold',
    _ => key,
  };

  Widget _composer(AppColorScheme c) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: Row(
          children: [
            PopupMenuButton<String>(
              icon: Icon(Icons.add_circle_outline, color: AppColors.brandBlue),
              onSelected: (v) {
                if (v == 'callback') _requestCallback();
              },
              itemBuilder:
                  (_) => [
                    // Photo/care (vision) parked as "Coming soon" for now.
                    PopupMenuItem(
                      value: 'count',
                      enabled: false,
                      child: Text(
                        '📷  Photo of laundry · Coming soon',
                        style: TextStyle(color: c.textHint),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'care',
                      enabled: false,
                      child: Text(
                        '🏷️  Care label / stain · Coming soon',
                        style: TextStyle(color: c.textHint),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'callback',
                      child: Text('📞  Request a callback'),
                    ),
                  ],
            ),
            Expanded(
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.send,
                onSubmitted: _send,
                style: TextStyle(color: c.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  hintText:
                      _listening ? 'Listening…' : 'Pickup tomorrow evening…',
                  hintStyle: TextStyle(color: c.textSecondary, fontSize: 13.5),
                  filled: true,
                  fillColor: c.surfaceLight,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: _toggleMic,
              child: CircleAvatar(
                radius: 21,
                backgroundColor: _listening ? c.accent : AppColors.brandBlue,
                child: Icon(
                  _listening ? Icons.stop : Icons.mic,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () => _send(_controller.text),
              child: CircleAvatar(
                radius: 21,
                backgroundColor: AppColors.brandBlue,
                child: const Icon(Icons.send, color: Colors.white, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  final Color color;
  const _TypingDots({required this.color});
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ac = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();
  @override
  void dispose() {
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: context.colors.surfaceLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.border),
        ),
        child: AnimatedBuilder(
          animation: _ac,
          builder:
              (_, __) => Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  final t = ((_ac.value + i * 0.2) % 1.0);
                  final o = 0.3 + 0.7 * (t < 0.5 ? t * 2 : (1 - t) * 2);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: Opacity(
                      opacity: o,
                      child: CircleAvatar(
                        radius: 3.2,
                        backgroundColor: widget.color,
                      ),
                    ),
                  );
                }),
              ),
        ),
      ),
    );
  }
}
