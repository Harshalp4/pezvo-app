import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';

/// REGULAR / PREMIUM / EXPRESS chip for an order's care level. Renders
/// nothing for orders without a level (older orders), so it can be dropped
/// into any row unconditionally.
class CareLevelTag extends StatelessWidget {
  final String? code;

  /// Slightly larger variant for detail headers.
  final bool large;

  const CareLevelTag({super.key, required this.code, this.large = false});

  static const _gold = Color(0xFFB7791F);
  static const _expressRed = Color(0xFFC2410C);
  static const _regularGrey = Color(0xFF50686C);

  /// (background, foreground, border) per level.
  static (Color, Color, Color?) colorsFor(String code) {
    switch (code) {
      case 'express':
        // Most prominent: solid fill.
        return (_expressRed, Colors.white, null);
      case 'premium':
        return (
          const Color(0xFFF6C344).withValues(alpha: 0.22),
          _gold,
          _gold.withValues(alpha: 0.55),
        );
      default:
        return (
          _regularGrey.withValues(alpha: 0.10),
          _regularGrey,
          _regularGrey.withValues(alpha: 0.35),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = normalizeCareLevelCode(code);
    final text = careLevelTagText(c);
    if (c == null || text == null) return const SizedBox.shrink();
    final (bg, fg, border) = colorsFor(c);
    return Container(
      key: ValueKey('care-tag-$c'),
      padding: EdgeInsets.symmetric(
        horizontal: large ? 9 : 7,
        vertical: large ? 3 : 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c == 'express') ...[
            Icon(Icons.bolt, size: large ? 13 : 11, color: fg),
            const SizedBox(width: 2),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: large ? 11 : 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact level picker for staff item builders (shop add-items, counter
/// orders): one chip per level from the catalogue, plus "No level" when
/// [allowNone] (older orders / walk-ins that didn't ask for one).
class CareLevelSelector extends StatelessWidget {
  final List<CareLevel> levels;
  final String? selected;
  final ValueChanged<String?> onChanged;
  final bool allowNone;

  /// Optional trailing text per level, e.g. a running total "₹229".
  final String Function(CareLevel level)? detail;

  const CareLevelSelector({
    super.key,
    required this.levels,
    required this.selected,
    required this.onChanged,
    this.allowNone = false,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    if (levels.isEmpty) return const SizedBox.shrink();
    final sel = normalizeCareLevelCode(selected);
    Widget chip(String key, String label, bool isSelected, VoidCallback onTap) =>
        ChoiceChip(
          key: ValueKey('care-level-$key'),
          label: Text(label),
          selected: isSelected,
          onSelected: (_) => onTap(),
          showCheckmark: false,
          selectedColor: const Color(0xFF044F60),
          labelStyle: TextStyle(
            color: isSelected ? Colors.white : null,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (allowNone) chip('none', 'No level', sel == null, () => onChanged(null)),
        for (final l in levels)
          chip(
            l.code,
            detail == null ? l.name : '${l.name} · ${detail!(l)}',
            sel == l.code,
            () => onChanged(l.code),
          ),
      ],
    );
  }
}
