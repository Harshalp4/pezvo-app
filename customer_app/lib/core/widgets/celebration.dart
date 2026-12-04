import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// Reusable "popper" celebration used across the app (booking confirmed, the
/// welcome popup, and any grateful moment).
///
/// Two corner poppers fire confetti inward-and-down and a pair of 🎉 emojis
/// pop in. Drop it into a [Stack] as the top-most child — it fills the space,
/// ignores pointers, and plays once on mount (or drive it via [controller]).
class CelebrationBurst extends StatefulWidget {
  /// Fire automatically the moment it mounts.
  final bool autoPlay;

  /// How long the confetti keeps emitting. Long by default so it runs the
  /// whole time the celebration is on screen (it stops on dispose).
  final Duration duration;

  /// Show the 🎉 emojis in the top corners (poppers). Confetti always fires.
  final bool showPoppers;

  /// Optional external controller to re-fire the burst on demand.
  final CelebrationController? controller;

  const CelebrationBurst({
    super.key,
    this.autoPlay = true,
    this.duration = const Duration(seconds: 60),
    this.showPoppers = true,
    this.controller,
  });

  @override
  State<CelebrationBurst> createState() => _CelebrationBurstState();
}

class _CelebrationBurstState extends State<CelebrationBurst>
    with TickerProviderStateMixin {
  late final ConfettiController _left;
  late final ConfettiController _right;
  late final AnimationController _poppers;

  static const _colors = <Color>[
    AppColors.green,
    AppColors.brandBlue,
    AppColors.gold,
    Color(0xFF35C07E),
    Color(0xFFEC4899),
    Color(0xFF22D3EE),
  ];

  @override
  void initState() {
    super.initState();
    _left = ConfettiController(duration: widget.duration);
    _right = ConfettiController(duration: widget.duration);
    // Poppers bob + tilt continuously so there is always motion on screen.
    _poppers = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat(reverse: true);
    widget.controller?._attach(play);
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => play());
    }
  }

  void play() {
    if (!mounted) return;
    _left.play();
    _right.play();
  }

  @override
  void dispose() {
    widget.controller?._detach();
    _left.dispose();
    _right.dispose();
    _poppers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SafeArea(
        child: Stack(
          children: [
            // Left popper — blasts down-and-right, loops while on screen.
            Align(
              alignment: Alignment.topLeft,
              child: ConfettiWidget(
                confettiController: _left,
                blastDirection: math.pi / 3,
                emissionFrequency: 0.04,
                numberOfParticles: 8,
                maxBlastForce: 24,
                minBlastForce: 10,
                gravity: 0.3,
                shouldLoop: true,
                colors: _colors,
              ),
            ),
            // Right popper — blasts down-and-left, loops while on screen.
            Align(
              alignment: Alignment.topRight,
              child: ConfettiWidget(
                confettiController: _right,
                blastDirection: 2 * math.pi / 3,
                emissionFrequency: 0.04,
                numberOfParticles: 8,
                maxBlastForce: 24,
                minBlastForce: 10,
                gravity: 0.3,
                shouldLoop: true,
                colors: _colors,
              ),
            ),
            if (widget.showPoppers) ...[
              _corner(left: true),
              _corner(left: false),
            ],
          ],
        ),
      ),
    );
  }

  Widget _corner({required bool left}) {
    return Align(
      alignment: left ? Alignment.topLeft : Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedBuilder(
          animation: _poppers,
          builder: (context, _) {
            final v = _poppers.value; // 0..1 (reversing)
            final scale = 0.92 + 0.16 * v; // continuous bob
            final tilt = (left ? -1 : 1) * (0.04 + 0.10 * v); // continuous tilt
            // Mirror the left one so both 🎉 point inward.
            return Transform.rotate(
              angle: tilt,
              child: Transform.scale(
                scale: scale,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()..scale(left ? -1.0 : 1.0, 1.0),
                  child: const Text(
                    '\u{1F389}',
                    style: TextStyle(fontSize: 32),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Lets a parent re-fire a [CelebrationBurst] on demand (e.g. a "celebrate
/// again" tap). Optional — the burst auto-plays without one.
class CelebrationController {
  VoidCallback? _play;
  void _attach(VoidCallback play) => _play = play;
  void _detach() => _play = null;
  void play() => _play?.call();
}
