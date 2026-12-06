import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/gold.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/offer_ribbon.dart';
import '../offer_actions.dart';
import '../providers/offer_ribbons_provider.dart';
import 'offer_palette.dart';

/// The one offer ribbon for a screen.
///
/// * 0 live ribbons → nothing.
/// * 1 → a slim bar (gold / teal / cream) with an action pill.
/// * 2+ → one bar that scrolls horizontally (ticker) with a pause button.
/// * When the draft's coupon equals a ribbon's code → the green applied bar.
class OfferRibbonBar extends ConsumerWidget {
  const OfferRibbonBar({
    super.key,
    required this.screen,
    this.appliedSaving,
    this.navigateOnApply = true,
    this.forceStyle,
    this.margin = EdgeInsets.zero,
  });

  /// Screen token (`home`, `services`, `summary`, `orders`, `profile`,
  /// `rewards`).
  final String screen;

  /// The real coupon discount the screen computed (Order summary). When set
  /// and > 0 the applied bar reads "You're saving ₹X with CODE".
  final double? appliedSaving;

  /// After APPLY, open booking. Off on the summary and order screens.
  final bool navigateOnApply;

  /// Overrides every ribbon's style (e.g. teal on order screens).
  final String? forceStyle;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ribbons = ref.watch(offerRibbonsForScreenProvider(screen));
    if (ribbons.isEmpty) return const SizedBox.shrink();
    final code = ref.watch(createOrderFlowProvider.select((f) => f.couponCode));
    final applied = ribbons.where((r) => r.isApplied(code)).firstOrNull;

    final Widget bar;
    if (applied != null) {
      bar = _AppliedBar(ribbon: applied, saving: appliedSaving);
    } else if (ribbons.length == 1) {
      bar = _SingleRibbon(
        ribbon: ribbons.first,
        screen: screen,
        navigate: navigateOnApply,
        style: forceStyle ?? ribbons.first.style,
      );
    } else {
      bar = _TickerRibbon(
        ribbons: ribbons,
        screen: screen,
        navigate: navigateOnApply,
        style: forceStyle ?? ribbons.first.style,
      );
    }
    return Padding(padding: margin, child: bar);
  }
}

// ─── Shell ─────────────────────────────────────────────────────────────────

class _Shell extends StatefulWidget {
  const _Shell({
    required this.palette,
    required this.child,
    this.shine = false,
  });
  final OfferPalette palette;
  final Widget child;
  final bool shine;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = widget.shine && !MediaQuery.of(context).disableAnimations;
    if (animate && !_shine.isAnimating) {
      _shine.repeat();
    } else if (!animate && _shine.isAnimating) {
      _shine.stop();
      _shine.value = 0;
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(color: p.background, gradient: p.gradient),
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            widget.child,
            if (_shine.isAnimating)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _shine,
                    builder: (context, _) {
                      // Sweep during the first 35% of the cycle, then rest.
                      final t = (_shine.value / .35).clamp(0.0, 1.0);
                      return Align(
                        alignment: Alignment(-1.6 + 3.2 * t, 0),
                        child: const FractionallySizedBox(
                          widthFactor: .22,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0x00FFFFFF),
                                  Color(0x59FFFFFF),
                                  Color(0x00FFFFFF),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Pieces ────────────────────────────────────────────────────────────────

class _RibbonIcon extends StatelessWidget {
  const _RibbonIcon({required this.style, required this.palette});
  final String style;
  final OfferPalette palette;

  @override
  Widget build(BuildContext context) {
    if (style == OfferStyle.cream) {
      return const GoldCoin(size: 24, symbol: 'C');
    }
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(color: palette.accent, shape: BoxShape.circle),
      child: Icon(
        Icons.card_giftcard_rounded,
        size: 15,
        color:
            style == OfferStyle.teal
                ? AppColors.primary
                : OfferPalette.tealLight,
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.palette});
  final String label;
  final OfferPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: palette.pillBg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
        color: palette.pillText,
      ),
    ),
  );
}

String? _pillLabel(OfferRibbon r) => switch (r.actionType) {
  OfferAction.applyCode => 'APPLY',
  OfferAction.route || OfferAction.url => 'VIEW',
  _ => null,
};

String _semantics(OfferRibbon r) {
  final b = StringBuffer('Offer: ${r.text}');
  if (r.hasCode) b.write('. Code ${r.code}');
  if (r.actionType == OfferAction.applyCode) b.write('. Double tap to apply');
  return b.toString();
}

/// "2d 04h" chip; refreshes every minute.
class OfferCountdownChip extends ConsumerStatefulWidget {
  const OfferCountdownChip({
    super.key,
    required this.ribbon,
    required this.palette,
  });
  final OfferRibbon ribbon;
  final OfferPalette palette;

  @override
  ConsumerState<OfferCountdownChip> createState() => _CountdownState();
}

class _CountdownState extends ConsumerState<OfferCountdownChip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ribbon;
    if (!r.showCountdown) return const SizedBox.shrink();
    final label = countdownLabel(r.endsAt, ref.watch(offerFeedProvider).now());
    if (label == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: widget.palette.text.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 11, color: widget.palette.text),
          const SizedBox(width: 3),
          Text(
            label,
            semanticsLabel: 'Ends in $label',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: widget.palette.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _DismissButton extends StatelessWidget {
  const _DismissButton({required this.color, required this.onTap});
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: 'Hide for today',
    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    padding: EdgeInsets.zero,
    icon: Icon(Icons.close_rounded, size: 18, color: color),
  );
}

// ─── Single ribbon ─────────────────────────────────────────────────────────

class _SingleRibbon extends ConsumerWidget {
  const _SingleRibbon({
    required this.ribbon,
    required this.screen,
    required this.navigate,
    required this.style,
  });
  final OfferRibbon ribbon;
  final String screen;
  final bool navigate;
  final String style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = OfferPalette.of(context, style);
    final pill = _pillLabel(ribbon);
    final tappable = ribbon.actionType != OfferAction.none;
    return _Shell(
      palette: p,
      shine: style == OfferStyle.gold,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: tappable,
              label: _semantics(ribbon),
              excludeSemantics: true,
              child: InkWell(
                onTap:
                    tappable
                        ? () => runOfferAction(
                          context,
                          ref,
                          ribbon,
                          navigate: navigate,
                          screen: screen,
                        )
                        : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      10,
                      6,
                      ribbon.dismissible ? 2 : 10,
                      6,
                    ),
                    child: Row(
                      children: [
                        _RibbonIcon(style: style, palette: p),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _MarqueeText(
                            text: TextSpan(
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                              children: [
                                TextSpan(text: ribbon.text),
                                if (ribbon.code != null)
                                  TextSpan(
                                    text: ' · ${ribbon.code}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        OfferCountdownChip(ribbon: ribbon, palette: p),
                        if (pill != null) ...[
                          const SizedBox(width: 8),
                          _Pill(label: pill, palette: p),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (ribbon.dismissible)
            _DismissButton(
              color: p.text,
              onTap:
                  () => ref
                      .read(hiddenOfferRibbonsProvider.notifier)
                      .hide(ribbon),
            ),
        ],
      ),
    );
  }
}

// ─── Applied ───────────────────────────────────────────────────────────────

class _AppliedBar extends ConsumerWidget {
  const _AppliedBar({required this.ribbon, this.saving});
  final OfferRibbon ribbon;
  final double? saving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = OfferPalette.applied(context);
    final code = ribbon.code!;
    final String text;
    final min = ribbon.minOrderAmount;
    final minText = min > 0 ? ' on orders of ${rupees(min)}+' : '';
    if (saving != null && saving! > 0) {
      text = 'You\'re saving ${rupees(saving!)} with $code';
    } else if (saving != null && min > 0) {
      // On the summary with no discount yet: the basket is below the minimum.
      text = '$code added · works$minText';
    } else if (ribbon.savingUpTo != null) {
      text = '$code applied · up to ${rupees(ribbon.savingUpTo!)} off$minText';
    } else {
      text = '$code applied';
    }
    return _Shell(
      palette: p,
      child: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 22, color: p.accent),
            const SizedBox(width: 9),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => undoOfferCode(ref),
              style: TextButton.styleFrom(
                foregroundColor: p.text,
                minimumSize: const Size(56, 44),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  decoration: TextDecoration.underline,
                ),
              ),
              child: Text('Undo', semanticsLabel: 'Undo, remove $code'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Ticker ────────────────────────────────────────────────────────────────

class _TickerRibbon extends ConsumerStatefulWidget {
  const _TickerRibbon({
    required this.ribbons,
    required this.screen,
    required this.navigate,
    required this.style,
  });
  final List<OfferRibbon> ribbons;
  final String screen;
  final bool navigate;
  final String style;

  @override
  ConsumerState<_TickerRibbon> createState() => _TickerRibbonState();
}

class _TickerRibbonState extends ConsumerState<_TickerRibbon>
    with SingleTickerProviderStateMixin {
  static const _speed = 36.0; // logical px per second
  final _scroll = ScrollController();
  late final Ticker _ticker = createTicker(_onTick);
  Duration _last = Duration.zero;
  bool _paused = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.of(context).disableAnimations;
    _sync();
  }

  void _sync() {
    final run = !_reduced && !_paused;
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!pos.hasContentDimensions || pos.maxScrollExtent <= 0) return;
    // The content is two copies; wrap after one copy's width.
    final copy = (pos.maxScrollExtent + pos.viewportDimension) / 2;
    var next = pos.pixels + _speed * dt;
    if (next >= copy) next -= copy;
    _scroll.jumpTo(next.clamp(0.0, pos.maxScrollExtent));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _segment(OfferRibbon r, OfferPalette p) {
    final pill = _pillLabel(r);
    final tappable = r.actionType != OfferAction.none;
    return Semantics(
      button: tappable,
      label: _semantics(r),
      excludeSemantics: true,
      child: InkWell(
        onTap:
            tappable
                ? () => runOfferAction(
                  context,
                  ref,
                  r,
                  navigate: widget.navigate,
                  screen: widget.screen,
                )
                : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _RibbonIcon(style: widget.style, palette: p),
                const SizedBox(width: 8),
                Text(
                  r.text,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                OfferCountdownChip(ribbon: r, palette: p),
                if (pill != null) ...[
                  const SizedBox(width: 8),
                  _Pill(label: pill, palette: p),
                ],
                const SizedBox(width: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = OfferPalette.of(context, widget.style);
    final moving = !_reduced;
    final segments = [for (final r in widget.ribbons) _segment(r, p)];
    final allDismissible = widget.ribbons.every((r) => r.dismissible);
    return Semantics(
      container: true,
      label: '${widget.ribbons.length} offers',
      child: _Shell(
        palette: p,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                physics:
                    moving && !_paused
                        ? const NeverScrollableScrollPhysics()
                        : const ClampingScrollPhysics(),
                child: Row(
                  children: [
                    ...segments,
                    // Second copy makes the loop seamless; reduced motion
                    // shows one static copy.
                    if (moving)
                      for (final r in widget.ribbons)
                        ExcludeSemantics(child: _segment(r, p)),
                  ],
                ),
              ),
            ),
            if (moving)
              IconButton(
                onPressed:
                    () => setState(() {
                      _paused = !_paused;
                      _sync();
                    }),
                tooltip: _paused ? 'Play offers' : 'Pause offers',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: Icon(
                  _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  size: 20,
                  color: p.text,
                ),
              ),
            if (allDismissible)
              _DismissButton(
                color: p.text,
                onTap: () {
                  final hidden = ref.read(hiddenOfferRibbonsProvider.notifier);
                  for (final r in widget.ribbons) {
                    hidden.hide(r);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// One line of text that scrolls sideways when it does not fit, like the
/// ticker. Short text stays still; reduced motion shows it with an ellipsis.
class _MarqueeText extends StatefulWidget {
  const _MarqueeText({required this.text});
  final TextSpan text;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  static const _gap = 40.0;
  static const _speed = 30.0; // logical px per second
  AnimationController? _c;
  double _loop = 0;

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _ensure(double loop) {
    if (_c != null && _loop == loop) return;
    _loop = loop;
    _c?.dispose();
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (loop / _speed * 1000).round()),
    )..repeat();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final tp = TextPainter(
          text: widget.text,
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout();
        final still = Text.rich(
          widget.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
        if (tp.width <= box.maxWidth ||
            MediaQuery.of(context).disableAnimations) {
          _c?.stop();
          return still;
        }
        _ensure(tp.width + _gap);
        final line = Text.rich(widget.text, maxLines: 1, softWrap: false);
        return ClipRect(
          child: SizedBox(
            height: tp.height,
            child: AnimatedBuilder(
              animation: _c!,
              builder:
                  (context, _) => OverflowBox(
                    alignment: Alignment.centerLeft,
                    maxWidth: double.infinity,
                    child: Transform.translate(
                      offset: Offset(-_c!.value * _loop, 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [line, const SizedBox(width: _gap), line],
                      ),
                    ),
                  ),
            ),
          ),
        );
      },
    );
  }
}
