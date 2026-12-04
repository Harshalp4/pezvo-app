import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Theme-aware color palette. Only the *surface-and-text* family flips on
/// dark mode — brand colors (primary/accent/red/amber/purple/green) stay
/// constant so the brand identity reads the same in both modes.
///
/// Access via `context.colors.background` etc. Existing direct references
/// to `AppColors.brand` constants keep working for brand colors that don't
/// need to change.
@immutable
class AppColorScheme {
  // Brand colors — same value in both modes, just re-exposed here so the
  // call sites can use `context.colors.X` consistently.
  final Color primary;
  final Color primaryDark;
  final Color primaryLight;
  final Color accent;
  final Color accentLight;
  final Color green;
  final Color amber;
  final Color red;
  final Color purple;
  final Color purpleLight;

  /// Brand blue used for TEXT/accents (logo blue). Theme-aware: the deep logo
  /// navy on light backgrounds, a lighter, high-contrast blue on dark ones so
  /// links/labels/branding stay readable. (For blue *fills* with white text,
  /// AppColors.brandBlue is fine on both themes.)
  final Color brandBlue;

  // Surface family — these are what flip on theme.
  final Color background;
  final Color surface;
  final Color surfaceLight;

  // Text — flip from near-black on light to near-white on dark.
  final Color textPrimary;
  final Color textSecondary;
  final Color textHint;

  // Lines + borders.
  final Color border;
  final Color divider;
  final Color cardBorder;
  final Color outlineVariant;

  const AppColorScheme({
    required this.primary,
    required this.primaryDark,
    required this.primaryLight,
    required this.accent,
    required this.accentLight,
    required this.green,
    required this.amber,
    required this.red,
    required this.purple,
    required this.purpleLight,
    required this.brandBlue,
    required this.background,
    required this.surface,
    required this.surfaceLight,
    required this.textPrimary,
    required this.textSecondary,
    required this.textHint,
    required this.border,
    required this.divider,
    required this.cardBorder,
    required this.outlineVariant,
  });

  static const AppColorScheme light = AppColorScheme(
    primary: AppColors.primary,
    primaryDark: AppColors.primaryDark,
    primaryLight: AppColors.primaryLight,
    accent: AppColors.accent,
    accentLight: AppColors.accentLight,
    green: AppColors.green,
    amber: AppColors.amber,
    red: AppColors.red,
    purple: AppColors.purple,
    purpleLight: AppColors.purpleLight,
    brandBlue: AppColors.brandBlue, // deep logo blue reads well on light
    background: Color(0xFFF7F5EF),
    surface: Color(0xFFFFFFFF),
    surfaceLight: Color(0xFFEDF3F2),
    textPrimary: Color(0xFF16363C),
    textSecondary: Color(0xFF50686C),
    textHint: Color(0xFF617579),
    border: Color(0xFFD8E3E1),
    divider: Color(0xFFEDF3F2),
    cardBorder: Color(0xFFD8E3E1),
    outlineVariant: Color(0xFFD8E3E1),
  );

  static const AppColorScheme dark = AppColorScheme(
    // Brand greens shift to lighter shades on dark — the brand teals
    // (#1B4D3E / #2D7A5F) used in light mode have <3:1 contrast against
    // the dark surface and are unreadable. The lighter shades keep the
    // brand identity but get readable contrast.
    primary: Color(0xFF73D8DF),
    primaryDark: Color(0xFF51C4D0),
    primaryLight: Color(0xFFA8EBEE),
    accent: AppColors.accent,
    accentLight: AppColors.accentLight,
    green: AppColors.green,
    amber: AppColors.amber,
    red: AppColors.red,
    purple: AppColors.purple,
    purpleLight: AppColors.purpleLight,
    brandBlue: Color(
      0xFF73D8DF,
    ), // droplet's bright highlight blue — matches Bubbles, stays readable on dark
    background: Color(0xFF081E24),
    surface: Color(0xFF102D34),
    surfaceLight: Color(0xFF193B43),
    textPrimary: Color(0xFFF7F5EF),
    // textSecondary and textHint brightened so labels (section headers,
    // hints, captions) stay legible on dark surfaces. Previous values had
    // ~3:1 contrast which fails WCAG AA.
    textSecondary: Color(0xFFB4CDCF),
    textHint: Color(0xFFA7BEC1),
    border: Color(0xFF36545C),
    divider: Color(0xFF36545C),
    cardBorder: Color(0xFF36545C),
    outlineVariant: Color(0xFF36545C),
  );
}

extension AppColorSchemeContext on BuildContext {
  AppColorScheme get colors {
    return Theme.of(this).brightness == Brightness.dark
        ? AppColorScheme.dark
        : AppColorScheme.light;
  }
}
