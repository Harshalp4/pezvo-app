import 'package:flutter/material.dart';
import '../theme/app_color_scheme.dart';

/// Outlined "secondary" button with a subtle pulsing border + glow so it
/// stays visible without competing with the primary filled CTA next to it.
///
/// Use for "Add items now for exact estimate", "Pick services & items
/// first" — flow detours the user might want but the primary path skips.
class PulsingGhostButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;
  final double height;
  final double horizontalPadding;
  final EdgeInsetsGeometry? margin;
  final bool fullWidth;

  const PulsingGhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
    this.height = 40,
    this.horizontalPadding = 18,
    this.margin,
    this.fullWidth = false,
  });

  @override
  State<PulsingGhostButton> createState() => _PulsingGhostButtonState();
}

class _PulsingGhostButtonState extends State<PulsingGhostButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? context.colors.primary;
    final disabled = widget.onPressed == null;

    return Padding(
      padding: widget.margin ?? EdgeInsets.zero,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          // 0.0–1.0; ease in/out so the pulse feels organic
          final t = Curves.easeInOut.transform(_ctrl.value);
          // Border opacity 0.35 ↔ 0.95
          final borderOpacity = disabled ? 0.2 : (0.35 + 0.6 * t);
          // Glow opacity 0.0 ↔ 0.18
          final glowOpacity = disabled ? 0.0 : (0.05 + 0.13 * t);
          // Slight scale 1.0 ↔ 1.015 to suggest "breathing"
          final scale = 1.0 + (disabled ? 0.0 : 0.015 * t);

          return Transform.scale(
            scale: scale,
            child: GestureDetector(
              onTap: widget.onPressed,
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: widget.height,
                width: widget.fullWidth ? double.infinity : null,
                padding: EdgeInsets.symmetric(
                  horizontal: widget.horizontalPadding,
                ),
                decoration: BoxDecoration(
                  color: c.withOpacity(disabled ? 0.0 : glowOpacity * 0.4),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.withOpacity(borderOpacity),
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: c.withOpacity(glowOpacity),
                      blurRadius: 10 + 4 * t,
                      spreadRadius: 0.5,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize:
                      widget.fullWidth ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(
                        widget.icon,
                        size: 16,
                        color: c.withOpacity(disabled ? 0.4 : 1.0),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.withOpacity(disabled ? 0.4 : 1.0),
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
