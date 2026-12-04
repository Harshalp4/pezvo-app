import 'package:flutter/material.dart';

class AppColors {
  /// Set by the top-level widget based on platform brightness.
  static Brightness _brightness = Brightness.light;

  static void setBrightness(Brightness b) => _brightness = b;
  static bool get isDark => _brightness == Brightness.dark;

  // ── Surfaces ───────────────────────────────────────────────────────────────
  static Color get background =>
      isDark ? const Color(0xFF021E25) : const Color(0xFFF7F5EF);
  static Color get surface => isDark ? const Color(0xFF08303A) : Colors.white;
  static Color get surfaceLight =>
      isDark ? const Color(0xFF0C3A45) : const Color(0xFFEDF3F2);

  // ── Accent colors ──────────────────────────────────────────────────────────
  static const primary = Color(0xFF044F60);
  static const primaryDark = Color(0xFF033945);
  static const green = Color(0xFF059669); // Emerald 600
  static const amber = Color(0xFFD97706); // Amber 600
  static const red = Color(0xFFDC2626); // Red 600
  static const purple = Color(0xFF7C3AED); // Violet 600

  // ── Text ────────────────────────────────────────────────────────────────────
  static Color get textPrimary =>
      isDark ? Colors.white : const Color(0xFF16363C);
  static Color get textSecondary =>
      isDark ? const Color(0xFFA9C2C6) : const Color(0xFF50686C);
  static Color get textHint =>
      isDark ? const Color(0xFF7F9EA3) : const Color(0xFF8A9C9F);

  // ── Borders / Dividers ─────────────────────────────────────────────────────
  static Color get border =>
      isDark ? const Color(0xFF1E4A54) : const Color(0xFFD8E3E1);

  // ── Role accents ───────────────────────────────────────────────────────────
  static const riderAccent = Color(0xFF0E7C8A);
  static const facilityAccent = Color(0xFF059669);
}
