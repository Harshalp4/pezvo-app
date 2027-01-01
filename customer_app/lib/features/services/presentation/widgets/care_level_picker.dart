import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_compare.dart';

/// "48 hrs", or "3 days" for whole days past two.
String hoursLabel(int hours) =>
    hours % 24 == 0 && hours > 48 ? '${hours ~/ 24} days' : '$hours hrs';

/// "Ready in 48 hrs" for a level; [standardHours] when the level has none.
String readyInLabel(CareLevelModel level, int standardHours) =>
    'Ready in ${hoursLabel(level.turnaroundHours ?? standardHours)}';

/// The first service (in catalogue order) that has care levels, if any.
ServiceModel? firstCareService(Iterable<ServiceModel> services) {
  final list =
      services.where((s) => s.isActive && s.hasCareLevels).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  return list.firstOrNull;
}

/// Items of [service] that have care prices, in catalogue order.
List<GarmentTypeModel> carePricedItems(ServiceModel service) =>
    service.garmentTypes
        .where((g) => g.isActive && g.carePrices != null)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

/// "Shirt ₹22 · Pant ₹22" — the first few items' prices at [level], or the
/// level's per-piece rate when the service has no item prices.
String perPieceRates(
  ServiceModel service,
  CareLevelModel level, {
  int take = 2,
}) {
  final items = carePricedItems(service).take(take).toList();
  if (items.isEmpty) {
    final rate =
        level.pricePerPiece > 0 ? level.pricePerPiece : level.fromPrice;
    return '${rupees(rate)} per piece';
  }
  return items
      .map((g) {
        final price = service.priceAt(g, level.code);
        final list = service.listPriceAt(g, level.code);
        return '${g.name} ${rupees(price)}'
            '${price < list ? ' (was ${rupees(list)})' : ''}';
      })
      .join(' · ');
}

/// A typical price for one piece at [level], used for rough estimates: the
/// level's per-piece rate from the API, else the average of the first few
/// item prices.
double typicalPiecePrice(ServiceModel service, CareLevelModel level) {
  if (level.pricePerPiece > 0) return level.pricePerPiece;
  final items = carePricedItems(service).take(4).toList();
  if (items.isEmpty) return level.fromPrice;
  final sum = items.fold<double>(
    0,
    (t, g) => t + service.priceAt(g, level.code),
  );
  return sum / items.length;
}

/// One badge chip ("MOST CHOSEN").
class CareBadge extends StatelessWidget {
  const CareBadge(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: GoldTones.tint,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.gold.withValues(alpha: .6)),
    ),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: .4,
        color: GoldTones.ink,
      ),
    ),
  );
}

/// Ribbon colour for a level: brand teal, gold for Premium Express.
Color careRibbonColor(CareLevelModel level) =>
    level.code == 'express' ? AppColors.accent : AppColors.primary;

/// Diagonal ribbon across the top-right corner of a level card (white bold
/// uppercase text, e.g. RECOMMENDED). Place it in a [Stack] over the card's
/// top-right corner; it paints only inside its [size] square.
class CareCornerRibbon extends StatelessWidget {
  const CareCornerRibbon({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  /// The corner square the ribbon is drawn in.
  static const double size = 96;
  static const double _thickness = 18;
  // Distance of the strip's centre from the corner, along each edge.
  static const double _inset = 32;

  @override
  Widget build(BuildContext context) {
    const length = size * 1.6;
    return SizedBox.square(
      dimension: size,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              // Strip centre at (size - inset, inset), turned 45°.
              left: size - _inset - length / 2,
              top: _inset - _thickness / 2,
              child: Transform.rotate(
                angle: math.pi / 4,
                child: Container(
                  width: length,
                  height: _thickness,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  // Only the middle of the strip is inside the corner.
                  child: SizedBox(
                    width: 70,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        text.toUpperCase(),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .6,
                          color: Colors.white,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three tappable cards, one per care level of [service]: name, badge,
/// benefits, turnaround and a price. The selected card has a strong teal
/// border.
class CareLevelCards extends StatelessWidget {
  const CareLevelCards({
    super.key,
    required this.service,
    required this.selected,
    required this.standardHours,
    required this.priceLabel,
    required this.onSelected,
    this.subtitle,
    this.showPriceNote = true,
  });

  final ServiceModel service;
  final CareLevelModel? selected;
  final int standardHours;

  /// "Prices shown for a shirt. Other items vary. …" under the cards.
  final bool showPriceNote;

  /// Price text on the right of each card (e.g. "Shirt ₹22").
  final String Function(CareLevelModel level) priceLabel;
  final ValueChanged<CareLevelModel> onSelected;

  /// Optional extra line under the benefits (e.g. per-piece rates).
  final String Function(CareLevelModel level)? subtitle;

  @override
  Widget build(BuildContext context) {
    final levels = service.sortedCareLevels;
    final style = service.badgeStyle;
    // With a ribbon on any card, every card keeps its price clear of the
    // corner so the three line up.
    final ribbonLayout =
        style == CareBadgeStyle.ribbon &&
        levels.any((l) => l.badgeText != null);
    return Column(
      children: [
        for (final l in levels)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _CareCard(
              level: l,
              badgeStyle: style,
              ribbonLayout: ribbonLayout,
              selected: selected?.code == l.code,
              readyIn: readyInLabel(l, standardHours),
              price: priceLabel(l),
              subtitle: subtitle?.call(l),
              onTap: () {
                if (selected?.code == l.code) return;
                HapticFeedback.selectionClick();
                onSelected(l);
              },
            ),
          ),
        if (showPriceNote)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              carePriceNote(service),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: context.colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _CareCard extends StatelessWidget {
  const _CareCard({
    required this.level,
    required this.badgeStyle,
    required this.ribbonLayout,
    required this.selected,
    required this.readyIn,
    required this.price,
    required this.onTap,
    this.subtitle,
  });

  final CareLevelModel level;
  final CareBadgeStyle badgeStyle;
  final bool ribbonLayout;
  final bool selected;
  final String readyIn;
  final String price;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cashback = cashbackOnIn(context) ? level.cashbackText : null;
    final badge = badgeStyle == CareBadgeStyle.none ? null : level.badgeText;
    final ribbon = badgeStyle == CareBadgeStyle.ribbon ? badge : null;
    final chip = badgeStyle == CareBadgeStyle.label ? badge : null;
    final priceText = Text(
      price,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w800,
        color: selected ? c.primary : c.textPrimary,
      ),
    );
    final card = Semantics(
      button: true,
      selected: selected,
      label: [
        level.name,
        if (badge != null) badge,
        for (final f in level.features)
          '${f.label} ${f.included ? 'included' : 'not included'}',
        if (price.isNotEmpty) price,
        if (subtitle != null && subtitle!.isNotEmpty) subtitle!,
        readyIn,
      ].join(', '),
      child: Material(
        color: selected ? c.primary.withValues(alpha: .06) : c.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? c.primary : c.cardBorder,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    size: 20,
                    color: selected ? c.primary : c.textHint,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            level.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          if (chip != null) CareBadge(chip),
                        ],
                      ),
                      if (level.features.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        CareFeatureList(features: level.features),
                      ] else if (level.benefits.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          level.benefits,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        cashback == null ? readyIn : '$readyIn · $cashback',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: GoldTones.text(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (ribbonLayout) ...[
                  const SizedBox(width: 8),
                  // Price at the bottom right, below the corner ribbon.
                  Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 60),
                        child:
                            price.isEmpty
                                ? const SizedBox(width: 48)
                                : priceText,
                      ),
                    ],
                  ),
                ] else if (price.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  priceText,
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!ribbonLayout) return card;
    return Stack(
      children: [
        // The Row stretches so the price can sit at the bottom.
        IntrinsicHeight(child: card),
        if (ribbon != null)
          Positioned(
            top: 0,
            right: 0,
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(16),
                ),
                child: CareCornerRibbon(
                  text: ribbon,
                  color: careRibbonColor(level),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact 3-way segmented control for home: level name + "from ₹X".
class CareLevelSegmented extends StatelessWidget {
  const CareLevelSegmented({
    super.key,
    required this.service,
    required this.selected,
    required this.onSelected,
  });

  final ServiceModel service;
  final CareLevelModel? selected;
  final ValueChanged<CareLevelModel> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final levels = service.sortedCareLevels;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.cardBorder),
      ),
      child: Row(
        children: [
          for (final l in levels)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected?.code == l.code,
                label:
                    '${l.name}, from ${rupees(service.offerFromPrice(l.code, l.fromPrice))}'
                    '${service.offerFromPrice(l.code, l.fromPrice) < l.fromPrice ? ', was ${rupees(l.fromPrice)}' : ''}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (selected?.code == l.code) return;
                    HapticFeedback.selectionClick();
                    onSelected(l);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color:
                          selected?.code == l.code
                              ? c.primary
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ExcludeSemantics(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            l.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color:
                                  selected?.code == l.code
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Builder(
                            builder: (context) {
                              final on = selected?.code == l.code;
                              final ink =
                                  on
                                      ? Theme.of(context).colorScheme.onPrimary
                                          .withValues(alpha: .85)
                                      : c.textSecondary;
                              final offer = service.offerFromPrice(
                                l.code,
                                l.fromPrice,
                              );
                              return Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(text: 'from '),
                                    if (offer < l.fromPrice)
                                      TextSpan(
                                        text: '${rupees(l.fromPrice)} ',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w500,
                                          decoration:
                                              TextDecoration.lineThrough,
                                          decorationThickness: 2,
                                          decorationColor: ink.withValues(
                                            alpha: .6,
                                          ),
                                          color: ink.withValues(alpha: .6),
                                        ),
                                      ),
                                    TextSpan(
                                      text: rupees(offer),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color:
                                            offer < l.fromPrice && !on
                                                ? AppColors.red
                                                : ink,
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "About how many clothes?" buckets for a booking without items.
enum ClothesCount {
  upTo10('Up to 10', 1, 10),
  tenTo20('10–20', 10, 20),
  over20('20+', 20, null);

  const ClothesCount(this.label, this.min, this.max);
  final String label;
  final int min;
  final int? max;
}

/// Rough estimate text for [count] pieces at [piecePrice] each, e.g.
/// "₹220–₹440". Labelled as an estimate by the caller.
String estimateRange(ClothesCount count, double piecePrice) {
  String r(int n) => rupees((n * piecePrice).roundToDouble());
  switch (count) {
    case ClothesCount.upTo10:
      return 'up to ${r(10)}';
    case ClothesCount.tenTo20:
      return '${r(10)}–${r(20)}';
    case ClothesCount.over20:
      return '${r(20)}+';
  }
}
