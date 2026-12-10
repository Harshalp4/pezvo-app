import 'package:flutter/material.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart'
    show carePricedItems, hoursLabel;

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
/// "Ready in", two example item prices and coins, optional pictures, and a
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
                                  if (l.badgeText != null) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      l.badgeText!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: GoldTones.ink,
                                      ),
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
                    row('Coins', (l) => value(l.coinMultiplierLabel ?? '1×')),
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
