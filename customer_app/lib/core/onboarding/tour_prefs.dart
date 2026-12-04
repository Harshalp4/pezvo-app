import 'package:shared_preferences/shared_preferences.dart';

/// Persists which one-time coach-mark tours the user has already seen, so each
/// walkthrough fires exactly once. Backed by [SharedPreferences].
class TourPrefs {
  TourPrefs._();

  static const _homeKey = 'seen_home_tour';

  /// Whether the first-time home tour has already been shown.
  static Future<bool> seenHomeTour() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_homeKey) ?? false;
  }

  /// Mark the home tour as seen. Called as soon as the tour starts, so a crash
  /// or kill mid-tour never causes it to replay on the next launch.
  static Future<void> markHomeTourSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_homeKey, true);
  }

  /// Clears the seen-flag so the user can replay the tour (Profile → Help).
  static Future<void> resetHomeTour() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_homeKey);
  }
}
