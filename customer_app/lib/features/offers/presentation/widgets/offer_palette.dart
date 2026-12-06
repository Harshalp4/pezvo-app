import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/offer_ribbon.dart';

/// Colours for one ribbon style, light and dark.
class OfferPalette {
  const OfferPalette({
    required this.background,
    required this.text,
    required this.accent,
    required this.pillBg,
    required this.pillText,
    this.gradient,
  });

  final Color background;
  final Color text;

  /// Icon circle / chip colour.
  final Color accent;
  final Color pillBg;
  final Color pillText;
  final Gradient? gradient;

  static const goldGradient = LinearGradient(
    colors: [Color(0xFFC99446), Color(0xFFE6BF7E), Color(0xFFC99446)],
  );

  static const goldText = Color(0xFF30200B);
  static const tealLight = Color(0xFFF2D9B0);
  static const creamBg = Color(0xFFF5EBDC);
  static const creamText = Color(0xFF5A3F17);
  static const appliedBg = Color(0xFFE3F2EA);
  static const appliedText = Color(0xFF0B5A33);

  static OfferPalette of(BuildContext context, String style) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (style) {
      case OfferStyle.teal:
        return OfferPalette(
          background: dark ? const Color(0xFF0F2F36) : AppColors.primary,
          text: Colors.white,
          accent: AppColors.gold,
          pillBg: tealLight,
          pillText: AppColors.primary,
        );
      case OfferStyle.cream:
        return dark
            ? const OfferPalette(
              background: Color(0xFF3A2C17),
              text: tealLight,
              accent: AppColors.gold,
              pillBg: AppColors.gold,
              pillText: goldText,
            )
            : const OfferPalette(
              background: creamBg,
              text: creamText,
              accent: AppColors.gold,
              pillBg: creamText,
              pillText: creamBg,
            );
      default:
        return const OfferPalette(
          background: Color(0xFFD4A35B),
          text: goldText,
          accent: AppColors.primary,
          pillBg: goldText,
          pillText: Color(0xFFF7E3BF),
          gradient: goldGradient,
        );
    }
  }

  /// The green "applied" bar.
  static OfferPalette applied(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark
        ? const OfferPalette(
          background: Color(0xFF123D29),
          text: Color(0xFFA8E0C0),
          accent: Color(0xFF2E9E6A),
          pillBg: Color(0xFFA8E0C0),
          pillText: Color(0xFF123D29),
        )
        : const OfferPalette(
          background: appliedBg,
          text: appliedText,
          accent: appliedText,
          pillBg: appliedText,
          pillText: appliedBg,
        );
  }
}
