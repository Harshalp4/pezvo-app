import 'package:flutter/material.dart';

import '../theme/app_color_scheme.dart';

/// A bouncing "more below" arrow at the bottom right of a scrolling list.
///
/// Shows only while there is content below and the customer hasn't scrolled
/// yet; the first scroll hides it for good (until the screen opens again).
/// Tapping it scrolls about three quarters of a screen.
class ScrollDownCue extends StatefulWidget {
  const ScrollDownCue({super.key, required this.builder});

  /// Builds the list; pass the controller to its `controller`.
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  State<ScrollDownCue> createState() => _ScrollDownCueState();
}

class _ScrollDownCueState extends State<ScrollDownCue> {
  final _controller = ScrollController();
  bool _visible = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_update);
  }

  void _update() {
    if (_dismissed || !_controller.hasClients) return;
    final p = _controller.position;
    if (!p.hasContentDimensions) return;
    _dismissed = p.extentBefore > 0;
    final show = !_dismissed && p.extentAfter > 0;
    if (_visible != show) setState(() => _visible = show);
  }

  void _showMore() {
    final p = _controller.position;
    final target =
        (p.pixels + p.viewportDimension * .72)
            .clamp(0.0, p.maxScrollExtent)
            .toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          // Content loading in (or the list growing) can make "more below"
          // true without any scroll: re-check on layout changes too.
          onNotification: (n) {
            if (n.depth == 0) _update();
            return false;
          },
          child: widget.builder(context, _controller),
        ),
        if (_visible)
          Positioned(
            right: 4,
            bottom: 4,
            child: IconButton(
              tooltip: 'Scroll down',
              onPressed: _showMore,
              icon: const _Arrow(),
            ),
          ),
      ],
    );
  }
}

class _Arrow extends StatefulWidget {
  const _Arrow();

  @override
  State<_Arrow> createState() => _ArrowState();
}

class _ArrowState extends State<_Arrow> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = .5;
    } else if (!_motion.isAnimating) {
      _motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, -.1),
        end: const Offset(0, .1),
      ).animate(_motion.drive(CurveTween(curve: Curves.easeInOut))),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.brandBlue,
          // White ring: stays visible over the teal service cards.
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 5,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 24,
          color: colors.surface,
        ),
      ),
    );
  }
}
