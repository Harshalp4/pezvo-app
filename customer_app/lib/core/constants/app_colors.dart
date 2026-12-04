import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const Color aqua = Color(0xFF29B6C4);

  // ── Primary Brand (Deep Teal — trust, eco-friendly, premium) ──────────
  static const Color primary = Color(0xFF044F60); // Deep Teal
  static const Color primaryDark = Color(0xFF033945); // Deep Forest
  static const Color primaryLight = Color(0xFF087083); // Light Forest

  // ── Brand Blue (matched to the Bubbles droplet so primary CTA buttons and
  //    the AI assistant share one blue; green stays the app accent) ──────────
  static const Color brandBlue = Color(0xFF044F60); // Pezvo deep teal
  static const Color brandBlueDark = Color(
    0xFF033945,
  ); // droplet deep edge (gradient end)

  // ── Accent (Champagne Ink — dopamine, action, conversion) ───────────────────
  static const Color accent = Color(0xFF896026); // Champagne Ink
  static const Color accentLight = Color(0xFFF5EBDC); // Coral tint

  // ── Surfaces (Warm white — inviting, reduces eye strain) ─────────────────
  static const Color background = Color(0xFFF7F5EF); // Warm Ivory
  static const Color surface = Color(0xFFFFFFFF); // White
  static const Color surfaceLight = Color(0xFFEDF3F2); // Warm Gray

  // ── Semantic ──────────────────────────────────────────────────────────────
  static const Color green = Color(0xFF087C62); // Emerald 500 (success)
  static const Color amber = Color(0xFF896026); // Amber 500 (achievement)
  static const Color gold = Color(0xFFD4A35B); // Warm Gold (premium accent)
  static const Color goldInk = Color(0xFF30200B); // Dark ink for text on gold
  static const Color red = Color(0xFFC23939); // Red 500 (urgency)
  static const Color purple = Color(0xFF8B5CF6); // Violet 500 (rewards)
  static const Color purpleLight = Color(0xFFA78BFA); // Violet 400

  // ── Text ──────────────────────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFF16363C); // Near Black
  static const Color textSecondary = Color(0xFF50686C); // Medium Gray
  static const Color textHint = Color(0xFF617579); // Light Gray

  // ── Borders / Dividers ────────────────────────────────────────────────────
  static const Color border = Color(0xFFD8E3E1); // Warm Border
  static const Color divider = Color(0xFFEDF3F2); // Warm Divider
  static const Color cardBorder = Color(0xFFD8E3E1); // Warm Border

  // ── Navigation ────────────────────────────────────────────────────────────
  static const Color bottomNavBg = Color(0xFFFFFFFF); // White
}
