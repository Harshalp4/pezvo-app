import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The ops app is light-only: every screen is designed for the light
/// wireframe palette (PezvoTokens), and a half-themed dark mode left
/// white cards and invisible text on dark backgrounds. Kept as a provider so
/// existing `ref.watch(themeModeProvider)` call sites stay unchanged.
final themeModeProvider = StateNotifierProvider<ThemeModeController, ThemeMode>(
  (ref) => ThemeModeController(),
);

class ThemeModeController extends StateNotifier<ThemeMode> {
  ThemeModeController() : super(ThemeMode.light);
}
