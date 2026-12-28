import 'dart:convert';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/reverse_geocode.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/core/config/api_env.dart';

/// When the customer app asks "How should we iron your clothes?" (admin →
/// Care levels → Booking questions, AppConfig care_level_prompt).
enum CareLevelPrompt {
  /// Every booking, once (default).
  always,

  /// Only when no level was picked yet in this booking (Home, service page).
  ifNotChosen,

  /// Never; the pre-selected level is booked and can be changed on the
  /// summary's ironing row.
  off;

  static CareLevelPrompt parse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'if_not_chosen':
        return CareLevelPrompt.ifNotChosen;
      case 'off':
        return CareLevelPrompt.off;
      default:
        return CareLevelPrompt.always;
    }
  }
}

class AppConfigState {
  final Map<String, String> _values;
  final bool isLoaded;

  const AppConfigState({Map<String, String>? values, this.isLoaded = false})
    : _values = values ?? const {};

  String? getString(String key) => _values[key];

  /// Address-map tiles (server-switchable, see [mapTilesFrom]).
  MapTiles get mapTiles =>
      mapTilesFrom(_values['map_tile_url'], _values['map_tile_attribution']);

  int getInt(String key, {int fallback = 0}) {
    final v = _values[key];
    if (v == null) return fallback;
    return int.tryParse(v) ?? fallback;
  }

  double getDouble(String key, {double fallback = 0.0}) {
    final v = _values[key];
    if (v == null) return fallback;
    return double.tryParse(v) ?? fallback;
  }

  bool getBool(String key, {bool fallback = false}) {
    final v = _values[key];
    if (v == null) return fallback;
    return v == 'true' || v == '1';
  }

  List<String> getStringList(String key) {
    final v = _values[key];
    if (v == null) return [];
    try {
      final list = jsonDecode(v) as List<dynamic>;
      return list.cast<String>();
    } catch (_) {
      return [];
    }
  }

  // Convenience getters
  // ── Care levels → Booking questions (admin) ──
  CareLevelPrompt get careLevelPrompt =>
      CareLevelPrompt.parse(getString('care_level_prompt'));

  /// "Ironing is not included" reminder before booking without ironing.
  bool get careNoIroningReminder =>
      getString('care_no_ironing_reminder')?.trim().toLowerCase() != 'off';

  // ── Customer extras, switched on/off in web admin → Settings ──
  bool get savingsJarEnabled => getBool('savings_jar_enabled', fallback: true);

  // Home rewards ribbon: switched on/off and worded from admin Settings.
  bool get homeRewardsRibbonEnabled =>
      getBool('home_rewards_ribbon_enabled', fallback: true);
  String get homeRibbonScratchText =>
      _text('home_ribbon_scratch_text', 'You have {n} scratch card(s) waiting');
  String get homeRibbonSpinText =>
      _text('home_ribbon_spin_text', 'Your daily spin is ready');
  // Blank in admin = no ribbon when there's no spin or scratch card.
  // {free_order} becomes e.g. "6th" from the stamp-card settings, so the
  // ribbon can't promise a different order number than the real rule.
  String get homeRibbonText {
    var t =
        getString('home_ribbon_text') ??
        'Games, Pezvo Cash and your free {free_order} order';
    // Older saved defaults talked about coins: there are no coins any more.
    final lower = t.trim().toLowerCase();
    if (lower == 'games, coins and your free 6th order' ||
        lower == 'games, coins and your free {free_order} order') {
      t = 'Games, Pezvo Cash and your free {free_order} order';
    }
    t = t.replaceAll(RegExp(r'\bcoins\b', caseSensitive: false), 'Pezvo Cash');
    if (!t.contains('{free_order}')) return t;
    if (!loyaltyFreeOrderEnabled) return 'Games, Pezvo Cash and rewards';
    return t.replaceAll('{free_order}', _ordinal(loyaltyOrdersNeeded + 1));
  }

  // Stamp card (admin Settings → Free order card). Same keys as RewardsService.
  bool get loyaltyFreeOrderEnabled =>
      getBool('loyalty_free_order_enabled', fallback: true);
  int get loyaltyOrdersNeeded => getInt('loyalty_orders_needed', fallback: 5);

  static String _ordinal(int n) {
    final mod100 = n % 100;
    if (mod100 >= 11 && mod100 <= 13) return '${n}th';
    switch (n % 10) {
      case 1:
        return '${n}st';
      case 2:
        return '${n}nd';
      case 3:
        return '${n}rd';
      default:
        return '${n}th';
    }
  }

  bool get carePromiseEnabled =>
      getBool('care_promise_enabled', fallback: true);
  String get carePromiseTitle =>
      _text('care_promise_title', 'Pezvo care promise');
  String get carePromiseText => _text(
    'care_promise_text',
    'Every item checked, cleaned with care and returned on time. '
        'Not happy? Free re-clean.',
  );
  bool get giftCardsEnabled => getBool('gift_cards_enabled');

  /// Coupon OR wallet on one order (admin Settings; default on).
  bool get walletCouponExclusive =>
      getBool('wallet_coupon_exclusive', fallback: true);

  /// Most Pezvo Cash one order may use (admin Settings → Rewards (₹)): % of
  /// the items total and a ₹ cap. 0 = no limit. Same rule as WalletService.
  double get walletMaxPercentPerOrder =>
      getDouble('wallet_max_percent_per_order', fallback: 0);
  double get walletMaxRupeesPerOrder =>
      getDouble('wallet_max_rupees_per_order', fallback: 75);

  /// null = no limit.
  double? walletCapFor(double itemsTotal) {
    double? cap;
    if (walletMaxPercentPerOrder > 0) {
      cap = (itemsTotal * walletMaxPercentPerOrder / 100).floorToDouble();
    }
    if (walletMaxRupeesPerOrder > 0) {
      cap =
          cap == null || walletMaxRupeesPerOrder < cap
              ? walletMaxRupeesPerOrder
              : cap;
    }
    return cap;
  }

  String get festiveBannerTitle =>
      _text('festive_banner_title', 'Festive wardrobe care');
  String get festiveBannerSubtitle => _text(
    'festive_banner_subtitle',
    'Silks, sherwanis and lehengas cleaned with extra care',
  );
  String? get festiveBannerCode {
    final v = (_values['festive_banner_code'] ?? '').trim();
    return v.isEmpty ? null : v.toUpperCase();
  }

  /// On, and today is inside the optional start/end dates.
  bool festiveBannerLive([DateTime? now]) {
    if (!getBool('festive_banner_enabled')) return false;
    final today = now ?? DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    final start = DateTime.tryParse(_values['festive_banner_starts'] ?? '');
    final end = DateTime.tryParse(_values['festive_banner_ends'] ?? '');
    if (start != null && day.isBefore(start)) return false;
    if (end != null && day.isAfter(end)) return false;
    return true;
  }

  String _text(String key, String fallback) {
    final v = (_values[key] ?? '').trim();
    return v.isEmpty ? fallback : v;
  }

  // ── Rewards (₹), admin Settings → Rewards (₹). Every reward is Pezvo Cash
  // in rupees; there are no coins and no tiers. Defaults match the API.

  /// Cashback % of what the customer paid, credited after delivery. 0 = off.
  double get cashbackPercent => getDouble('cashback_percent', fallback: 1);

  /// Welcome money at sign-up, ₹.
  int get welcomeWalletAmount =>
      getDouble('welcome_wallet_amount', fallback: 300).floor();
  int get welcomeWalletExpiryDays =>
      getInt('welcome_wallet_expiry_days', fallback: 90);

  /// Refer & earn: ₹ for the person who shared the code.
  int get referralRewardRupees =>
      getDouble('referral_reward_rupees', fallback: 100).floor();
  int get referralFriendRewardRupees =>
      getDouble('referral_friend_reward_rupees', fallback: 0).floor();

  /// The friend's order must be at least this (₹) to unlock the reward.
  int get referralMinOrderRupees =>
      getDouble('referral_min_order_rupees', fallback: 299).floor();

  /// "delivered" (default) or "placed".
  String get referralCreditOn =>
      (getString('referral_credit_on') ?? 'delivered').trim().toLowerCase() ==
              'placed'
          ? 'placed'
          : 'delivered';

  bool get goldenHourEnabled => getBool('golden_hour_enabled', fallback: true);
  int get goldenHourRupees =>
      goldenHourEnabled
          ? getDouble('golden_hour_rupees', fallback: 10).floor()
          : 0;

  /// Daily check-in ₹ for day 1..N. After the last day the last amount repeats.
  List<int> get streakRewardsRupees {
    final raw = _values['streak_rewards_rupees'];
    if (raw != null) {
      try {
        final list =
            (jsonDecode(raw) as List<dynamic>)
                .map((e) => num.tryParse(e.toString())?.floor() ?? 0)
                .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }
    return const [1, 1, 2, 2, 3, 5, 10];
  }

  bool get gamesEnabled => getBool('games_enabled', fallback: true);
  int get gameMaxRupeesPerPlay =>
      getDouble('game_max_rupees_per_play', fallback: 2).floor();
  int get gameMaxRupeesPerDay =>
      getDouble('game_max_rupees_per_day', fallback: 5).floor();
  int get gameMaxPlaysPerDay => getInt('game_max_plays_per_day', fallback: 3);

  /// Refer & earn texts (admin-editable). Null when never set.
  String? get referTitle => _opt('refer_title');
  String? get referSubtitle => _opt('refer_subtitle');
  String? get referShareText => _opt('refer_share_text');

  String? _opt(String key) {
    final v = (_values[key] ?? '').trim();
    return v.isEmpty ? null : v;
  }

  int get studentDiscountPercent =>
      getInt('student_discount_percent', fallback: 20);

  /// Express charge as % of the items total (admin Settings → Charges & GST).
  /// Same key and rule OrderService uses; 0 = express is free.
  double get expressChargePercent =>
      getDouble('express_charge_percent', fallback: 0);
  double expressChargeFor(double itemsTotal) =>
      itemsTotal * expressChargePercent / 100;

  /// Short price tag for the express option, e.g. "FREE" or "+10%".
  String get expressPriceLabel =>
      expressChargePercent > 0
          ? '+${expressChargePercent.toStringAsFixed(expressChargePercent % 1 == 0 ? 0 : 1)}%'
          : 'FREE';
  int get deliveryHoursStandard =>
      getInt('delivery_hours_standard', fallback: 48);
  int get deliveryHoursSpecialty =>
      getInt('delivery_hours_specialty', fallback: 72);
  int get deliveryHoursExpress =>
      getInt('delivery_hours_express', fallback: 24);
  int get minOrderItems => getInt('min_order_items', fallback: 3);
  // Minimum order value (rupees) surfaced at booking for skip-count orders.
  // Nullable-by-convention: returns 0 when the backend hasn't set it, and
  // callers only render the note when it's > 0.
  double get minOrderValue => getDouble('min_order_value', fallback: 0);
  // Urgent / ASAP pickup. Enabled toggles the "As soon as possible" option;
  // fee is the flat charge (₹0 = free). Operating hours (local, 0-23) gate when
  // the option is offered so no one books urgent when no one can dispatch.
  /// What Home does with the active-order card while a top banner is live:
  /// "hide" (banner replaces the card), "below" (banner first, then the card)
  /// or "above" (card stays on top). Admin-controlled via Settings.
  String get activeOrderWithBanner {
    final v =
        (getString('home_active_order_with_banner') ?? 'hide')
            .trim()
            .toLowerCase();
    return const {'hide', 'below', 'above'}.contains(v) ? v : 'hide';
  }

  bool get urgentPickupEnabled =>
      getBool('urgent_pickup_enabled', fallback: true);
  double get urgentPickupFee => getDouble('urgent_pickup_fee', fallback: 0);
  int get urgentHoursOpen => getInt('urgent_hours_open', fallback: 8);
  int get urgentHoursClose => getInt('urgent_hours_close', fallback: 21);
  List<String> get serviceAreas => getStringList('service_areas');

  String getAiTip(String timeContext) {
    return getString('ai_tip_$timeContext') ?? 'Schedule a Pezvo pickup today!';
  }

  // Dynamic content
  List<dynamic> getJsonList(String key) {
    final v = _values[key];
    if (v == null) return [];
    try {
      return jsonDecode(v) as List<dynamic>;
    } catch (_) {
      return [];
    }
  }

  Map<String, dynamic> getJsonMap(String key) {
    final v = _values[key];
    if (v == null) return {};
    try {
      return jsonDecode(v) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  List<dynamic> get howItWorks => getJsonList('how_it_works');

  List<dynamic> get beforeAfterShowcase => getJsonList('before_after_showcase');
  String get announcementText => getString('announcement_text') ?? '';
  String get announcementType => getString('announcement_type') ?? 'info';
  String get contactPhone =>
      getString('contact_phone') ??
      const String.fromEnvironment('SUPPORT_PHONE');

  /// Logo uploaded in admin (Settings → Brand logo), as a full URL. Null when
  /// none is uploaded: show the logo built into the app.
  String? get brandLogoUrl {
    final raw = getString('brand_logo_url')?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('http')) return raw;
    return '${ApiEnv.baseUrl}$raw';
  }

  String get contactEmail =>
      getString('contact_email') ??
      const String.fromEnvironment('SUPPORT_EMAIL');
  String get operatingStart => getString('operating_start') ?? '08:00';
  String get operatingEnd => getString('operating_end') ?? '21:00';
  String get minAppVersion => getString('min_app_version') ?? '1.0.0';
  bool get forceUpdate => getBool('force_update');

  // UPI payments — merchant VPA + payee name used to build the `upi://pay`
  // QR shown at pickup/delivery. Set from the admin Settings page; empty
  // until configured (the "Pay via UPI" button stays hidden when empty).
  String get upiVpa => getString('upi_vpa') ?? '';
  String get upiPayeeName => getString('upi_payee_name') ?? 'Pezvo';

  // Force-update gate. `min_supported_build` is the lowest build number
  // allowed to keep running; anything below it is hard-blocked with the
  // update screen. 0 (the default) disables the gate entirely so a missing
  // or unreachable config never locks anyone out. Set from admin to force
  // old clients to update without shipping a new build.
  int get minSupportedBuild => getInt('min_supported_build', fallback: 0);
  // Soft-update nudge. When the installed build is at/above min_supported_build
  // but BELOW recommended_build, we show a dismissible "Update available"
  // prompt (not a hard block). 0 disables the soft nudge.
  int get recommendedBuild => getInt('recommended_build', fallback: 0);

  // ── Invoice / tax (admin-configurable) ──
  // Whether GST/tax is charged on invoices. Off by default → plain bill.
  bool get taxEnabled => getBool('tax_enabled', fallback: false);
  // Total GST %, split as CGST + SGST on the invoice. Only used when enabled.
  double get taxPercent => double.tryParse(getString('tax_percent') ?? '') ?? 0;
  String get gstin => getString('gstin') ?? '';
  String get invoiceBusinessName =>
      getString('invoice_business_name') ?? 'Pezvo';
  String get invoicePrefix => getString('invoice_prefix') ?? 'PEZVO';
  // Store links for the "Update" button. Set once the app is published.
  // iOS uses the numeric App Store ID; Android the package name.
  String get iosAppStoreId => getString('ios_app_store_id') ?? '';
  String get androidPackageName =>
      getString('android_package_name') ?? 'com.pezvo.customer';

  // Care & Service Terms — the consent shown at checkout. `care_terms_version`
  // bumps whenever the terms change so we can re-prompt customers who accepted
  // an older version. Title + text are fully admin-editable via remote config;
  // the fallback text below is the baseline shipped with the app.
  String get careTermsVersion => getString('care_terms_version') ?? '1';
  String get careTermsTitle =>
      getString('care_terms_title') ?? 'Care & Service Terms';
  String get careTermsText =>
      getString('care_terms_text') ??
      "Cleaning risk: Some fabrics may shrink, bleed or change texture. We take reasonable care but cannot guarantee against inherent risks.\n"
          "Delicate & special items: Silk, wool, leather, embellished, beaded and wedding wear are cleaned at the owner's risk.\n"
          "Pre-existing damage & stains: Existing damage may worsen and some stains are permanent.\n"
          "Pockets & valuables: Please empty pockets; we are not responsible for items left inside.\n"
          "Count & price at pickup: The final item count and price are confirmed by the rider at pickup.\n"
          "Turnaround & unclaimed items: Timelines are estimates; unclaimed items may be disposed of after 30 days.";

  AppConfigState copyWith({Map<String, String>? values, bool? isLoaded}) {
    return AppConfigState(
      values: values ?? _values,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

class AppConfigNotifier extends StateNotifier<AppConfigState> {
  final Dio _dio;

  AppConfigNotifier(this._dio) : super(const AppConfigState()) {
    _initialize();
  }

  Future<void> _initialize() async {
    await _loadFromCache();
    if (mounted) await refresh();
  }

  static const _cacheKey = 'app_config_cache';

  Future<void> _loadFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    if (mounted && cached != null) {
      try {
        final map = (jsonDecode(cached) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v.toString()),
        );
        state = state.copyWith(values: map, isLoaded: true);
      } catch (_) {}
    }
  }

  Future<void> refresh() async {
    try {
      final response = await _dio.get('/api/config');
      if (response.statusCode == 200) {
        final body = response.data;
        Map<String, String>? data;
        if (body is Map<String, dynamic>) {
          final inner = body['data'];
          if (inner is Map<String, dynamic>) {
            data = inner.map((k, v) => MapEntry(k, v.toString()));
          }
        }
        if (mounted && data != null) {
          state = state.copyWith(values: data, isLoaded: true);
          // Cache
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_cacheKey, jsonEncode(data));
        }
      }
    } catch (_) {
      // Use cached/default values
    }
  }
}

/// Cashback is on (admin cashback_percent > 0). For plain widgets that have
/// no WidgetRef; true when there's no ProviderScope (default is 1%).
bool cashbackOnIn(BuildContext context) {
  try {
    return ProviderScope.containerOf(
          context,
          listen: false,
        ).read(appConfigProvider).cashbackPercent >
        0;
  } catch (_) {
    return true;
  }
}

final appConfigProvider =
    StateNotifierProvider<AppConfigNotifier, AppConfigState>((ref) {
      return AppConfigNotifier(ref.watch(dioProvider));
    });
