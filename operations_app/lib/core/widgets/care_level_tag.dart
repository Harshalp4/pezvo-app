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

// ── Whole-order care look (Regular / Premium / Express cards) ──────────────

/// Colours of the care card look (approved wireframe).
class CareKindColors {
  static const gold = Color(0xFFB7791F);
  static const goldTint = Color(0xFFFFFAF0);
  static const orange = Color(0xFFC2410C);
  static const orangeTint = Color(0xFFFFF7F2);
  static const cue = Color(0xFF7A4F0F);
  static const regularBorder = Color(0xFFD8E3E1);

  /// 2px gold / orange border; null for Regular (keep the card's own border).
  static BorderSide? border(CareKind k) => switch (k) {
        CareKind.premium => const BorderSide(color: gold, width: 2),
        CareKind.express => const BorderSide(color: orange, width: 2),
        CareKind.regular => null,
      };

  /// Warm tint background; null for Regular (plain white card).
  static Color? tint(CareKind k) => switch (k) {
        CareKind.premium => goldTint,
        CareKind.express => orangeTint,
        CareKind.regular => null,
      };
}

/// "★ PREMIUM" (white on gold) / "EXPRESS · DUE 6 PM" (white on orange) /
/// a small grey "Regular" hint.
class CareKindChip extends StatelessWidget {
  final CareKind kind;

  /// Shown as "EXPRESS · DUE [dueLabel]" when known.
  final String? dueLabel;

  /// Show the small "Regular" hint for regular orders (else nothing).
  final bool showRegular;
  final bool large;

  const CareKindChip({
    super.key,
    required this.kind,
    this.dueLabel,
    this.showRegular = true,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    if (kind == CareKind.regular) {
      if (!showRegular) return const SizedBox.shrink();
      return Text(
        'Regular',
        key: const ValueKey('care-kind-regular'),
        style: TextStyle(
          fontSize: large ? 12 : 11,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF8A9C9F),
        ),
      );
    }
    final premium = kind == CareKind.premium;
    final bg = premium ? CareKindColors.gold : CareKindColors.orange;
    final text = premium
        ? 'PREMIUM'
        : (dueLabel == null || dueLabel!.isEmpty
            ? 'EXPRESS'
            : 'EXPRESS · DUE $dueLabel');
    return Container(
      key: ValueKey('care-kind-${kind.name}'),
      padding: EdgeInsets.symmetric(horizontal: large ? 9 : 7, vertical: large ? 4 : 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(premium ? Icons.star_rounded : Icons.bolt,
              size: large ? 14 : 12, color: Colors.white),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: large ? 12 : 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The extra premium lines on a card: "3 of 5 premium" and the handling cue
/// (rider: garment bag / handle with care; shop: hand finish). Renders
/// nothing for Regular orders.
class CareKindLines extends StatelessWidget {
  final CareKind kind;
  final int premiumCount;
  final int totalCount;
  final CareCueFor cueFor;

  const CareKindLines({
    super.key,
    required this.kind,
    required this.cueFor,
    this.premiumCount = 0,
    this.totalCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    if (kind == CareKind.regular) return const SizedBox.shrink();
    final count = premiumCountLine(premiumCount, totalCount);
    final cue = careHandlingCue(kind, cueFor);
    if (count == null && cue == null) return const SizedBox.shrink();
    final accent = kind == CareKind.express ? CareKindColors.orange : CareKindColors.gold;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (count != null)
            Row(
              children: [
                Icon(Icons.star_rounded, size: 15, color: accent),
                const SizedBox(width: 6),
                Text(
                  count,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ),
          if (cue != null) ...[
            if (count != null) const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.checkroom_rounded, size: 15, color: CareKindColors.cue),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    cue,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: CareKindColors.cue,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Top-of-detail-screen banner: the chip plus the premium lines on the
/// tinted background. Nothing for Regular orders.
class CareKindBanner extends StatelessWidget {
  final CareKind kind;
  final String? dueLabel;
  final int premiumCount;
  final int totalCount;
  final CareCueFor cueFor;
  final EdgeInsets margin;

  const CareKindBanner({
    super.key,
    required this.kind,
    required this.cueFor,
    this.dueLabel,
    this.premiumCount = 0,
    this.totalCount = 0,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    if (kind == CareKind.regular) return const SizedBox.shrink();
    return Container(
      key: ValueKey('care-banner-${kind.name}'),
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CareKindColors.tint(kind),
        borderRadius: BorderRadius.circular(12),
        border: Border.fromBorderSide(CareKindColors.border(kind)!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CareKindChip(kind: kind, dueLabel: dueLabel, large: true),
          CareKindLines(
            kind: kind,
            cueFor: cueFor,
            premiumCount: premiumCount,
            totalCount: totalCount,
          ),
        ],
      ),
    );
  }
}
