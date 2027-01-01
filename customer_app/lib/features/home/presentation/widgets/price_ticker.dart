import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/services/analytics.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../../core/widgets/offer_price.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../../orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import '../../../services/domain/models/garment_type_model.dart';
import '../../../services/domain/models/service_model.dart';
import 'home_quick_book.dart' show bookWith;

/// One item the ticker shows: a garment of a service. The price is never
/// stored here; it is read from the service at the chosen care level.
typedef PriceItem = ({ServiceModel service, GarmentTypeModel garment});

/// Items from the admin list ("Shirt @ Steam Press, Saree @ Dry Clean"), in
/// that order. Unknown names are skipped. Empty (or nothing matched): the
/// first item of each service, so the ticker always has something true to say.
List<PriceItem> resolvePriceItems(List<ServiceModel> services, String spec) {
  final live = [
    for (final s in services)
      if (s.isActive) s,
  ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  List<GarmentTypeModel> garments(ServiceModel s) => [
    for (final g in s.garmentTypes)
      if (g.isActive) g,
  ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  String norm(String v) => v.trim().toLowerCase();

  final picked = <PriceItem>[];
  for (final raw in spec.split(RegExp(r'[,\n]'))) {
    final parts = raw.split('@');
    final item = norm(parts.first);
    if (item.isEmpty) continue;
    final service = parts.length > 1 ? norm(parts[1]) : '';
    for (final s in live) {
      if (service.isNotEmpty &&
          !norm(s.name).contains(service) &&
          !norm(s.label).contains(service)) {
        continue;
      }
      final g =
          garments(s).where((g) => norm(g.name) == item).firstOrNull ??
          garments(s).where((g) => norm(g.name).startsWith(item)).firstOrNull;
      if (g != null) {
        if (!picked.any((p) => p.garment.id == g.id)) {
          picked.add((service: s, garment: g));
        }
        break;
      }
    }
  }
  if (picked.isNotEmpty) return picked;
  return [
    for (final s in live)
      if (garments(s).isNotEmpty) (service: s, garment: garments(s).first),
  ];
}

/// Where the ticker sits on Home (admin): "booking" = right under the booking
/// card, in place of the coupon hint (default); "services" = under the tiles.
String priceTickerSlot(AppConfigState config) {
  if (!config.getBool('home_price_ticker_enabled', fallback: true)) return '';
  final v = (config.getString('home_price_ticker_position') ?? '').trim();
  return v == 'services' ? 'services' : 'booking';
}

String _emojiOf(PriceItem i) => i.garment.emoji ?? i.service.emoji ?? '👕';

// ─── Home: slim rolling price row ───────────────────────────────────────────

/// A slim row under the service tiles that rolls through item prices. It
/// never pops up or blocks booking; tapping it opens the price finder.
class PriceTicker extends ConsumerStatefulWidget {
  const PriceTicker({
    super.key,
    required this.slot,
    this.margin = EdgeInsets.zero,
  });

  /// "booking" or "services": shows only when admin put it there.
  final String slot;
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<PriceTicker> createState() => _PriceTickerState();
}

class _PriceTickerState extends ConsumerState<PriceTicker> {
  Timer? _timer;
  int _index = 0;
  int _count = 0;
  int _seconds = 3;

  void _schedule(int seconds, int count, bool still) {
    if (seconds == _seconds && count == _count && (_timer != null) != still) {
      return;
    }
    _seconds = seconds;
    _count = count;
    _timer?.cancel();
    _timer = null;
    if (still || count < 2) return;
    _timer = Timer.periodic(Duration(seconds: seconds), (_) {
      if (!mounted) return;
      // Don't tick while Home is covered by another screen.
      if (ModalRoute.of(context)?.isCurrent == false) return;
      setState(() => _index = (_index + 1) % _count);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    if (priceTickerSlot(config) != widget.slot) {
      _schedule(_seconds, 0, true);
      return const SizedBox.shrink();
    }
    final services = ref.watch(bookableServicesProvider).valueOrNull;
    if (services == null) return const SizedBox.shrink();
    final items = resolvePriceItems(
      services,
      config.getString('home_price_ticker_items') ?? '',
    );
    if (items.isEmpty) return const SizedBox.shrink();
    final levels = ref.watch(
      createOrderFlowProvider.select((f) => f.careLevels),
    );
    final still = MediaQuery.of(context).disableAnimations;
    _schedule(
      config.getInt('home_price_ticker_seconds', fallback: 3).clamp(2, 10),
      items.length,
      still,
    );
    final item = items[_index % items.length];
    final price = item.service.priceAt(item.garment, levels[item.service.id]);
    final list = item.service.listPriceAt(
      item.garment,
      levels[item.service.id],
    );
    final offer =
        price < list
            ? item.service.offerAt(item.garment, levels[item.service.id])
            : null;
    final title = (config.getString('home_price_ticker_title') ?? '').trim();
    final c = context.colors;
    const gold = Color(0xFFF3D18F);

    final line = Row(
      key: ValueKey(item.garment.id),
      children: [
        Text(_emojiOf(item), style: const TextStyle(fontSize: 20)),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: item.garment.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: ' · ${item.service.label}',
                  style: const TextStyle(color: Color(0xFFBFE0E3)),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, color: Colors.white),
          ),
        ),
        const SizedBox(width: 8),
        if (offer != null) ...[
          OfferBadge(offer.badge, small: true),
          const SizedBox(width: 6),
        ],
        OfferPriceText(
          price: price,
          list: list,
          size: 18,
          color: gold,
          offerColor: gold,
          wasColor: Colors.white.withValues(alpha: .5),
        ),
      ],
    );

    return Padding(
      padding: widget.margin,
      child: Semantics(
        button: true,
        label:
            '${title.isEmpty ? 'Prices' : title}. ${item.garment.name}, '
            '${item.service.label}, ${rupees(price)}'
            '${price < list ? ', was ${rupees(list)}' : ''}. Open all prices',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Analytics().track('price_ticker_tap', {
                'item_name': item.garment.name,
              });
              showPriceFinder(context, ref);
            },
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(colors: [c.primary, c.primaryDark]),
              ),
              padding: const EdgeInsets.fromLTRB(12, 7, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title.isNotEmpty)
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFFBFE0E3),
                            ),
                          ),
                        ClipRect(
                          child: AnimatedSwitcher(
                            duration:
                                still
                                    ? Duration.zero
                                    : const Duration(milliseconds: 380),
                            transitionBuilder: (child, anim) {
                              final inFromBelow = Tween(
                                begin: const Offset(0, .9),
                                end: Offset.zero,
                              ).animate(anim);
                              return SlideTransition(
                                position: inFromBelow,
                                child: FadeTransition(
                                  opacity: anim,
                                  child: child,
                                ),
                              );
                            },
                            child: line,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: gold,
                    size: 22,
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

// ─── Price finder: every price, add items, book ─────────────────────────────

/// Opens the price finder over Home. Adding items fills the normal booking
/// basket; "Book pickup" goes to the same summary as the home Book button.
Future<void> showPriceFinder(BuildContext context, WidgetRef ref) async {
  final book = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.background,
    builder:
        (_) =>
            const FractionallySizedBox(heightFactor: .88, child: PriceFinder()),
  );
  if (book == true && context.mounted) {
    Analytics().track('price_finder_book', const {});
    await bookWith(context, ref);
  }
}

class PriceFinder extends ConsumerStatefulWidget {
  const PriceFinder({super.key});

  @override
  ConsumerState<PriceFinder> createState() => _PriceFinderState();
}

class _PriceFinderState extends ConsumerState<PriceFinder> {
  final _search = TextEditingController();

  /// null = Popular (the ticker's items); otherwise a service id.
  String? _tab;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final services =
        ref.watch(bookableServicesProvider).valueOrNull ?? const [];
    final live = [
      for (final s in services)
        if (s.isActive && s.garmentTypes.any((g) => g.isActive)) s,
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final flow = ref.watch(createOrderFlowProvider);
    final query = _search.text.trim().toLowerCase();
    final tabService = live.where((s) => s.id == _tab).firstOrNull;

    final List<PriceItem> rows;
    if (query.isNotEmpty) {
      rows = [
        for (final s in live)
          for (final g in s.garmentTypes)
            if (g.isActive && g.name.toLowerCase().contains(query))
              (service: s, garment: g),
      ];
    } else if (tabService != null) {
      rows = [
        for (final g in tabService.garmentTypes)
          if (g.isActive) (service: tabService, garment: g),
      ]..sort((a, b) => a.garment.sortOrder.compareTo(b.garment.sortOrder));
    } else {
      rows = resolvePriceItems(
        live,
        ref.watch(appConfigProvider).getString('home_price_ticker_items') ?? '',
      );
    }
    final showService = query.isNotEmpty || tabService == null;
    // Every offer shows when it ends ("New Year sale · 25% OFF · until 31 Jan").
    final liveOffer = [for (final sv in live) ...sv.liveOffers].firstOrNull;
    final end = liveOffer?.endDate;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final count = flow.totalItemCount;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Prices',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        if (liveOffer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                OfferBadge(liveOffer.badge, small: true),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${liveOffer.name}'
                    '${end == null ? '' : ' · until ${end.day} ${months[end.month - 1]}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.red,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search shirt, saree, curtain…',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            children: [
              _Tab(
                label: 'Popular',
                on: _tab == null && query.isEmpty,
                onTap:
                    () => setState(() {
                      _tab = null;
                      _search.clear();
                    }),
              ),
              for (final s in live)
                _Tab(
                  label: s.label,
                  on: _tab == s.id && query.isEmpty,
                  onTap:
                      () => setState(() {
                        _tab = s.id;
                        _search.clear();
                      }),
                ),
            ],
          ),
        ),
        if (tabService != null && tabService.hasCareLevels && query.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                for (final l in tabService.sortedCareLevels)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(l.name, textAlign: TextAlign.center),
                        ),
                        selected: flow.careLevelFor(tabService)?.code == l.code,
                        onSelected:
                            (_) => ref
                                .read(createOrderFlowProvider.notifier)
                                .setCareLevel(tabService.id, l.code),
                        showCheckmark: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child:
              rows.isEmpty
                  ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        query.isEmpty
                            ? 'Prices are loading.'
                            : 'No item called "${_search.text.trim()}". '
                                'Try another name, or book and tell us at pickup.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textSecondary),
                      ),
                    ),
                  )
                  : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder:
                        (_, i) =>
                            _PriceRow(item: rows[i], showService: showService),
                  ),
        ),
        // Running total; Book goes to the normal summary (time and address
        // already filled), so it's still Book → Confirm from here.
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child:
              count == 0
                  ? const SizedBox(width: double.infinity)
                  : SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '$count item${count == 1 ? '' : 's'} · '
                              '${rupees(flow.subtotal)}',
                            ),
                            const Spacer(),
                            const Text(
                              'Book pickup',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                    ),
                  ),
        ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(
      label: Text(label),
      selected: on,
      onSelected: (_) => onTap(),
      showCheckmark: false,
    ),
  );
}

class _PriceRow extends ConsumerWidget {
  const _PriceRow({required this.item, required this.showService});

  final PriceItem item;
  final bool showService;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final s = item.service;
    final g = item.garment;
    final key = '${s.id}_${g.id}';
    final count = ref.watch(
      createOrderFlowProvider.select((f) => f.garmentCounts[key] ?? 0),
    );
    final level = ref.watch(
      createOrderFlowProvider.select((f) => f.careLevels[s.id]),
    );
    final price = s.priceAt(g, level);
    final list = s.listPriceAt(g, level);
    final offer = s.offerAt(g, level);
    final levelName =
        s.hasCareLevels ? (s.careLevelOrDefault(level)?.name ?? '') : '';

    void change(int delta) {
      final flow = ref.read(createOrderFlowProvider.notifier);
      final next = (count + delta).clamp(0, 99);
      if (next > 0) flow.addService(s);
      flow.setGarmentCount(serviceId: s.id, garmentTypeId: g.id, count: next);
      if (delta > 0) HapticFeedback.selectionClick();
      Analytics().track(delta > 0 ? 'item_added' : 'item_removed', {
        'service_name': s.name,
        'item_name': g.name,
        'price': price,
        'count': next,
        'from': 'price_finder',
      });
    }

    final sub = [
      if (showService) s.label,
      if (levelName.isNotEmpty) levelName,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(_emojiOf(item), style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (offer != null) OfferBadge(offer.badge, small: true),
              OfferPriceText(price: price, list: list, color: c.textPrimary),
            ],
          ),
          const SizedBox(width: 8),
          if (count == 0)
            OutlinedButton(
              onPressed: () => change(1),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text('Add', semanticsLabel: 'Add ${g.name}'),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Remove one ${g.name}',
                  onPressed: () => change(-1),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '$count',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                IconButton(
                  tooltip: 'Add one ${g.name}',
                  onPressed: () => change(1),
                  icon: Icon(Icons.add_circle, color: c.primary),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
