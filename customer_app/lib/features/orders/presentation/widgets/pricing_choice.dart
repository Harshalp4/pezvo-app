import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// The "How should we price it?" choice — two self-explaining cards.
///
/// Design (approved wireframe): no default selection, required, soft nudge.
///  • Glance  — living icons (a ticking receipt / a driving scooter).
///  • Flip    — tapping a card flips it in 3D to reveal a 3-step explainer
///              with a guiding hand walking the steps.
///  • Compare — a "Compare both" link opens the when-do-I-pay journey sheet.
///
/// Fully theme-aware: surfaces/text come from [context.colors]; the brand
/// accents (green for "exact price", gold for "fastest") read correctly on
/// both the light and dark grounds.
class PricingChoiceCards extends StatelessWidget {
  /// null = nothing chosen yet, true = "Add items", false = "Rider counts".
  final bool? selected;
  final ValueChanged<bool> onSelect;
  final VoidCallback onCompare;

  /// When true (the nudge is active) the cards pulse to draw the eye.
  final bool highlight;

  const PricingChoiceCards({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onCompare,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // IntrinsicHeight bounds the Row's height so the two cards can match
        // the taller one (stretch) without an unbounded-height crash.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _PricingCard(
                  addItems: true,
                  selected: selected == true,
                  dimmed: selected == false,
                  highlight: highlight && selected == null,
                  onTap: () => onSelect(true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PricingCard(
                  addItems: false,
                  selected: selected == false,
                  dimmed: selected == true,
                  highlight: highlight && selected == null,
                  onTap: () => onSelect(false),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        GestureDetector(
          onTap: onCompare,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Text(
              'Compare both  →',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: context.colors.primary,
                decoration: TextDecoration.underline,
                decorationColor: context.colors.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── One pricing card (radio-style; neutral until selected) ──────────────────

class _PricingCard extends StatefulWidget {
  final bool addItems; // true = "Add items", false = "Rider counts"
  final bool selected;
  final bool dimmed; // the OTHER card is selected -> fade this one back
  final bool highlight; // nudge pulse while no choice is made
  final VoidCallback onTap;

  const _PricingCard({
    required this.addItems,
    required this.selected,
    required this.dimmed,
    required this.highlight,
    required this.onTap,
  });

  @override
  State<_PricingCard> createState() => _PricingCardState();
}

class _PricingCardState extends State<_PricingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  bool get _wantPulse => widget.highlight && !widget.selected;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (_wantPulse) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _PricingCard old) {
    super.didUpdateWidget(old);
    if (_wantPulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!_wantPulse && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final blue = c.brandBlue;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseSurface = isDark ? c.surfaceLight : c.surface;

    final content = Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 2),
            SizedBox(
              height: 24,
              child: Center(
                child:
                    widget.addItems
                        ? const _ReceiptTicker()
                        : const _ScooterDriver(),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.addItems ? 'Add items now' : 'Rider counts',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            Text(
              widget.addItems ? 'see your estimate' : 'at pickup',
              style: TextStyle(fontSize: 9, color: c.textSecondary),
            ),
            const SizedBox(height: 5),
            _Chip(
              label: widget.addItems ? 'Price estimate' : 'Fastest',
              accent: widget.selected ? blue : c.textSecondary,
              light: false,
            ),
          ],
        ),
        // Radio indicator — the single clearest "which is chosen" signal.
        Positioned(
          top: -2,
          left: -2,
          child: Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.selected ? blue : Colors.transparent,
              border: Border.all(
                color: widget.selected ? blue : c.border,
                width: 1.6,
              ),
            ),
            child:
                widget.selected
                    ? const Icon(Icons.check, size: 11, color: Colors.white)
                    : null,
          ),
        ),
      ],
    );

    Widget card = AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final pulseAmt = _wantPulse ? _pulse.value : 0.0;
        return Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          decoration: BoxDecoration(
            // Both cards share ONE neutral base; colour only marks the chosen
            // one (blue border + tint). No green/gold identity.
            color:
                widget.selected
                    ? Color.alphaBlend(
                      blue.withValues(alpha: isDark ? 0.20 : 0.10),
                      baseSurface,
                    )
                    : baseSurface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: widget.selected ? blue : c.border,
              width: widget.selected ? 2 : 1.4,
            ),
            boxShadow: [
              if (widget.selected)
                BoxShadow(
                  color: blue.withValues(alpha: 0.24),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              if (pulseAmt > 0)
                BoxShadow(
                  color: blue.withValues(alpha: 0.10 + 0.20 * pulseAmt),
                  blurRadius: 8 + 12 * pulseAmt,
                  spreadRadius: 1 + 2 * pulseAmt,
                ),
            ],
          ),
          child: child,
        );
      },
      child: content,
    );

    card = GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        button: true,
        selected: widget.selected,
        label:
            widget.addItems
                ? 'Add items now, see your estimate'
                : 'Rider counts items at pickup',
        child: card,
      ),
    );

    // Fade the unselected card back so the chosen one clearly stands out.
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: widget.dimmed ? 0.85 : 1.0,
      child: card,
    );
  }
}

class _ReceiptTicker extends StatelessWidget {
  const _ReceiptTicker();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_rounded, size: 14, color: c.textSecondary),
          const SizedBox(width: 4),
          const Text(
            'See prices',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.green,
            ),
          ),
        ],
      ),
    );
  }
}

/// A scooter that drives back and forth — "we come and count".
class _ScooterDriver extends StatefulWidget {
  const _ScooterDriver();

  @override
  State<_ScooterDriver> createState() => _ScooterDriverState();
}

class _ScooterDriverState extends State<_ScooterDriver>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final dx = (Curves.easeInOut.transform(_c.value) - 0.5) * 22;
        final bob = math.sin(_c.value * math.pi * 4) * 1.2;
        return Transform.translate(
          offset: Offset(dx, bob),
          child: const Text('\u{1F6F5}', style: TextStyle(fontSize: 20)),
        );
      },
    );
  }
}

// ─── Chip ────────────────────────────────────────────────────────────────────

class _Chip extends StatelessWidget {
  final String label;
  final Color accent;
  final bool light; // gold chip needs dark ink

  const _Chip({required this.label, required this.accent, required this.light});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
          color: light ? AppColors.goldInk : Colors.white,
        ),
      ),
    );
  }
}

// ─── Compare sheet (the when-do-I-pay journey) ───────────────────────────────

Future<void> showPricingCompareSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _CompareSheet(),
  );
}

class _CompareSheet extends StatefulWidget {
  const _CompareSheet();

  @override
  State<_CompareSheet> createState() => _CompareSheetState();
}

class _CompareSheetState extends State<_CompareSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        18 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: c.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'When do you learn the price?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Same price both ways — it’s about when & effort',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          const SizedBox(height: 18),
          _JourneyTrack(
            title: '\u{1F9FE} Add items now',
            note: 'price known now',
            noteColor: AppColors.green,
            fillColor: AppColors.green,
            controller: _c,
            movingScooter: false,
          ),
          const SizedBox(height: 12),
          _JourneyTrack(
            title: '\u{1F6F5} Rider counts',
            note: 'price at pickup',
            noteColor: AppColors.gold,
            fillColor: AppColors.gold,
            controller: _c,
            movingScooter: true,
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                AppColors.gold.withValues(alpha: 0.14),
                c.surface,
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.gold),
            ),
            child: Text(
              '✓  Both cost exactly the same',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Got it'),
            ),
          ),
        ],
      ),
    );
  }
}

class _JourneyTrack extends StatelessWidget {
  final String title;
  final String note;
  final Color noteColor;
  final Color fillColor;
  final AnimationController controller;
  final bool movingScooter;

  const _JourneyTrack({
    required this.title,
    required this.note,
    required this.noteColor,
    required this.fillColor,
    required this.controller,
    required this.movingScooter,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      decoration: BoxDecoration(
        color: c.surfaceLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              Text(
                note,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: noteColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 22,
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                return LayoutBuilder(
                  builder: (context, cons) {
                    final w = cons.maxWidth;
                    // Add-items: price flag sits early & fixed. Rider: scooter
                    // drives across, price flag pops near the end.
                    final progress =
                        movingScooter
                            ? Curves.easeInOut.transform(controller.value)
                            : 0.16;
                    final flagVisible =
                        movingScooter ? controller.value > 0.82 : true;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // rail
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 9,
                          child: Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: c.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        // fill
                        Positioned(
                          left: 0,
                          top: 9,
                          child: Container(
                            width: (movingScooter ? progress : 0.16) * w,
                            height: 3,
                            decoration: BoxDecoration(
                              color: fillColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        // moving marker
                        Positioned(
                          left: (progress * w - 7).clamp(0.0, w - 14),
                          top: 2,
                          child:
                              movingScooter
                                  ? const Text(
                                    '\u{1F6F5}',
                                    style: TextStyle(fontSize: 14),
                                  )
                                  : Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: fillColor,
                                      border: Border.all(
                                        color: c.surface,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                        ),
                        // price flag
                        if (flagVisible)
                          Positioned(
                            left: (movingScooter ? 0.86 : 0.16) * w - 10,
                            top: -3,
                            child: Text(
                              movingScooter
                                  ? '\u{1F4B0}'
                                  : '\u{1F4B0} \u{2713}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
