// Filter chips for ops lists: the shop board's SLOT / AREA / CARE panel
// (tablet) and the rider job list's compact bar (phone). Logic lives in
// core/care/ops_list_filter.dart; these only draw the chips.

import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';

const kFilterTeal = Color(0xFF0F5C63);
const _border = Color(0xFFD8E3E1);
const _text = Color(0xFF16363C);
const _muted = Color(0xFF50686C);

/// One chip: ≥44px tall, filled teal with white text when selected.
class OpsFilterChip extends StatelessWidget {
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  const OpsFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : _text;
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: selected ? kFilterTeal : Colors.white,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? kFilterTeal : _border),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Colors.white.withValues(alpha: .85)
                            : _muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

CareFilter _careFromValue(String? v) => switch (v) {
      'premium' => CareFilter.premium,
      'express' => CareFilter.express,
      'premiumOrExpress' => CareFilter.premiumOrExpress,
      _ => CareFilter.all,
    };

/// Shop board panel: three labelled rows of chips that wrap on narrow screens.
class ShopFilterPanel extends StatelessWidget {
  final OpsFilterOptions options;
  final OpsListFilter filter;
  final ValueChanged<OpsListFilter> onChanged;

  const ShopFilterPanel({
    super.key,
    required this.options,
    required this.filter,
    required this.onChanged,
  });

  Widget _row(String title, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: _muted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: chips),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('shop-filter-panel'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row('SLOT', [
            for (final o in options.slots)
              OpsFilterChip(
                key: ValueKey('slot-chip-${o.value ?? 'all'}'),
                label: o.label,
                count: o.count,
                icon: o.value == kNowNextSlot ? Icons.schedule : null,
                selected: filter.slot == o.value,
                onTap: () => onChanged(filter.copyWith(slot: () => o.value)),
              ),
          ]),
          _row('AREA', [
            for (final o in options.areas)
              OpsFilterChip(
                key: ValueKey('area-chip-${o.value ?? 'all'}'),
                label: o.label,
                count: o.count,
                selected: filter.area == o.value,
                onTap: () => onChanged(filter.copyWith(area: () => o.value)),
              ),
          ]),
          _row('CARE', [
            for (final o in options.care)
              OpsFilterChip(
                key: ValueKey('care-chip-${o.value ?? 'all'}'),
                label: o.label,
                count: o.count,
                icon: o.value == 'express'
                    ? Icons.bolt
                    : (o.value == null ? null : Icons.star_rounded),
                selected: filter.care == _careFromValue(o.value),
                onTap: () =>
                    onChanged(filter.copyWith(care: _careFromValue(o.value))),
              ),
          ]),
          _row('TEST ORDERS', [
            OpsFilterChip(
              key: const ValueKey('shop-hide-test'),
              label: 'Hide test',
              icon: Icons.science_outlined,
              selected: filter.hideTest,
              onTap: () => onChanged(filter.copyWith(hideTest: !filter.hideTest)),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Rider job list bar: scrolling slot chips, an Area picker and a
/// "Premium only" toggle (Premium + Express).
class RiderFilterBar extends StatelessWidget {
  final OpsFilterOptions options;
  final OpsListFilter filter;
  final ValueChanged<OpsListFilter> onChanged;

  const RiderFilterBar({
    super.key,
    required this.options,
    required this.filter,
    required this.onChanged,
  });

  Future<void> _pickArea(BuildContext context) async {
    final picked = await showModalBottomSheet<_AreaPick>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Area',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: _text,
                ),
              ),
            ),
            for (final o in options.areas)
              ListTile(
                key: ValueKey('area-option-${o.value ?? 'all'}'),
                minTileHeight: 52,
                title: Text(o.value == null ? 'All areas' : o.label),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${o.count}',
                        style: const TextStyle(
                            color: _muted, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 12),
                    Icon(
                      filter.area == o.value
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: filter.area == o.value ? kFilterTeal : _muted,
                    ),
                  ],
                ),
                onTap: () => Navigator.of(ctx).pop(_AreaPick(o.value)),
              ),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(filter.copyWith(area: () => picked.value));
  }

  @override
  Widget build(BuildContext context) {
    final premiumOnly = filter.care == CareFilter.premiumOrExpress;
    final premiumCount =
        options.care.where((o) => o.value == 'premiumOrExpress').firstOrNull?.count;
    return SizedBox(
      key: const ValueKey('rider-filter-bar'),
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        children: [
          OpsFilterChip(
            key: const ValueKey('rider-area'),
            label: filter.area ?? 'Area',
            icon: Icons.place_outlined,
            selected: filter.area != null,
            onTap: () => _pickArea(context),
          ),
          const SizedBox(width: 8),
          OpsFilterChip(
            key: const ValueKey('rider-premium-only'),
            label: 'Premium only',
            count: premiumCount,
            icon: Icons.star_rounded,
            selected: premiumOnly,
            onTap: () => onChanged(filter.copyWith(
              care: premiumOnly ? CareFilter.all : CareFilter.premiumOrExpress,
            )),
          ),
          const SizedBox(width: 8),
          OpsFilterChip(
            key: const ValueKey('rider-hide-test'),
            label: 'Hide test',
            icon: Icons.science_outlined,
            selected: filter.hideTest,
            onTap: () => onChanged(filter.copyWith(hideTest: !filter.hideTest)),
          ),
          const SizedBox(width: 8),
          for (final o in options.slots) ...[
            OpsFilterChip(
              key: ValueKey('rider-slot-${o.value ?? 'all'}'),
              label: o.value == null ? 'All slots' : o.label,
              count: o.count,
              selected: filter.slot == o.value,
              onTap: () => onChanged(filter.copyWith(slot: () => o.value)),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _AreaPick {
  final String? value;
  const _AreaPick(this.value);
}
