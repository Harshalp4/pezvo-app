import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which Pezvo API the app talks to. One place for every screen and service.
///
///  * Release builds (APK, AAB, App Store, web release) always use the live
///    API. A local address passed at build time is ignored, so a shipped app
///    can never point at a laptop.
///  * Debug builds (`flutter run`) use the local API on this machine, unless
///    the debug "API" switch is set to Live.
///  * `--dart-define=API_BASE_URL=...` replaces the local address, e.g. your
///    laptop's Wi-Fi IP when testing on a real phone (http://192.168.1.5:5181).
class ApiEnv {
  ApiEnv._();

  static const String liveUrl = 'https://api.pezvo.in';
  static const String _defined = String.fromEnvironment('API_BASE_URL');
  static const String _prefKey = 'api_environment';

  /// Android emulators reach the host machine at 10.0.2.2, not localhost.
  static String get localUrl {
    if (_defined.isNotEmpty && !_isLive(_defined)) return _defined;
    final androidEmulator =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return androidEmulator ? 'http://10.0.2.2:5181' : 'http://localhost:5181';
  }

  static bool _useLive = false;

  /// The switch exists only in debug/profile builds.
  static bool get canSwitch =>
      !kReleaseMode && !const bool.fromEnvironment('HIDE_API_SWITCH');

  static bool get isLive => kReleaseMode || _useLive;

  static String get baseUrl {
    if (kReleaseMode) {
      // Honour a build-time live/staging URL, never a local one.
      return _defined.isNotEmpty && !_isLocal(_defined) ? _defined : liveUrl;
    }
    if (_useLive) {
      return _defined.isNotEmpty && _isLive(_defined) ? _defined : liveUrl;
    }
    return localUrl;
  }

  static String get label => isLive ? 'Live' : 'Local';

  /// Read the saved debug choice. Call once at startup, before any API call.
  static Future<void> load() async {
    if (kReleaseMode) return;
    // A build that was given a live URL (e.g. config/pezvo.prod.json) starts on Live.
    _useLive = _defined.isNotEmpty && _isLive(_defined);
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_prefKey);
      if (saved == 'live' || saved == 'render') _useLive = true;
      if (saved == 'local') _useLive = false;
    } catch (_) {}
  }

  /// Debug only: flip between Local and Live and remember it.
  static Future<void> setLive(bool live) async {
    if (kReleaseMode) return;
    _useLive = live;
    try {
      await (await SharedPreferences.getInstance()).setString(
        _prefKey,
        live ? 'live' : 'local',
      );
    } catch (_) {}
  }

  static bool _isLocal(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host.startsWith('192.168.') ||
        host.startsWith('10.') ||
        host.endsWith('.local');
  }

  static bool _isLive(String url) => !_isLocal(url);
}
