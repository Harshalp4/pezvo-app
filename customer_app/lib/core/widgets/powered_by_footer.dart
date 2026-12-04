import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_color_scheme.dart';

/// A whisper-quiet brand credit line shown across the app: the small
/// "Designed & Developed by Bit2sky India Pvt Ltd" footer. Drop it into a
/// scaffold once (e.g. above the bottom nav in [MainShell], or at the bottom of
/// the splash / login) and it stays consistent everywhere.
///
/// Tapping it opens the About screen. Keep it muted — it should never compete
/// with page content.
class PoweredByFooter extends StatelessWidget {
  /// When true, adds bottom safe-area padding (use on pages with no bottom nav
  /// bar of their own, e.g. splash/login). Leave false when it sits directly
  /// above a bottom navigation bar that already handles the safe area.
  final bool safeArea;

  /// Slightly brighter treatment for dark hero grounds (e.g. splash gradient).
  final bool onDark;

  const PoweredByFooter({
    super.key,
    this.safeArea = false,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final muted =
        onDark ? Colors.white.withValues(alpha: 0.60) : context.colors.textHint;
    // Theme-aware: white on dark hero grounds, otherwise the brand blue that
    // stays readable on both light AND dark backgrounds (context.colors.brandBlue
    // is the deep logo navy on light, a lighter blue on dark).
    final brand = onDark ? Colors.white : context.colors.brandBlue;

    final line = Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 11, color: muted, height: 1.3),
        children: [
          const TextSpan(text: 'Designed & Developed by '),
          TextSpan(
            text: 'Bit2sky India Pvt Ltd',
            style: TextStyle(color: brand, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );

    final content = Padding(
      padding: EdgeInsets.only(top: 6, bottom: safeArea ? 0 : 7),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push('/about'),
        child: line,
      ),
    );

    return safeArea ? SafeArea(top: false, child: content) : content;
  }
}
