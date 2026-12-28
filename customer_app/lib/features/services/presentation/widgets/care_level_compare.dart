import 'package:flutter/material.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart'
    show
        CareBadge,
        CareLevelCards,
        careRibbonColor,
        carePricedItems,
        hoursLabel;

// Everything here is built from the catalogue (GET /api/services): the
// ticks and crosses, prices and turnaround of each level. Nothing about what
// a level includes is written in the app.

final _everythingIn = RegExp(r'^everything in (.+)$', caseSensitive: false);

/// [level]'s features with "Everything in `Level`" expanded into that
/// level's included features (for the compare table), own lines first.
List<CareLevelFeature> resolvedFeatures(
  CareLevelModel level,
  List<CareLevelModel> all, [
  Set<String>? seen,
]) {
  seen ??= {level.code};
  final out = <CareLevelFeature>[];
  final labels = <String>{};
  void add(CareLevelFeature f) {
    if (labels.add(f.label.toLowerCase())) out.add(f);
  }

  final inherited = <CareLevelFeature>[];
  for (final f in level.features) {
    final m = _everythingIn.firstMatch(f.label);
    final base =
        m == null || !f.included
            ? null
            : all
                .where(
                  (l) =>
                      l.name.toLowerCase() == m.group(1)!.trim().toLowerCase(),
                )
                .firstOrNull;
    if (base != null && !seen.contains(base.code)) {
      seen.add(base.code);
      inherited.addAll(
        resolvedFeatures(base, all, seen).where((x) => x.included),
      );
    } else {
      add(f);
    }
  }
  inherited.forEach(add);
  return out;
}

/// The item card prices are shown for (the first priced item), or null.
GarmentTypeModel? representativeItem(ServiceModel service) =>
    carePricedItems(service).firstOrNull;

/// "a shirt" / "an apron".
String _withArticle(String name) {
  final n = name.trim().toLowerCase();
  return '${'aeiou'.contains(n.isEmpty ? 'x' : n[0]) ? 'an' : 'a'} $n';
}

/// "Prices shown for a shirt. Other items vary. Final bill after the rider
/// counts; you approve it."
String carePriceNote(ServiceModel service) {
  final item = representativeItem(service);
  final first =
      item == null
          ? 'Prices shown per piece.'
          : 'Prices shown for ${_withArticle(item.name)}. Other items vary.';
  return '$first Final bill after the rider counts; you approve it.';
}

/// A higher-priced example item for the compare table (a saree when there
/// is one), different from [representativeItem].
GarmentTypeModel? higherPricedItem(ServiceModel service) {
  final items = carePricedItems(service);
  final first = items.firstOrNull;
  final others = items.where((g) => g.id != first?.id).toList();
  if (others.isEmpty) return null;
  final saree = others.where((g) => g.name.toLowerCase().contains('saree'));
  if (saree.isNotEmpty) return saree.first;
  final code = service.defaultCareLevel?.code;
  others.sort(
    (a, b) => service.priceAt(b, code).compareTo(service.priceAt(a, code)),
  );
  return others.first;
}

/// Ticks and crosses for one level.
class CareFeatureList extends StatelessWidget {
  const CareFeatureList({
    super.key,
    required this.features,
    this.dense = false,
  });

  final List<CareLevelFeature> features;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      spacing: 10,
      runSpacing: 3,
      children: [
        for (final f in features)
          Semantics(
            label: '${f.label}: ${f.included ? 'included' : 'not included'}',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CareTick(included: f.included, size: dense ? 14 : 15),
                const SizedBox(width: 3),
                Text(
                  f.label,
                  style: TextStyle(
                    fontSize: dense ? 12 : 12.5,
                    height: 1.3,
                    color: f.included ? c.textPrimary : c.textSecondary,
                    decoration: f.included ? null : TextDecoration.lineThrough,
                    decorationColor: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// ✓ (green) or ✗ (red-grey) icon.
class CareTick extends StatelessWidget {
  const CareTick({super.key, required this.included, this.size = 15});
  final bool included;
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    included ? Icons.check_circle_rounded : Icons.cancel_outlined,
    size: size,
    color: included ? AppColors.green : context.colors.textHint,
  );
}

/// A level's badge in the Compare table header. The columns are too narrow
/// for a corner ribbon, so [CareBadgeStyle.ribbon] is the same ribbon as a
/// flat tab (teal, gold for Premium Express, white uppercase text) and
/// [CareBadgeStyle.label] is the small chip used next to card names.
class CompareBadge extends StatelessWidget {
  const CompareBadge({super.key, required this.level, required this.style});

  final CareLevelModel level;
  final CareBadgeStyle style;

  @override
  Widget build(BuildContext context) {
    final text = level.badgeText;
    if (text == null || style == CareBadgeStyle.none) {
      return const SizedBox.shrink();
    }
    if (style == CareBadgeStyle.label) {
      return FittedBox(fit: BoxFit.scaleDown, child: CareBadge(text));
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: careRibbonColor(level),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text.toUpperCase(),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: .4,
          color: Colors.white,
          height: 1.2,
        ),
      ),
    );
  }
}

/// "Compare ⓘ" link that opens [showCareCompareSheet].
class CareCompareLink extends StatelessWidget {
  const CareCompareLink({
    super.key,
    required this.service,
    required this.selected,
    required this.standardHours,
    required this.onChoose,
  });

  final ServiceModel service;
  final CareLevelModel? selected;
  final int standardHours;
  final ValueChanged<CareLevelModel> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: 'Compare care levels',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap:
            () => showCareCompareSheet(
              context,
              service: service,
              selected: selected,
              standardHours: standardHours,
              onChoose: onChoose,
            ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Compare',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.primary,
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.info_outline_rounded, size: 16, color: c.primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet: one column per level, rows for every feature (✓ / ✗),
/// "Ready in", two example item prices and cashback, optional pictures, and a
/// "Choose `level`" button.
Future<void> showCareCompareSheet(
  BuildContext context, {
  required ServiceModel service,
  required CareLevelModel? selected,
  required int standardHours,
  required ValueChanged<CareLevelModel> onChoose,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.surface,
    builder:
        (_) => CareCompareSheet(
          service: service,
          initial: selected ?? service.defaultCareLevel,
          standardHours: standardHours,
          onChoose: onChoose,
        ),
  );
}

class CareCompareSheet extends StatefulWidget {
  const CareCompareSheet({
    super.key,
    required this.service,
    required this.initial,
    required this.standardHours,
    required this.onChoose,
  });

  final ServiceModel service;
  final CareLevelModel? initial;
  final int standardHours;
  final ValueChanged<CareLevelModel> onChoose;

  @override
  State<CareCompareSheet> createState() => _CareCompareSheetState();
}

class _CareCompareSheetState extends State<CareCompareSheet> {
  late CareLevelModel? _picked = widget.initial;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final service = widget.service;
    final levels = service.sortedCareLevels;
    final resolved = {
      for (final l in levels) l.code: resolvedFeatures(l, levels),
    };
    // Rows: the union of every level's features, in first-seen order.
    final rows = <String>[];
    final seen = <String>{};
    for (final l in levels) {
      for (final f in resolved[l.code]!) {
        if (seen.add(f.label.toLowerCase())) rows.add(f.label);
      }
    }
    final item1 = representativeItem(service);
    final item2 = higherPricedItem(service);
    final hasImages = levels.any((l) => l.imageUrl != null);

    Widget cell(Widget child, {bool picked = false}) => Container(
      color: picked ? c.primary.withValues(alpha: .07) : null,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      alignment: Alignment.center,
      child: child,
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, color: c.textPrimary, height: 1.25),
      ),
    );
    Widget value(String text, {bool bold = false}) => Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        color: c.textPrimary,
      ),
    );
    TableRow row(String name, Widget Function(CareLevelModel l) build) =>
        TableRow(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.border, width: .5)),
          ),
          children: [
            label(name),
            for (final l in levels)
              cell(build(l), picked: _picked?.code == l.code),
          ],
        );
    String price(GarmentTypeModel g, CareLevelModel l) =>
        rupees(service.priceAt(g, l.code));

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                'Compare care levels',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                service.label,
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Table(
                  columnWidths: {
                    0: const FlexColumnWidth(1.5),
                    for (var i = 0; i < levels.length; i++)
                      i + 1: const FlexColumnWidth(1),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(
                      children: [
                        const SizedBox.shrink(),
                        for (final l in levels)
                          InkWell(
                            onTap: () => setState(() => _picked = l),
                            child: cell(
                              Column(
                                children: [
                                  Text(
                                    l.name,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color:
                                          _picked?.code == l.code
                                              ? c.primary
                                              : c.textPrimary,
                                    ),
                                  ),
                                  if (l.badgeText != null &&
                                      service.badgeStyle !=
                                          CareBadgeStyle.none) ...[
                                    const SizedBox(height: 3),
                                    CompareBadge(
                                      level: l,
                                      style: service.badgeStyle,
                                    ),
                                  ],
                                ],
                              ),
                              picked: _picked?.code == l.code,
                            ),
                          ),
                      ],
                    ),
                    if (hasImages)
                      row(
                        'Before / after',
                        (l) =>
                            l.imageUrl == null
                                ? value('—')
                                : ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    l.imageUrl!,
                                    height: 64,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => value('—'),
                                  ),
                                ),
                      ),
                    for (final name in rows)
                      row(name, (l) {
                        final f =
                            resolved[l.code]!
                                .where(
                                  (x) =>
                                      x.label.toLowerCase() ==
                                      name.toLowerCase(),
                                )
                                .firstOrNull;
                        if (f == null) {
                          return Semantics(
                            label: '$name: not listed for ${l.name}',
                            child: value('—'),
                          );
                        }
                        return Semantics(
                          label:
                              '$name: ${f.included ? 'included' : 'not included'} in ${l.name}',
                          excludeSemantics: true,
                          child: CareTick(included: f.included, size: 18),
                        );
                      }),
                    row(
                      'Ready in',
                      (l) => value(
                        hoursLabel(l.turnaroundHours ?? widget.standardHours),
                      ),
                    ),
                    if (item1 != null)
                      row(
                        item1.name,
                        (l) => value(price(item1, l), bold: true),
                      ),
                    if (item2 != null)
                      row(
                        item2.name,
                        (l) => value(price(item2, l), bold: true),
                      ),
                    if (cashbackOnIn(context))
                      row(
                        'Cashback',
                        (l) => value(l.cashbackMultiplierLabel ?? '1×'),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Text(
                'Final bill after the rider counts; you approve it.',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ),
            if (_picked != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    final l = _picked!;
                    Navigator.of(context).pop();
                    widget.onChoose(l);
                  },
                  child: Text(
                    'Choose ${_picked!.name}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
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

// ─── Ironing level sheet (shown before a booking with ironing is placed) ────

/// What the customer chose in [showIroningLevelSheet]: a level, or
/// [declined] for "Not sending ironing". The sheet returns null when it is
/// dismissed (nothing is booked then).
class IroningChoice {
  const IroningChoice.level(CareLevelModel this.level) : declined = false;
  const IroningChoice.decline() : level = null, declined = true;
  final CareLevelModel? level;
  final bool declined;
}

/// "₹22/shirt" for [level] (per piece when the service has no items).
String levelUnitPrice(ServiceModel service, CareLevelModel level) {
  final item = representativeItem(service);
  if (item == null) {
    final rate =
        level.pricePerPiece > 0 ? level.pricePerPiece : level.fromPrice;
    return '${rupees(rate)}/piece';
  }
  return '${rupees(service.priceAt(item, level.code))}/${item.name.toLowerCase()}';
}

/// "How should we iron your clothes?": the level cards with ticks and
/// crosses and the shirt price, a note that levels are for ironing only,
/// "Confirm `level`" and a quieter "Not sending ironing".
Future<IroningChoice?> showIroningLevelSheet(
  BuildContext context, {
  required ServiceModel service,
  required CareLevelModel? selected,
  required int standardHours,
  String? lastTimeCode,
}) {
  // A centred modal the customer has to answer: confirm a level, say they're
  // not sending ironing, or close it (nothing is booked then).
  return showDialog<IroningChoice>(
    context: context,
    barrierDismissible: false,
    builder:
        (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          backgroundColor: dialogContext.colors.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: IroningLevelSheet(
                  service: service,
                  initial: selected ?? service.defaultCareLevel,
                  standardHours: standardHours,
                  lastTimeCode: lastTimeCode,
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  tooltip: 'Back to order',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
            ],
          ),
        ),
  );
}

/// Shown on Confirm pickup when the order has no ironing, so nobody assumes
/// their clothes will be ironed. Returns true to book without ironing, false
/// when the customer wants to add ironing (or closes it).
Future<bool> showNoIroningDialog(
  BuildContext context, {
  required ServiceModel service,
}) async {
  final c = context.colors;
  final level = service.defaultCareLevel;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder:
        (dialogContext) => AlertDialog(
          backgroundColor: c.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Ironing is not included'),
          content: Text(
            'This order has no ironing, so your clothes come back cleaned as '
            'listed but not ironed.'
            '${level == null ? '' : '\n\nWant them ironed too? ${service.displayName ?? service.name}: ${level.name} from ${levelUnitPrice(service, level)}.'}',
            style: TextStyle(fontSize: 14, height: 1.4, color: c.textPrimary),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Add ironing'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Book without ironing'),
            ),
          ],
        ),
  );
  return result ?? false;
}

class IroningLevelSheet extends StatefulWidget {
  const IroningLevelSheet({
    super.key,
    required this.service,
    required this.initial,
    required this.standardHours,
    this.lastTimeCode,
  });

  final ServiceModel service;
  final CareLevelModel? initial;
  final int standardHours;
  final String? lastTimeCode;

  @override
  State<IroningLevelSheet> createState() => _IroningLevelSheetState();
}

class _IroningLevelSheetState extends State<IroningLevelSheet> {
  late CareLevelModel? _picked = widget.initial;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final service = widget.service;
    final last =
        widget.lastTimeCode == null
            ? null
            : service.careLevels
                .where((l) => l.code == widget.lastTimeCode)
                .firstOrNull;
    final item = representativeItem(service);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'How should we iron your clothes?',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    if (last != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Same as last time: ${last.name}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    CareLevelCards(
                      service: service,
                      selected: _picked,
                      standardHours: widget.standardHours,
                      priceLabel:
                          (l) =>
                              item == null
                                  ? levelUnitPrice(service, l)
                                  : '${item.name} ${rupees(service.priceAt(item, l.code))}',
                      onSelected: (l) => setState(() => _picked = l),
                    ),
                    Text(
                      'Care levels are for ironing only. Dry clean, home '
                      'linen, shoes and other services are priced as listed.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed:
                    _picked == null
                        ? null
                        : () => Navigator.of(
                          context,
                        ).pop(IroningChoice.level(_picked!)),
                child: Text(
                  _picked == null
                      ? 'Choose a level'
                      : 'Confirm ${_picked!.name}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed:
                  () =>
                      Navigator.of(context).pop(const IroningChoice.decline()),
              child: Text(
                'Not sending ironing',
                style: TextStyle(color: c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Ironing: Premium · ₹22/shirt · Change" with the level's ticks and
/// crosses underneath. Tapping opens the ironing level sheet.
class IroningLevelRow extends StatelessWidget {
  const IroningLevelRow({
    super.key,
    required this.service,
    required this.level,
    required this.onChange,
    this.lastTimeCode,
  });

  final ServiceModel service;
  final CareLevelModel level;
  final VoidCallback onChange;
  final String? lastTimeCode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = 'Ironing: ${level.name} · ${levelUnitPrice(service, level)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onChange,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  button: true,
                  label: '$text. Change',
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      Icon(Icons.iron_outlined, size: 18, color: c.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          text,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        'Change',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (lastTimeCode == level.code) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Same as last time: ${level.name}',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
                if (level.features.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  CareFeatureList(features: level.features, dense: true),
                ] else if (level.benefits.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    level.benefits,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
