import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/scroll_down_cue.dart';
import 'package:flutter/services.dart';
import 'package:pezvo_app/core/services/analytics.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/widgets/garment_icon.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/core/widgets/service_promise.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_compare.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/corner_sash.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/offer_ribbon_bar.dart';

// ─── Shared helpers ──────────────────────────────────────────────────────────

const _categoryLabels = {
  'clothes': 'Clothes',
  'home_linen': 'Home linen',
  'specialty': 'Specialty',
};

String _categoryLabel(String c) =>
    _categoryLabels[c] ??
    (c.isEmpty
        ? 'Other'
        : '${c[0].toUpperCase()}${c.substring(1).replaceAll('_', ' ')}');

/// Price of one item: its own price, else the service's base price.
double _itemPrice(ServiceModel s, double? override) =>
    override ?? s.pricePerPiece;

/// With a live offer: the cheapest item at the default level, at its offer
/// price, plus that item's list price (crossed). null without offers.
({double price, double list})? _fromOffer(ServiceModel s) {
  if (s.liveOffers.isEmpty) return null;
  final code = s.defaultCareLevel?.code;
  ({double price, double list})? best;
  for (final g in s.garmentTypes) {
    if (!g.isActive) continue;
    final p = s.priceAt(g, code);
    if (best == null || p < best.price) {
      best = (price: p, list: s.listPriceAt(g, code));
    }
  }
  return best;
}

/// Crossed "from" price on a tile, only when its cheapest item is on offer.
String? _fromWas(ServiceModel s) {
  final o = _fromOffer(s);
  return o != null && o.price < o.list ? _rupees(o.list) : null;
}

double _fromPrice(ServiceModel s) {
  final offer = _fromOffer(s);
  if (offer != null) return offer.price;
  // Care levels: "from" the default level's cheapest item (from the API).
  final level = s.defaultCareLevel;
  if (level != null) {
    if (level.fromPrice > 0) return level.fromPrice;
    final atLevel = [
      for (final g in s.garmentTypes)
        if (g.isActive) s.priceAt(g, level.code),
    ];
    if (atLevel.isNotEmpty) return atLevel.reduce((a, b) => a < b ? a : b);
  }
  final prices = [
    for (final g in s.garmentTypes)
      if (g.isActive) _itemPrice(s, g.priceOverride),
  ];
  if (prices.isEmpty) return s.pricePerPiece;
  return prices.reduce((a, b) => a < b ? a : b);
}

/// Price shown on a care level card: the first item's price at the level
/// ("Shirt ₹22"), else the level's per-piece rate.
String _cardPriceLabel(ServiceModel s, CareLevelModel l) {
  final items = carePricedItems(s);
  if (items.isNotEmpty) {
    final price = s.priceAt(items.first, l.code);
    final list = s.listPriceAt(items.first, l.code);
    return price < list
        ? '${items.first.name} ${_rupees(price)} (was ${_rupees(list)})'
        : '${items.first.name} ${_rupees(price)}';
  }
  final rate = l.pricePerPiece > 0 ? l.pricePerPiece : l.fromPrice;
  return '${_rupees(rate)}/pc';
}

String _rupees(double v) =>
    '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

/// Turnaround from the admin settings: specialty items take longer.
String _turnaround(ServiceModel s, AppConfigState config) {
  final hrs =
      s.category == 'specialty'
          ? config.deliveryHoursSpecialty
          : config.deliveryHoursStandard;
  return hrs % 24 == 0 && hrs > 48 ? '${hrs ~/ 24} days' : '$hrs hrs';
}

// ─── Catalog (Services tab) ──────────────────────────────────────────────────

/// Browse-only list of services and prices. Booking starts from a service's
/// page ("Book pickup with …") or from home.
class ServicesCatalogScreen extends ConsumerStatefulWidget {
  const ServicesCatalogScreen({super.key, this.guest = false});

  /// Opened before login (from the login screen): adds a close button and a
  /// Log in action; booking asks for login at the address step.
  final bool guest;

  @override
  ConsumerState<ServicesCatalogScreen> createState() =>
      _ServicesCatalogScreenState();
}

class _ServicesCatalogScreenState extends ConsumerState<ServicesCatalogScreen> {
  String _base(BuildContext context) =>
      widget.guest ? '/browse' : '/home/services';

  String _category = 'all';
  String _query = '';
  Timer? _searchLog;

  /// Logs a search once typing pauses, with how many services matched.
  void _logSearch(String q, int results) {
    _searchLog?.cancel();
    final term = q.trim().toLowerCase();
    if (term.length < 2) return;
    _searchLog = Timer(const Duration(milliseconds: 900), () {
      Analytics().track('search', {
        'term': term,
        'results': results,
        'found': results > 0,
        'surface': 'catalog',
      });
    });
  }

  final _search = TextEditingController();
  // Grid (original card layout) by default; the choice is remembered.
  bool _grid = true;
  static const _viewKey = 'services_view_grid';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool(_viewKey);
      if (v != null && mounted) setState(() => _grid = v);
    });
  }

  void _setGrid(bool v) {
    setState(() => _grid = v);
    SharedPreferences.getInstance().then((p) => p.setBool(_viewKey, v));
  }

  List<String> _matchedItems(ServiceModel s, String q) =>
      q.isEmpty
          ? const []
          : s.garmentTypes
              .where((g) => g.name.toLowerCase().contains(q))
              .map((g) => '${g.name} ${_rupees(s.priceAt(g, null))}')
              .toList();

  @override
  void dispose() {
    _searchLog?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// A guest heading to login keeps their basket: after login they go
  /// straight back to their booking.
  void _rememberBooking() =>
      PendingCheckout.rememberBooking(ref.read(createOrderFlowProvider));

  bool _matches(ServiceModel s) {
    if (_category != 'all' && s.category != _category) return false;
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return s.name.toLowerCase().contains(q) ||
        s.label.toLowerCase().contains(q) ||
        s.description.toLowerCase().contains(q) ||
        s.garmentTypes.any((g) => g.name.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final config = ref.watch(appConfigProvider);
    final async = ref.watch(bookableServicesProvider);
    final all =
        (async.valueOrNull ?? const <ServiceModel>[])
            .where((s) => s.isActive)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final categories = [
      'all',
      ...{for (final s in all) s.category},
    ];
    final shown = all.where(_matches).toList();
    final q = _query.trim().toLowerCase();

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading:
            widget.guest
                ? IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    // Login comes next: bring them back to their booking.
                    _rememberBooking();
                    context.canPop()
                        ? context.pop()
                        : context.go('/auth/email');
                  },
                )
                : null,
        actions: [
          if (widget.guest)
            TextButton(
              onPressed: () {
                _rememberBooking();
                context.go('/auth/email');
              },
              child: const Text('Log in'),
            ),
          _ViewSwitch(grid: _grid, onChanged: _setGrid),
          const SizedBox(width: 12),
        ],
        // Guests also get Close + Log in + the view switch: shrink to fit
        // instead of cutting the title to "Services & ...".
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            'Services & prices',
            maxLines: 1,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ),
      ),
      // Basket carried across services: shows once anything is added.
      bottomNavigationBar:
          ref.watch(createOrderFlowProvider.select((f) => f.totalItemCount)) > 0
              ? _CatalogBasket()
              : null,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(bookableServicesProvider.future),
        // Bouncing arrow at the bottom right until the first scroll, so
        // customers know more services are below.
        child: ScrollDownCue(
          builder: (context, scroll) => ListView(
          controller: scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            const OfferRibbonBar(
              screen: 'services',
              margin: EdgeInsets.only(bottom: 10),
            ),
            TextField(
              controller: _search,
              onChanged: (v) {
                setState(() => _query = v);
                _logSearch(v, all.where(_matches).length);
              },
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                hintText: 'Search “saree”, “blazer”, “curtains”',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon:
                    _query.isEmpty
                        ? null
                        : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed:
                              () => setState(() {
                                _search.clear();
                                _query = '';
                              }),
                        ),
                filled: true,
                fillColor: c.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.border),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(cat == 'all' ? 'All' : _categoryLabel(cat)),
                        selected: _category == cat,
                        showCheckmark: false,
                        onSelected: (_) {
                          setState(() => _category = cat);
                          Analytics().track('category_filtered', {
                            'category': cat,
                          });
                        },
                        selectedColor: c.primary,
                        labelStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color:
                              _category == cat
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : c.textPrimary,
                        ),
                        backgroundColor: c.surface,
                        side: BorderSide(
                          color: _category == cat ? c.primary : c.border,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (async.isLoading && all.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded, size: 40, color: c.textHint),
                    const SizedBox(height: 8),
                    Text(
                      'Nothing matches “$_query”.',
                      style: TextStyle(color: c.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Book anyway: the rider can take anything we clean.',
                      style: TextStyle(fontSize: 13, color: c.textHint),
                    ),
                  ],
                ),
              )
            else if (_grid)
              for (var r = 0; r < shown.length; r += 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var k = r; k < r + 2; k++) ...[
                          if (k > r) const SizedBox(width: 10),
                          Expanded(
                            child:
                                k < shown.length
                                    ? OfferServiceSash(
                                      serviceId: shown[k].id,
                                      radius: 18,
                                      child: _ServiceTileCard(
                                        service: shown[k],
                                        turnaround: _turnaround(
                                          shown[k],
                                          config,
                                        ),
                                        matchedItems: _matchedItems(
                                          shown[k],
                                          q,
                                        ),
                                        onTap:
                                            () => context.push(
                                              '${_base(context)}/${shown[k].id}',
                                            ),
                                      ),
                                    )
                                    : const SizedBox(),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
            else
              for (final s in shown)
                OfferServiceSash(
                  serviceId: s.id,
                  radius: 18,
                  child: _ServiceRow(
                    service: s,
                    turnaround: _turnaround(s, config),
                    matchedItems: _matchedItems(s, q),
                    onTap: () => context.push('${_base(context)}/${s.id}'),
                  ),
                ),
            const SizedBox(height: 8),
            Text(
              'Free pickup and delivery. Final bill after the rider counts.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

/// Grid / list switch beside the title.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.grid, required this.onChanged});
  final bool grid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget seg(bool forGrid, IconData icon, String tip) {
      final on = grid == forGrid;
      return Tooltip(
        message: tip,
        child: Semantics(
          selected: on,
          button: true,
          label: tip,
          child: InkWell(
            onTap: () => onChanged(forGrid),
            child: Container(
              width: 44,
              height: 36,
              alignment: Alignment.center,
              color: on ? c.primary : Colors.transparent,
              child: Icon(
                icon,
                size: 20,
                color:
                    on
                        ? Theme.of(context).colorScheme.onPrimary
                        : c.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            seg(true, Icons.grid_view_rounded, 'Grid view'),
            seg(false, Icons.view_agenda_outlined, 'List view'),
          ],
        ),
      ),
    );
  }
}

String _unit(ServiceModel s) {
  final n = s.name.toLowerCase();
  if (n.contains('shoe')) return '/pair';
  if (n.contains('carpet') || n.contains('sofa')) return '';
  return '/pc';
}

Widget _iconBubble(ServiceModel s, {double size = 46}) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    color: Colors.white.withValues(alpha: .12),
    border: Border.all(color: Colors.white.withValues(alpha: .18)),
  ),
  child: Icon(serviceIcon(s.name), color: Colors.white, size: size * .48),
);

/// Grid card: filled teal with a gold edge, everything inside.
class _ServiceTileCard extends StatelessWidget {
  const _ServiceTileCard({
    required this.service,
    required this.turnaround,
    required this.matchedItems,
    required this.onTap,
  });
  final ServiceModel service;
  final String turnaround;
  final List<String> matchedItems;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final price = _rupees(_fromPrice(service));
    return PremiumCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      semanticLabel:
          '${service.label}, from $price, ready in $turnaround. Open prices',
      child: Column(
        children: [
          _iconBubble(service, size: 36),
          const SizedBox(height: 6),
          Text(
            service.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            turnaround,
            style: const TextStyle(fontSize: 12, color: premiumSoft),
          ),
          if (matchedItems.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              matchedItems.take(2).join(' · '),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: GoldTones.light,
              ),
            ),
          ],
          const Spacer(),
          const SizedBox(height: 8),
          // "from" sits beside the price (one line instead of two) to keep
          // the card short.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'from ',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withValues(alpha: .7),
                  ),
                ),
                GoldPriceTag(
                  price: price,
                  was: _fromWas(service),
                  unit: _unit(service),
                  onTeal: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// List row: the same premium card, laid out horizontally.
class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.service,
    required this.turnaround,
    required this.matchedItems,
    required this.onTap,
  });
  final ServiceModel service;
  final String turnaround;
  final List<String> matchedItems;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final price = _rupees(_fromPrice(service));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PremiumCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        semanticLabel:
            '${service.label}, from $price, ready in $turnaround. Open prices',
        child: Row(
          children: [
            _iconBubble(service, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    service.label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (service.description.isNotEmpty) service.description,
                      turnaround,
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12.5, color: premiumSoft),
                  ),
                  if (matchedItems.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      matchedItems.take(3).join('  ·  '),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: GoldTones.light,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            GoldPriceTag(
            price: price,
            was: _fromWas(service),
            unit: _unit(service),
            onTeal: true,
          ),
          ],
        ),
      ),
    );
  }
}

// ─── Service detail: add items straight from here ───────────────────────────

/// One item the customer picks, with its variants folded together:
/// "Saree (Normal)", "Saree (Heavy)"… become one "Saree" row with type chips.
class _ItemGroup {
  _ItemGroup(this.name);
  final String name;
  final List<GarmentTypeModel> variants = [];
  final List<String> labels = [];
}

final _variantPattern = RegExp(r'^(.*?)\s*\(([^)]+)\)\s*$');

List<_ItemGroup> _groupItems(ServiceModel s) {
  final items =
      s.garmentTypes.where((g) => g.isActive).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  final groups = <String, _ItemGroup>{};
  for (final g in items) {
    final m = _variantPattern.firstMatch(g.name);
    final base = (m?.group(1) ?? g.name).trim();
    final label = (m?.group(2) ?? '').trim();
    final group = groups.putIfAbsent(
      base.toLowerCase(),
      () => _ItemGroup(base),
    );
    group.variants.add(g);
    group.labels.add(label);
  }
  return groups.values.toList();
}

class ServiceDetailScreen extends ConsumerStatefulWidget {
  const ServiceDetailScreen({super.key, required this.serviceId});
  final String serviceId;

  @override
  ConsumerState<ServiceDetailScreen> createState() =>
      _ServiceDetailScreenState();
}

class _ServiceDetailScreenState extends ConsumerState<ServiceDetailScreen> {
  // Service shown here; the switcher changes it in place (basket is shared).
  late String _serviceId = widget.serviceId;
  String? _loggedViewId;

  void _logView(ServiceModel s, {bool switched = false}) {
    if (_loggedViewId == s.id) return;
    _loggedViewId = s.id;
    Analytics().track('service_viewed', {
      'service_name': s.name,
      'via': switched ? 'switcher' : 'open',
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final config = ref.watch(appConfigProvider);
    final async = ref.watch(bookableServicesProvider);
    final all =
        (async.valueOrNull ?? const <ServiceModel>[])
            .where((s) => s.isActive)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final service = all.where((s) => s.id == _serviceId).firstOrNull;
    if (service != null) _logView(service);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          service?.label ?? 'Service',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
        bottom:
            all.length > 1
                ? PreferredSize(
                  preferredSize: const Size.fromHeight(52),
                  child: _ServiceSwitcher(
                    services: all,
                    selectedId: _serviceId,
                    onSelected: (id) {
                      final to = all.firstWhere((s) => s.id == id);
                      Analytics().track('service_switched', {
                        'from': service?.name,
                        'service_name': to.name,
                      });
                      setState(() => _serviceId = id);
                      _logView(to, switched: true);
                    },
                  ),
                )
                : null,
      ),
      body:
          service == null
              ? Center(
                child:
                    async.isLoading
                        ? const CircularProgressIndicator()
                        : Text(
                          'This service isn’t available right now.',
                          style: TextStyle(color: c.textSecondary),
                        ),
              )
              : _DetailBody(
                key: ValueKey(service.id),
                service: service,
                config: config,
              ),
      bottomNavigationBar:
          service == null ? null : _BasketBar(service: service),
    );
  }
}

/// Number of items in the basket for one service.
int _serviceItemCount(Map<String, int> counts, String serviceId) {
  var n = 0;
  counts.forEach((k, v) {
    if (k.startsWith('${serviceId}_')) n += v;
  });
  return n;
}

/// Horizontal strip of all services: switch to Steam Press, Wash & Fold… from
/// here and keep adding to the same basket, no need to go back.
class _ServiceSwitcher extends ConsumerWidget {
  const _ServiceSwitcher({
    required this.services,
    required this.selectedId,
    required this.onSelected,
  });
  final List<ServiceModel> services;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final counts = ref.watch(
      createOrderFlowProvider.select((f) => f.garmentCounts),
    );
    return SizedBox(
      height: 52,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(
          children: [
            for (final s in services)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Builder(
                  builder: (context) {
                    final on = s.id == selectedId;
                    if (on) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (context.mounted) {
                          Scrollable.ensureVisible(
                            context,
                            alignment: .5,
                            duration: const Duration(milliseconds: 200),
                          );
                        }
                      });
                    }
                    final n = _serviceItemCount(counts, s.id);
                    final fg =
                        on
                            ? Theme.of(context).colorScheme.onPrimary
                            : c.textPrimary;
                    return ChoiceChip(
                      selected: on,
                      showCheckmark: false,
                      onSelected: (_) {
                        if (!on) {
                          HapticFeedback.selectionClick();
                          onSelected(s.id);
                        }
                      },
                      avatar: Icon(serviceIcon(s.name), size: 16, color: fg),
                      label: Text(n > 0 ? '${s.label} · $n' : s.label),
                      tooltip:
                          n > 0
                              ? '${s.label}, $n in basket'
                              : 'Show ${s.label}',
                      selectedColor: c.primary,
                      backgroundColor: c.surface,
                      side: BorderSide(
                        color:
                            on
                                ? c.primary
                                : (n > 0 ? AppColors.gold : c.border),
                        width: n > 0 && !on ? 1.5 : 1,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _ItemSort { none, priceLow, priceHigh }

class _DetailBody extends ConsumerStatefulWidget {
  const _DetailBody({super.key, required this.service, required this.config});
  final ServiceModel service;
  final AppConfigState config;

  @override
  ConsumerState<_DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<_DetailBody> {
  final _search = TextEditingController();
  Timer? _searchLog;
  String _query = '';
  bool _addedOnly = false;
  _ItemSort _sort = _ItemSort.none;

  @override
  void dispose() {
    _searchLog?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _logSearch(String q) {
    _searchLog?.cancel();
    final term = q.trim().toLowerCase();
    if (term.length < 2) return;
    _searchLog = Timer(const Duration(milliseconds: 900), () {
      final results =
          _groupItems(widget.service)
              .where(
                (g) =>
                    g.name.toLowerCase().contains(term) ||
                    g.labels.any((l) => l.toLowerCase().contains(term)),
              )
              .length;
      Analytics().track('search', {
        'term': term,
        'results': results,
        'found': results > 0,
        'surface': 'service',
        'service_name': widget.service.name,
      });
    });
  }

  double _groupPrice(_ItemGroup g) => g.variants
      .map(
        (v) => widget.service.priceAt(
          v,
          ref.read(createOrderFlowProvider).careLevels[widget.service.id],
        ),
      )
      .reduce((a, b) => a < b ? a : b);

  int _groupCount(_ItemGroup g, Map<String, int> counts) => g.variants.fold(
    0,
    (n, v) => n + (counts['${widget.service.id}_${v.id}'] ?? 0),
  );

  void _clearFilters() => setState(() {
    _search.clear();
    _query = '';
    _addedOnly = false;
    _sort = _ItemSort.none;
  });

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final config = widget.config;
    final c = context.colors;
    final specialty = service.category == 'specialty';
    final allGroups = _groupItems(service);
    final counts = ref.watch(
      createOrderFlowProvider.select((f) => f.garmentCounts),
    );
    final careLevel = ref.watch(
      createOrderFlowProvider.select((f) => f.careLevelFor(service)),
    );
    final addedCount =
        allGroups.where((g) => _groupCount(g, counts) > 0).length;
    final q = _query.trim().toLowerCase();
    final groups =
        allGroups
            .where(
              (g) =>
                  (q.isEmpty ||
                      g.name.toLowerCase().contains(q) ||
                      g.labels.any((l) => l.toLowerCase().contains(q))) &&
                  (!_addedOnly || _groupCount(g, counts) > 0),
            )
            .toList();
    if (_sort != _ItemSort.none) {
      groups.sort(
        (a, b) =>
            _sort == _ItemSort.priceLow
                ? _groupPrice(a).compareTo(_groupPrice(b))
                : _groupPrice(b).compareTo(_groupPrice(a)),
      );
    }
    final filtering = q.isNotEmpty || _addedOnly || _sort != _ItemSort.none;
    // Filters only help once the list is long enough to scroll.
    final showFilters = allGroups.length > 4;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        const OfferRibbonBar(
          screen: 'services',
          margin: EdgeInsets.only(bottom: 10),
        ),
        // Slim promise line instead of a big hero card: more room for items.
        ServicePromiseStrip(
          readyIn:
              careLevel?.turnaroundHours != null
                  ? hoursLabel(careLevel!.turnaroundHours!)
                  : _turnaround(service, config),
          // Care levels carry their own speed (Premium Express).
          expressHours:
              specialty || service.hasCareLevels
                  ? null
                  : config.deliveryHoursExpress,
        ),
        if (service.hasCareLevels) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 0, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'How should we care for them?',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                CareCompareLink(
                  service: service,
                  selected: careLevel,
                  standardHours: config.deliveryHoursStandard,
                  onChoose: (l) {
                    Analytics().track('care_level_selected', {
                      'service_name': service.name,
                      'level': l.code,
                      'surface': 'compare',
                    });
                    ref
                        .read(createOrderFlowProvider.notifier)
                        .setCareLevel(service.id, l.code);
                  },
                ),
              ],
            ),
          ),
          CareLevelCards(
            service: service,
            selected: careLevel,
            standardHours: config.deliveryHoursStandard,
            priceLabel: (l) => _cardPriceLabel(service, l),
            onSelected: (l) {
              Analytics().track('care_level_selected', {
                'service_name': service.name,
                'level': l.code,
                'surface': 'service',
              });
              ref
                  .read(createOrderFlowProvider.notifier)
                  .setCareLevel(service.id, l.code);
            },
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
          child: Text(
            'Add your items',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Optional: add them now for an exact estimate, or just book and '
            'the rider counts at your door.',
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
        ),
        if (showFilters) ...[
          TextField(
            controller: _search,
            onChanged: (v) {
              setState(() => _query = v);
              _logSearch(v);
            },
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 15),
            decoration: InputDecoration(
              hintText: 'Search items in ${service.label}',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon:
                  _query.isEmpty
                      ? null
                      : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded),
                        onPressed:
                            () => setState(() {
                              _search.clear();
                              _query = '';
                            }),
                      ),
              isDense: true,
              filled: true,
              fillColor: c.surface,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.border),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChip(
                  label: 'All items',
                  selected: !_addedOnly,
                  onTap: () => setState(() => _addedOnly = false),
                ),
                _FilterChip(
                  label: addedCount > 0 ? 'Added ($addedCount)' : 'Added',
                  selected: _addedOnly,
                  onTap: () => setState(() => _addedOnly = true),
                ),
                _FilterChip(
                  label: 'Price: low to high',
                  selected: _sort == _ItemSort.priceLow,
                  onTap:
                      () => setState(
                        () =>
                            _sort =
                                _sort == _ItemSort.priceLow
                                    ? _ItemSort.none
                                    : _ItemSort.priceLow,
                      ),
                ),
                _FilterChip(
                  label: 'Price: high to low',
                  selected: _sort == _ItemSort.priceHigh,
                  onTap:
                      () => setState(
                        () =>
                            _sort =
                                _sort == _ItemSort.priceHigh
                                    ? _ItemSort.none
                                    : _ItemSort.priceHigh,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (allGroups.isNotEmpty && groups.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                Icon(Icons.search_off_rounded, size: 36, color: c.textHint),
                const SizedBox(height: 8),
                Text(
                  _addedOnly && q.isEmpty
                      ? 'Nothing added from ${service.label} yet.'
                      : 'No items match “$_query”.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  'The rider can still take it at pickup.',
                  style: TextStyle(fontSize: 12.5, color: c.textHint),
                ),
                if (filtering)
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
          )
        else if (allGroups.isEmpty)
          _ItemRow(
            service: service,
            group:
                _ItemGroup(service.label)
                  ..variants.add(
                    GarmentTypeModel(
                      id: service.id,
                      serviceId: service.id,
                      name: service.label,
                      priceOverride: service.pricePerPiece,
                      sortOrder: 0,
                    ),
                  )
                  ..labels.add(''),
          )
        else
          for (final g in groups)
            _ItemRow(
              key: ValueKey('${service.id}_${g.name}'),
              service: service,
              group: g,
            ),
      ],
    );
  }
}

/// One item: icon, name, price, optional type chips and a − count + stepper.
class _ItemRow extends ConsumerStatefulWidget {
  const _ItemRow({super.key, required this.service, required this.group});
  final ServiceModel service;
  final _ItemGroup group;

  @override
  ConsumerState<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends ConsumerState<_ItemRow> {
  int _variant = 0;

  String _key(GarmentTypeModel g) => '${widget.service.id}_${g.id}';

  void _change(int delta) {
    final g = widget.group.variants[_variant];
    final flow = ref.read(createOrderFlowProvider.notifier);
    final current =
        ref.read(createOrderFlowProvider).garmentCounts[_key(g)] ?? 0;
    final next = (current + delta).clamp(0, 99);
    if (next > 0) flow.addService(widget.service);
    flow.setGarmentCount(
      serviceId: widget.service.id,
      garmentTypeId: g.id,
      count: next,
    );
    if (delta > 0) HapticFeedback.selectionClick();
    Analytics().track(delta > 0 ? 'item_added' : 'item_removed', {
      'service_name': widget.service.name,
      'item_name': g.name,
      'price': ref.read(createOrderFlowProvider).priceOf(widget.service, g),
      'count': next,
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final counts = ref.watch(
      createOrderFlowProvider.select((s) => s.garmentCounts),
    );
    // Prices switch live with the service's care level.
    final level = ref.watch(
      createOrderFlowProvider.select((s) => s.careLevels[widget.service.id]),
    );
    final group = widget.group;
    final g = group.variants[_variant];
    final count = counts[_key(g)] ?? 0;
    final price = widget.service.priceAt(g, level);
    final hasVariants = group.variants.length > 1;
    final perVariant = [
      for (var i = 0; i < group.variants.length; i++)
        if ((counts[_key(group.variants[i])] ?? 0) > 0)
          '${group.labels[i].isEmpty ? group.name : group.labels[i]} ×${counts[_key(group.variants[i])]}',
    ];
    final any = perVariant.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: any ? AppColors.gold : c.cardBorder,
            width: any ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GarmentIcon(name: group.name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      GoldPriceTag(
                        price: _rupees(price),
                        was:
                            widget.service.listPriceAt(g, level) > price
                                ? _rupees(widget.service.listPriceAt(g, level))
                                : null,
                        unit: '/pc',
                      ),
                    ],
                  ),
                ),
                _Stepper(
                  count: count,
                  label:
                      hasVariants
                          ? '${group.name} ${group.labels[_variant]}'
                          : group.name,
                  onMinus: count > 0 ? () => _change(-1) : null,
                  onPlus: () => _change(1),
                ),
              ],
            ),
            if (hasVariants) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < group.variants.length; i++)
                    ChoiceChip(
                      label: Text(
                        '${group.labels[i]} · ${_rupees(widget.service.priceAt(group.variants[i], level))}',
                      ),
                      selected: i == _variant,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _variant = i),
                      selectedColor: c.primary,
                      backgroundColor: c.surface,
                      side: BorderSide(
                        color: i == _variant ? c.primary : c.border,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color:
                            i == _variant
                                ? Theme.of(context).colorScheme.onPrimary
                                : c.textPrimary,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                ],
              ),
            ],
            if (hasVariants && any) ...[
              const SizedBox(height: 8),
              Text(
                'Added: ${perVariant.join(' · ')}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: GoldTones.text(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        selectedColor: c.primary,
        backgroundColor: c.surface,
        side: BorderSide(color: selected ? c.primary : c.border),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color:
              selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : c.textPrimary,
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.count,
    required this.label,
    required this.onMinus,
    required this.onPlus,
  });
  final int count;
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (count == 0) {
      return SizedBox(
        height: 40,
        child: OutlinedButton.icon(
          onPressed: onPlus,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            foregroundColor: c.primary,
            side: BorderSide(color: c.primary, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
    Widget btn(IconData icon, VoidCallback? onTap, String tip) => Semantics(
      button: true,
      label: '$tip $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      ),
    );
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: c.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove_rounded, onMinus, 'Remove one'),
          SizedBox(
            width: 26,
            child: Text(
              '$count',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
          ),
          btn(Icons.add_rounded, onPlus, 'Add one'),
        ],
      ),
    );
  }
}

/// Bottom bar: running basket across ALL services (add Dry Clean here, Steam
/// Press on its page, then continue once). Empty basket → book and let the
/// rider count.
class _BasketBar extends ConsumerWidget {
  const _BasketBar({required this.service});
  final ServiceModel service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final flow = ref.watch(createOrderFlowProvider);
    final items = flow.totalItemCount;
    final total = flow.subtotal;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border, width: .5)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child:
              items == 0
                  ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Add items above for an exact estimate, or just book',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      FilledButton(
                        onPressed:
                            () => bookWith(context, ref, services: [service]),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Rubik',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text('Book pickup with ${service.label}'),
                      ),
                    ],
                  )
                  : Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$items item${items == 1 ? '' : 's'} · ${rupees(total)}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              flow.selectedServices.length > 1
                                  ? 'Across ${flow.selectedServices.length} services · estimate'
                                  : 'Estimate · final after pickup',
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => bookWith(context, ref),
                        icon: const Icon(Icons.arrow_forward_rounded),
                        iconAlignment: IconAlignment.end,
                        label: const Text('Continue'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(132, 46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Rubik',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
        ),
      ),
    );
  }
}

class _CatalogBasket extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final flow = ref.watch(createOrderFlowProvider);
    final items = flow.totalItemCount;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border, width: .5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$items item${items == 1 ? '' : 's'} · ${rupees(flow.subtotal)}',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  flow.selectedServices.map((s) => s.label).join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                if (!ref.watch(authProvider.select((a) => a.isAuthenticated)))
                  Text(
                    '✓ Saved on this phone. You won’t lose it when you log in.',
                    maxLines: 2,
                    style: TextStyle(fontSize: 11.5, color: c.green),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => bookWith(context, ref),
            style: FilledButton.styleFrom(
              minimumSize: const Size(120, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Rubik',
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Continue →'),
          ),
        ],
      ),
    );
  }
}
