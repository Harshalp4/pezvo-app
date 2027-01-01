import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/services/analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart'
    show firstCareService;

import '../../../../core/constants/api_constants.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../orders/presentation/checkout_nav.dart';
import '../../../orders/domain/models/address_model.dart';
import '../../../orders/domain/models/order_detail_model.dart';
import '../../../orders/data/orders_repository.dart';
import '../../../services/domain/models/service_model.dart';
import '../../../orders/presentation/screens/service_selection_screen.dart'
    show bookableServicesProvider;
import 'package:go_router/go_router.dart';
import '../../../orders/domain/models/slot_model.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../../orders/presentation/providers/order_provider.dart';
import '../../../rewards/domain/best_coupon.dart';
import '../../../rewards/domain/models/rewards_models.dart';
import '../../../rewards/presentation/providers/rewards_provider.dart';
import '../providers/home_provider.dart';
import 'home_engagement.dart' show WalletPill;
import 'price_ticker.dart' show priceTickerSlot;
import '../../../../core/widgets/gold.dart';
import '../../../../core/widgets/offer_price.dart' show OfferBadge;
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/utils/slot_format.dart';
import '../../../rewards/data/engagement.dart';
import '../../../offers/presentation/widgets/corner_sash.dart'
    show OfferServiceSash;
import '../../../offers/presentation/providers/offer_ribbons_provider.dart'
    show offerBookCardSashProvider;

// ─── Data ────────────────────────────────────────────────────────────────────

/// Saved pickup addresses for the home header and one-tap booking.
final homeAddressesProvider = FutureProvider<List<AddressModel>>((ref) async {
  final dio = ref.watch(dioProvider);
  try {
    final res = await dio.get(ApiConstants.addresses);
    final body = res.data;
    if (body is Map<String, dynamic>) {
      final raw = body['data'] ?? body['addresses'];
      if (raw is List) {
        return raw
            .whereType<Map<String, dynamic>>()
            .map(AddressModel.fromJson)
            .toList();
      }
    }
  } on DioException {
    // Header falls back to "Add pickup address".
  }
  return const [];
});

AddressModel? _defaultAddress(List<AddressModel> list) {
  if (list.isEmpty) return null;
  return list.firstWhere((a) => a.isDefault, orElse: () => list.first);
}

String _dateKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// The next few bookable pickup windows across today and tomorrow (today is
/// skipped after 8 PM, matching the slot screen).
final nextSlotsProvider = FutureProvider<List<SlotModel>>((ref) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final days = [
    if (now.hour < 20) today,
    today.add(const Duration(days: 1)),
    if (now.hour >= 20) today.add(const Duration(days: 2)),
  ];
  final out = <SlotModel>[];
  for (final d in days) {
    final slots = await ref.watch(slotsProvider(_dateKey(d)).future);
    out.addAll(slots.where((s) => s.isSelectable));
    if (out.length >= 4) break;
  }
  return out.take(4).toList();
});

/// When clothes come back: slot start + standard turnaround, as "Sat 5 Dec".
String _backBy(SlotModel slot, int hours) {
  final d = DateTime.tryParse(slot.date);
  final h = parseClockHour(slot.startTime) ?? 9;
  if (d == null) return '$hours hrs after pickup';
  return friendlyDay(
    DateTime(d.year, d.month, d.day, h).add(Duration(hours: hours)),
  );
}

String _dayLabel(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return date;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  return DateFormat('EEE').format(d);
}

// ─── Address header ──────────────────────────────────────────────────────────

class HomeAddressHeader extends ConsumerWidget {
  const HomeAddressHeader({
    super.key,
    required this.onAddress,
    required this.onSupport,
  });
  final VoidCallback onAddress, onSupport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final address = _defaultAddress(
      ref.watch(homeAddressesProvider).valueOrNull ?? const [],
    );
    final title =
        address == null
            ? 'Add pickup address'
            : (address.label.isEmpty ? 'Pickup address' : address.label);
    final line =
        address == null
            ? 'So we know where to come'
            : [
              address.line1Full,
              address.city,
            ].where((s) => s.trim().isNotEmpty).join(', ');
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Pickup address: $title, $line. Change',
            child: InkWell(
              onTap: onAddress,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: c.surfaceLight,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.location_on_rounded,
                        color: c.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 20,
                                color: c.textPrimary,
                              ),
                            ],
                          ),
                          Text(
                            line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const WalletPill(),
        IconButton(
          onPressed: onSupport,
          tooltip: 'Help and support',
          icon: const Icon(Icons.support_agent_outlined),
        ),
      ],
    );
  }
}

// ─── Quick booking card ──────────────────────────────────────────────────────

/// Option A hero: the next free pickup windows as chips, the customer's best
/// coupon, and one button that books the chosen window.
class QuickBookCard extends ConsumerStatefulWidget {
  const QuickBookCard({
    super.key,
    required this.onMoreTimes,
    required this.onContinue,
  });

  /// Opens the full slot picker.
  final VoidCallback onMoreTimes;

  /// Called after the slot, address and coupon are saved to the booking draft.
  /// [hasAddress] is false when the customer still needs to pick an address.
  final void Function(bool hasAddress) onContinue;

  @override
  ConsumerState<QuickBookCard> createState() => _QuickBookCardState();
}

/// The one booking card on home.
///
/// * Regular customers (a delivered order exists): a gold-edged teal card,
///   "Same as last time?", with the last order's services and address. The
///   time chips, coupon and Book button all live inside it, so there is a
///   single Book action on the screen. The usual time is pre-selected.
/// * Everyone else: the plain card with the next free pickups.
class _QuickBookCardState extends ConsumerState<QuickBookCard> {
  SlotModel? _picked;

  void _book(SlotModel slot, CouponModel? coupon) {
    _prepare(slot, coupon);
    widget.onContinue(
      ref.read(createOrderFlowProvider).selectedAddress != null,
    );
  }

  /// Puts the picked time, default address and best coupon on the draft.
  void _prepare(SlotModel slot, CouponModel? coupon) {
    final flow = ref.read(createOrderFlowProvider.notifier);
    flow.setSlot(slot);
    final address = _defaultAddress(
      ref.read(homeAddressesProvider).valueOrNull ?? const [],
    );
    final draft = ref.read(createOrderFlowProvider);
    if (address != null && draft.selectedAddress == null) {
      flow.setAddress(address);
    }
    if (coupon != null && draft.couponCode == null) {
      flow.setCouponCode(coupon.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plan = ref.watch(bookAgainProvider).valueOrNull;
    final repeat = plan != null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slotsAsync = ref.watch(nextSlotsProvider);
    final slots = slotsAsync.valueOrNull ?? const <SlotModel>[];
    final usual =
        repeat ? slots.where((s) => s == plan.slot).firstOrNull : null;
    final picked =
        (_picked != null && slots.contains(_picked))
            ? _picked
            : (usual ?? (slots.isEmpty ? null : slots.first));
    final coupon = bestCoupon(ref.watch(couponsProvider).valueOrNull ?? []);
    final promo =
        coupon == null &&
            // The price ticker takes this spot when admin puts it here.
            priceTickerSlot(ref.watch(appConfigProvider)) != 'booking'
            ? (ref.watch(activePromosProvider).valueOrNull ?? const [])
                .firstOrNull
            : null;
    final wallet =
        ref.watch(rewardsSummaryProvider).valueOrNull?.walletBalance ?? 0;
    final hours = ref.watch(appConfigProvider).deliveryHoursStandard;
    final when =
        picked == null ? '' : '${_dayLabel(picked.date)} ${picked.shortLabel}';
    final soft = repeat ? Colors.white.withValues(alpha: .85) : c.textSecondary;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One compact header row: what's being repeated + More times.
        Row(
          children: [
            Expanded(
              child:
                  repeat
                      ? Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(
                              text: 'Same as last time  ',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: GoldTones.light,
                              ),
                            ),
                            TextSpan(
                              text:
                                  plan.services.isEmpty
                                      ? 'Your usual pickup'
                                      : plan.services
                                          .map((s) => s.name)
                                          .join(' · '),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                      : Text(
                        'Next free pickups',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: soft,
                        ),
                      ),
            ),
            // Leave room for the offer sash in the card's top-right corner.
            Padding(
              padding: EdgeInsets.only(
                right: ref.watch(offerBookCardSashProvider) != null ? 46 : 0,
              ),
              child: TextButton(
                onPressed: widget.onMoreTimes,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: repeat ? Colors.white : null,
                ),
                child: const Text('More times'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          // Two lines of chip text plus padding; grows with system text size.
          height: 20 + MediaQuery.textScalerOf(context).scale(36),
          child:
              slotsAsync.isLoading && slots.isEmpty
                  ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 3,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder:
                        (_, __) => Container(
                          width: 96,
                          decoration: BoxDecoration(
                            color:
                                repeat
                                    ? Colors.white.withValues(alpha: .12)
                                    : c.surfaceLight,
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                  )
                  : slotsAsync.hasError && slots.isEmpty
                  ? Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Couldn’t load pickup times.',
                          style: TextStyle(color: soft),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          ref.invalidate(slotsProvider);
                          ref.invalidate(nextSlotsProvider);
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry'),
                        style: TextButton.styleFrom(
                          foregroundColor: repeat ? Colors.white : null,
                          minimumSize: const Size(44, 40),
                        ),
                      ),
                    ],
                  )
                  : slots.isEmpty
                  ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'No free windows in the next day. See all times.',
                      style: TextStyle(color: soft),
                    ),
                  )
                  : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: slots.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder:
                        (_, i) => _SlotChip(
                          slot: slots[i],
                          selected: slots[i] == picked,
                          onTeal: repeat,
                          onTap: () => setState(() => _picked = slots[i]),
                        ),
                  ),
        ),
        const SizedBox(height: 10),
        // Details above the button keep the card short.
        Text(
          [
            if (repeat) plan.address.label,
            if (picked != null) 'Back by ${_backBy(picked, hours)}',
            if (repeat && wallet > 0)
              '${rupees(wallet)} Pezvo Cash applies'
            else
              'Free pickup · Pay after',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: repeat ? GoldTones.light : c.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed:
              picked == null
                  ? widget.onMoreTimes
                  : repeat
                  ? () {
                    Analytics().track('book_again_tapped', {
                      'services': plan.services.length,
                      'usual_time': picked == usual,
                    });
                    bookWith(
                      context,
                      ref,
                      services: plan.services,
                      slot: picked,
                      address: plan.address,
                      lastCareLevel: plan.careLevelCode,
                    );
                  }
                  : () {
                    Analytics().track('book_pickup_tapped', {
                      'first_slot': picked == slots.first,
                    });
                    _book(picked, coupon);
                  },
          style:
              repeat
                  ? goldButtonStyle(context, height: 52)
                  : FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'Rubik',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          child: Text(
            picked == null
                ? 'Schedule a pickup'
                : repeat
                ? 'Book again · $when'
                : 'Book pickup · $when',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (repeat && picked != null)
          Center(
            child: TextButton(
              // Unlike "Book again" (last order's services), this keeps the
              // picked time and address and opens Services to choose items.
              onPressed: () {
                Analytics().track('choose_services_tapped');
                ref
                    .read(createOrderFlowProvider.notifier)
                    .clearUncountedServices();
                _prepare(picked, coupon);
                context.go('/home/services');
              },
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text(
                'Different items? Choose services',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  decoration: TextDecoration.underline,
                  decorationColor: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );

    final card =
        repeat
            ? GoldEdge(
              radius: 22,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                color: dark ? const Color(0xFF0F2F36) : AppColors.primary,
                child: body,
              ),
            )
            : Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: c.cardBorder),
              ),
              child: body,
            );
    // The coupon sits just outside the card, so the card stays about the
    // booking and the saving reads as its own little reward.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        if (coupon != null || promo != null) ...[
          const SizedBox(height: 10),
          Semantics(
            button: true,
            label: 'See all offers and coupons',
            child: GestureDetector(
              onTap: () => context.push('/offers'),
              child: _CouponLine(
                text:
                    coupon != null
                        ? '${coupon.code} · ${coupon.displayValue} on this pickup'
                        : 'Use ${promo!.code} · ${promo.headline}',
                applied: coupon != null,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.slot,
    required this.selected,
    required this.onTap,
    this.onTeal = false,
  });
  final SlotModel slot;
  final bool selected;

  /// Sitting on the teal "Same as last time?" card.
  final bool onTeal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final gold = slot.isGoldenHour && slot.goldenHourRupees > 0;
    final fg =
        onTeal
            ? (selected ? AppColors.primary : Colors.white)
            : selected
            ? (dark ? const Color(0xFF062A31) : Colors.white)
            : c.textPrimary;
    final bg =
        onTeal
            ? (selected
                ? Colors.white
                : gold
                ? AppColors.gold.withValues(alpha: .22)
                : Colors.white.withValues(alpha: .10))
            : selected
            ? c.primary
            : gold
            ? AppColors.gold.withValues(alpha: dark ? .14 : .12)
            : c.surface;
    return Semantics(
      selected: selected,
      button: true,
      label:
          '${_dayLabel(slot.date)}, ${slot.shortLabel}'
          '${gold ? ', golden hour, plus ₹${slot.goldenHourRupees} bonus' : ''}',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color:
                gold
                    ? AppColors.gold
                    : onTeal
                    ? Colors.white.withValues(alpha: selected ? 1 : .35)
                    : (selected ? c.primary : c.border),
            width: gold ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _dayLabel(slot.date),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  gold
                      ? '${slot.shortLabel} ☀ +₹${slot.goldenHourRupees}'
                      : slot.shortLabel,
                  style: TextStyle(
                    fontSize: 12.5,
                    color:
                        gold && !selected
                            ? (onTeal
                                ? GoldTones.light
                                : GoldTones.text(context))
                            : fg,
                    fontWeight: gold ? FontWeight.w600 : FontWeight.w400,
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

class _CouponLine extends StatelessWidget {
  const _CouponLine({required this.text, required this.applied});
  final String text;
  final bool applied;

  @override
  Widget build(BuildContext context) {
    // Light: champagne tint with dark ink. Dark: a deep gold tint with warm
    // gold text, so the strip doesn't glare on the dark card.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        dark ? AppColors.gold.withValues(alpha: .14) : AppColors.accentLight;
    final border = AppColors.gold.withValues(alpha: dark ? .45 : .7);
    final ink = dark ? const Color(0xFFF2D9B0) : AppColors.goldInk;
    final accent = dark ? AppColors.gold : AppColors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(Icons.local_offer_rounded, size: 16, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
          if (applied)
            Text(
              'Applied',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Service tiles (option B) ────────────────────────────────────────────────

IconData serviceIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('dry')) return Icons.checkroom_outlined;
  if (n.contains('wash')) return Icons.local_laundry_service_outlined;
  if (n.contains('iron') || n.contains('press')) return Icons.iron_outlined;
  if (n.contains('shoe') || n.contains('sneaker')) {
    return Icons.cleaning_services_outlined;
  }
  if (n.contains('bag') || n.contains('leather')) {
    return Icons.shopping_bag_outlined;
  }
  if (n.contains('bed') || n.contains('blanket') || n.contains('curtain')) {
    return Icons.bed_outlined;
  }
  return Icons.local_laundry_service_outlined;
}

String _unitShort(String unit) {
  final u = unit.toLowerCase();
  if (u.contains('kg')) return '/kg';
  if (u.contains('pair')) return '/pair';
  if (u.contains('piece') || u.contains('pc')) return '/pc';
  return '';
}

/// Four service shortcuts with clear prices, straight from the catalogue.
/// Tiles slide in one after another, the price tags pop in last, and a tile
/// presses down when tapped. Motion is skipped when the system asks for
/// reduced motion.
class HomeServiceTiles extends ConsumerStatefulWidget {
  const HomeServiceTiles({super.key, required this.onTap});

  /// Called with the tapped service's id (opens its price page).
  final void Function(String serviceId) onTap;

  @override
  ConsumerState<HomeServiceTiles> createState() => _HomeServiceTilesState();
}

class _HomeServiceTilesState extends ConsumerState<HomeServiceTiles>
    with SingleTickerProviderStateMixin {
  // Created in initState: a lazy controller first touched in dispose()
  // would look up TickerMode on a deactivated element and throw.
  late final AnimationController _intro;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services =
        (ref.watch(servicesListProvider).valueOrNull ?? const <ServiceItem>[])
            .take(4)
            .toList();
    if (services.isEmpty) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      if (MediaQuery.of(context).disableAnimations) {
        _intro.value = 1;
      } else {
        _intro.forward();
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < services.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: OfferServiceSash(
              serviceId: services[i].id,
              radius: 18,
              child: _ServiceTile(
                item: services[i],
                intro: CurvedAnimation(
                  parent: _intro,
                  curve: Interval(
                    i * .12,
                    (i * .12 + .55).clamp(0, 1),
                    curve: Curves.easeOutCubic,
                  ),
                ),
                pricePop: CurvedAnimation(
                  parent: _intro,
                  curve: Interval(
                    (.45 + i * .1).clamp(0, 1),
                    1,
                    curve: Curves.elasticOut,
                  ),
                ),
                onTap: () {
                  Analytics().track('home_service_tapped', {
                    'service_name': services[i].name,
                    'position': i + 1,
                  });
                  widget.onTap(services[i].id);
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ServiceTile extends StatefulWidget {
  const _ServiceTile({
    required this.item,
    required this.intro,
    required this.pricePop,
    required this.onTap,
  });
  final ServiceItem item;
  final Animation<double> intro;
  final Animation<double> pricePop;
  final VoidCallback onTap;

  @override
  State<_ServiceTile> createState() => _ServiceTileState();
}

class _ServiceTileState extends State<_ServiceTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.item;
    final unit = _unitShort(s.unit);
    return AnimatedBuilder(
      animation: widget.intro,
      builder:
          (context, child) => Opacity(
            opacity: widget.intro.value,
            child: Transform.translate(
              offset: Offset(0, 18 * (1 - widget.intro.value)),
              child: child,
            ),
          ),
      child: Semantics(
        button: true,
        label:
            '${s.label}, from ${s.priceLabel}${unit.replaceAll('/', ' per ')}'
            '${s.wasLabel == null ? '' : ', was ${s.wasLabel}, ${s.offerBadge}'}',
        excludeSemantics: true,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? .94 : 1,
            duration: const Duration(milliseconds: 120),
            // Teal premium card with a gold edge, like the Services tab.
            // A live offer adds a "25% OFF" badge on the top edge.
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
            PremiumCard(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              radius: 18,
              child: Column(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .12),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .18),
                      ),
                    ),
                    child: Icon(
                      serviceIcon(s.name),
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 30,
                    child: Center(
                      child: Text(
                        s.label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  // The price tag: gold-tinted, champagne ink, pops in.
                  ScaleTransition(
                    scale: widget.pricePop,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.gold),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (s.wasLabel != null)
                                TextSpan(
                                  text: '${s.wasLabel} ',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    decoration: TextDecoration.lineThrough,
                                    color: GoldTones.light.withValues(
                                      alpha: .7,
                                    ),
                                  ),
                                ),
                              TextSpan(
                                text: s.priceLabel,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(
                                text: unit,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          style: const TextStyle(color: GoldTones.light),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
                if (s.offerBadge != null)
                  Positioned(top: -7, child: OfferBadge(s.offerBadge!, small: true)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Start a booking from anywhere (service page, Book again) ────────────────

/// Fills the booking draft and opens the next step: the summary when a time
/// and address are known, otherwise the address or time picker.
///
/// [services] are ticked under "What are you sending?". The time defaults to
/// the next free pickup and the address to the default saved one.
Future<void> bookWith(
  BuildContext context,
  WidgetRef ref, {
  List<ServiceModel> services = const [],
  SlotModel? slot,
  AddressModel? address,
  String? lastCareLevel,
}) async {
  final flow = ref.read(createOrderFlowProvider.notifier);
  flow.clearUncountedServices();
  // Repeating an order with a care level: pre-select it ("Same as last
  // time: Premium"). The summary still asks the customer to confirm it.
  final code = lastCareLevel?.trim().toLowerCase();
  if (code != null && code.isNotEmpty) {
    try {
      final catalog = await ref.read(bookableServicesProvider.future);
      final care =
          services
              .where((s) => s.careLevels.any((l) => l.code == code))
              .firstOrNull ??
          firstCareService(catalog);
      if (care != null && care.careLevels.any((l) => l.code == code)) {
        flow.suggestCareLevel(care.id, code, lastTime: true);
      }
    } catch (_) {}
  }
  for (final s in services) {
    if (!ref
        .read(createOrderFlowProvider)
        .selectedServices
        .any((x) => x.id == s.id)) {
      flow.addService(s);
    }
  }
  // Keep a time and address the customer already chose (e.g. on the home
  // card before tapping "Choose services"); only fill in defaults if none.
  final draft = ref.read(createOrderFlowProvider);
  final draftSlot = draft.selectedSlot;
  SlotModel? pickedSlot =
      slot ??
      (draftSlot != null && slotStillAhead(draftSlot.date, draftSlot.startTime)
          ? draftSlot
          : null);
  if (pickedSlot == null) {
    try {
      final next = await ref.read(nextSlotsProvider.future);
      pickedSlot = next.isEmpty ? null : next.first;
    } catch (_) {}
  }
  AddressModel? pickedAddress = address ?? draft.selectedAddress;
  if (pickedAddress == null) {
    try {
      pickedAddress = _defaultAddress(
        await ref.read(homeAddressesProvider.future),
      );
    } catch (_) {}
  }
  if (pickedSlot != null) flow.setSlot(pickedSlot);
  if (pickedAddress != null) flow.setAddress(pickedAddress);
  if (!context.mounted) return;
  if (pickedSlot == null) {
    context.push('/order/slots');
  } else if (ref.read(createOrderFlowProvider).selectedAddress == null) {
    context.push('/order/address');
  } else if (!backToSummaryIfOpen(context)) {
    // Return to the summary the customer came from instead of opening a
    // second one; otherwise open it.
    context.push('/order/summary');
  }
}

// ─── Book again ──────────────────────────────────────────────────────────────

/// What "Book again" would book: the last delivered order's services and
/// address, at the next free time matching the hour they picked last time.
class BookAgainPlan {
  const BookAgainPlan({
    required this.services,
    required this.address,
    required this.slot,
    required this.lastBill,
    this.careLevelCode,
  });
  final List<ServiceModel> services;
  final AddressModel address;
  final SlotModel slot;
  final double lastBill;
  // The repeated order's care level, pre-selected ("Same as last time").
  final String? careLevelCode;
}

/// Null when there's nothing to repeat (no delivered order yet, its address
/// was deleted, or no free time soon).
final bookAgainProvider = FutureProvider<BookAgainPlan?>((ref) async {
  final repo = ref.watch(ordersRepositoryProvider);
  final page = await repo.getOrders(page: 1, pageSize: 10);
  final last =
      page.items.where((o) => o.status.toLowerCase() == 'delivered').toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (last.isEmpty) return null;
  final OrderDetailModel detail = await repo.getOrderDetail(last.first.id);

  final addresses = await ref.watch(homeAddressesProvider.future);
  final address =
      addresses.where((a) => a.id == detail.address?.id).firstOrNull;
  if (address == null) return null;

  final catalog = await ref.watch(bookableServicesProvider.future);
  final names = detail.items.map((i) => i.serviceName.toLowerCase()).toSet();
  final services =
      catalog.where((s) => names.contains(s.name.toLowerCase())).toList();

  final slots = await ref.watch(nextSlotsProvider.future);
  if (slots.isEmpty) return null;
  final usualStart = detail.pickupSlot?.startTime;
  final sameHour =
      usualStart == null
          ? null
          : slots
              .where(
                (s) =>
                    parseClockHour(s.startTime) == parseClockHour(usualStart),
              )
              .firstOrNull;

  return BookAgainPlan(
    services: services,
    address: address,
    slot: sameHour ?? slots.first,
    lastBill: detail.totalAmount,
    careLevelCode: detail.careLevelCode,
  );
});

int? parseClockHour(String t) => int.tryParse(t.trim().split(':').first);

/// "Book again" for a specific past order (Orders tab, order detail): same
/// services and address, the next free slot at the same hour if possible.
Future<void> bookAgainFromOrder(
  BuildContext context,
  WidgetRef ref,
  String orderId,
) async {
  final repo = ref.read(ordersRepositoryProvider);
  try {
    final detail = await repo.getOrderDetail(orderId);
    final catalog = await ref.read(bookableServicesProvider.future);
    final names = detail.items.map((i) => i.serviceName.toLowerCase()).toSet();
    final services =
        catalog.where((s) => names.contains(s.name.toLowerCase())).toList();
    final addresses = await ref.read(homeAddressesProvider.future);
    final address =
        addresses.where((a) => a.id == detail.address?.id).firstOrNull;
    final slots = await ref.read(nextSlotsProvider.future);
    final hour =
        detail.pickupSlot == null
            ? null
            : parseClockHour(detail.pickupSlot!.startTime);
    final slot =
        slots.where((s) => parseClockHour(s.startTime) == hour).firstOrNull ??
        slots.firstOrNull;
    if (!context.mounted) return;
    await bookWith(
      context,
      ref,
      services: services,
      slot: slot,
      address: address,
      lastCareLevel: detail.careLevelCode,
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Couldn’t load that order. Try again.')),
    );
  }
}
