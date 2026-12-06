/// One admin-managed offer ribbon from `GET /api/offer-ribbons`.
///
/// Parsing is defensive: the API is new, so missing or malformed fields fall
/// back to safe defaults and unknown screen tokens are dropped.
class OfferRibbon {
  const OfferRibbon({
    required this.id,
    required this.version,
    required this.text,
    this.code,
    this.minOrderAmount = 0,
    this.maxDiscountAmount = 0,
    this.discountType = '',
    this.discountValue = 0,
    this.actionType = OfferAction.applyCode,
    this.actionValue,
    this.style = OfferStyle.gold,
    this.homeStyle = 'ribbon',
    this.ticketTitle,
    this.ticketSubtitle,
    this.screens = const {},
    this.showSideTab = false,
    this.cornerLabel,
    this.cornerServiceIds = const [],
    this.cornerOnBookCard = false,
    this.cornerOnRewardsCard = false,
    this.endsAt,
    this.showCountdown = false,
    this.dismissible = false,
  });

  final String id;
  final String version;
  final String text;
  final String? code;
  final double minOrderAmount;
  final double maxDiscountAmount;
  final String discountType;
  final double discountValue;
  final String actionType;
  final String? actionValue;
  final String style;
  final String homeStyle;
  final String? ticketTitle;
  final String? ticketSubtitle;
  final Set<String> screens;
  final bool showSideTab;
  final String? cornerLabel;
  final List<String> cornerServiceIds;
  final bool cornerOnBookCard;
  final bool cornerOnRewardsCard;
  final DateTime? endsAt;
  final bool showCountdown;
  final bool dismissible;

  /// Screens the app knows how to place a ribbon on.
  static const knownScreens = {
    'home',
    'services',
    'summary',
    'orders',
    'order_card',
    'profile',
    'rewards',
  };

  bool get isTicket => homeStyle == 'ticket';
  bool get hasCode => code != null && code!.isNotEmpty;
  bool get hasSash => cornerLabel != null && cornerLabel!.isNotEmpty;

  /// Shared-preferences key used to hide this ribbon (per id + version).
  String get hideKey => 'offer_ribbon_hidden_${id}_$version';

  bool isApplied(String? couponCode) =>
      hasCode &&
      couponCode != null &&
      couponCode.trim().toUpperCase() == code!.trim().toUpperCase();

  bool sashOnService(String serviceId) {
    if (!hasSash) return false;
    final id = serviceId.toLowerCase();
    return cornerServiceIds.any((s) => s == 'all' || s == id);
  }

  /// Best-known "up to" saving, or null when it can't be stated.
  double? get savingUpTo {
    if (maxDiscountAmount > 0) return maxDiscountAmount;
    if (discountType == 'flat' && discountValue > 0) return discountValue;
    return null;
  }

  factory OfferRibbon.fromJson(Map<String, dynamic> j) {
    String? str(String k) {
      final v = j[k];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    double num_(String k) {
      final v = j[k];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0;
      return 0;
    }

    bool flag(String k, {bool fallback = false}) {
      final v = j[k];
      if (v is bool) return v;
      if (v is num) return v != 0;
      if (v is String) {
        final s = v.toLowerCase();
        if (s == 'true' || s == '1') return true;
        if (s == 'false' || s == '0') return false;
      }
      return fallback;
    }

    List<String> list(String k) {
      final v = j[k];
      Iterable<dynamic> raw;
      if (v is List) {
        raw = v;
      } else if (v is String) {
        raw = v.split(',');
      } else {
        return const [];
      }
      return raw
          .map((e) => e?.toString().trim().toLowerCase() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }

    final action = (str('actionType') ?? OfferAction.applyCode).toLowerCase();
    final style = (str('style') ?? OfferStyle.gold).toLowerCase();
    return OfferRibbon(
      id: str('id') ?? '',
      version: str('version') ?? '0',
      text: str('text') ?? '',
      code: str('code')?.toUpperCase(),
      minOrderAmount: num_('minOrderAmount'),
      maxDiscountAmount: num_('maxDiscountAmount'),
      discountType: (str('discountType') ?? '').toLowerCase(),
      discountValue: num_('discountValue'),
      actionType: OfferAction.all.contains(action) ? action : OfferAction.none,
      actionValue: str('actionValue'),
      style: OfferStyle.all.contains(style) ? style : OfferStyle.gold,
      homeStyle: (str('homeStyle') ?? 'ribbon').toLowerCase(),
      ticketTitle: str('ticketTitle'),
      ticketSubtitle: str('ticketSubtitle'),
      screens: list('screens').where(knownScreens.contains).toSet(),
      showSideTab: flag('showSideTab'),
      cornerLabel: str('cornerLabel'),
      cornerServiceIds: list('cornerServiceIds'),
      cornerOnBookCard: flag('cornerOnBookCard'),
      cornerOnRewardsCard: flag('cornerOnRewardsCard'),
      endsAt: DateTime.tryParse(str('endsAt') ?? '')?.toUtc(),
      showCountdown: flag('showCountdown'),
      // Offers can't be hidden by the customer (no ✕ on ribbons).
      dismissible: false,
    );
  }
}

class OfferAction {
  static const applyCode = 'apply_code';
  static const route = 'route';
  static const url = 'url';
  static const none = 'none';
  static const all = {applyCode, route, url, none};
}

class OfferStyle {
  static const gold = 'gold';
  static const teal = 'teal';
  static const cream = 'cream';
  static const all = {gold, teal, cream};
}

/// The whole response: items plus the server clock offset for countdowns.
class OfferRibbonFeed {
  const OfferRibbonFeed({
    this.items = const [],
    this.serverOffset = Duration.zero,
  });

  static const empty = OfferRibbonFeed();

  final List<OfferRibbon> items;

  /// serverNow − device now, measured when the response arrived.
  final Duration serverOffset;

  DateTime now() => DateTime.now().toUtc().add(serverOffset);

  /// Accepts `{serverNow, items}` or the API's `{success, data: {...}}`
  /// wrapper. Anything unexpected becomes an empty feed.
  factory OfferRibbonFeed.fromBody(dynamic body) {
    dynamic root = body;
    if (root is Map && root['data'] != null && root['items'] == null) {
      root = root['data'];
    }
    List<dynamic> raw = const [];
    DateTime? serverNow;
    if (root is Map) {
      final items = root['items'];
      if (items is List) raw = items;
      final sn = root['serverNow'];
      if (sn is String) serverNow = DateTime.tryParse(sn)?.toUtc();
    } else if (root is List) {
      raw = root;
    }
    final items =
        raw
            .whereType<Map>()
            .map((m) {
              try {
                return OfferRibbon.fromJson(Map<String, dynamic>.from(m));
              } catch (_) {
                return null;
              }
            })
            .whereType<OfferRibbon>()
            .where((r) => r.id.isNotEmpty && r.text.isNotEmpty)
            // An apply_code ribbon without a code can't do anything.
            .where((r) => r.actionType != OfferAction.applyCode || r.hasCode)
            .toList();
    return OfferRibbonFeed(
      items: items,
      serverOffset:
          serverNow == null
              ? Duration.zero
              : serverNow.difference(DateTime.now().toUtc()),
    );
  }
}

/// "2d 04h" (or "04h 12m" under a day); null when not within 7 days.
String? countdownLabel(DateTime? endsAt, DateTime now) {
  if (endsAt == null) return null;
  final left = endsAt.difference(now);
  if (left.isNegative || left > const Duration(days: 7)) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  if (left.inDays >= 1) {
    return '${left.inDays}d ${two(left.inHours % 24)}h';
  }
  return '${two(left.inHours)}h ${two(left.inMinutes % 60)}m';
}
