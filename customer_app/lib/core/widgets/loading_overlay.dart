import 'package:flutter/material.dart';
import '../constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// Wraps a [child] widget and optionally shows a full-screen semi-transparent
/// loading overlay with a [CircularProgressIndicator] in the primary color.
class LoadingOverlay extends StatelessWidget {
  const LoadingOverlay({
    super.key,
    required this.isLoading,
    required this.child,
    this.message,
    this.barrierColor,
  });

  final bool isLoading;
  final Widget child;
  final String? message;
  final Color? barrierColor;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        if (isLoading)
          Positioned.fill(
            child: _OverlayContent(
              message: message,
              barrierColor: barrierColor,
            ),
          ),
      ],
    );
  }
}

/// A standalone full-screen loading screen (useful as a route-level overlay).
class FullScreenLoader extends StatelessWidget {
  const FullScreenLoader({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Center(child: _LoadingCard(message: message)),
    );
  }
}

// ---------------------------------------------------------------------------
// Internal widgets
// ---------------------------------------------------------------------------

class _OverlayContent extends StatelessWidget {
  const _OverlayContent({this.message, this.barrierColor});

  final String? message;
  final Color? barrierColor;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: barrierColor ?? Colors.black.withOpacity(0.55),
      child: Center(child: _LoadingCard(message: message)),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard({this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    // Wrapped in a transparent [Material] so the message [Text] always has a
    // Material/DefaultTextStyle ancestor. Without it, an overlay card that is a
    // sibling of the page's Scaffold (as in [LoadingOverlay]) inherits the
    // framework's fallback style and renders the yellow double-underline
    // debug artifact.
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.colors.border, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLoader(),
            if (message != null) ...[
              const SizedBox(height: 16),
              Text(
                message!,
                style: AppTextStyles.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The app's standard inline / section loading spinner.
///
/// Use this everywhere a page, list or section needs a spinner (e.g. inside
/// `AsyncValue.when(loading: …)` or a `FutureBuilder`) so every loader has the
/// same size, stroke width and primary color. It does not center itself — wrap
/// it in a [Center] at the call site as needed.
class AppLoader extends StatelessWidget {
  const AppLoader({
    super.key,
    this.size = 40,
    this.strokeWidth = 2.5,
    this.color,
    this.message,
  });

  /// Diameter of the spinner. Defaults to the standard 40px used app-wide.
  final double size;
  final double strokeWidth;

  /// Overrides the spinner color. Defaults to `context.colors.primary`.
  final Color? color;

  /// Optional caption shown beneath the spinner.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final spinner = SizedBox(
      height: size,
      width: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        valueColor: AlwaysStoppedAnimation<Color>(
          color ?? context.colors.primary,
        ),
      ),
    );

    if (message == null) return spinner;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        spinner,
        const SizedBox(height: 16),
        Text(
          message!,
          style: AppTextStyles.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
