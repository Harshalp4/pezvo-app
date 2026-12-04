import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';

enum ApiEnvironment {
  // Local = the .NET API running on the dev machine. The iOS simulator shares
  // the host network, so localhost reaches it. Port 5181 matches Pezvo.API's
  // launchSettings (http://0.0.0.0:5181). Previously `local` returned
  // ApiConstants.baseUrl, which defaults to the Render cloud URL — so "Local"
  // silently pointed at production unless the build passed --dart-define.
  local('Local', 'http://localhost:5181'),
  render('Render', 'https://api.pezvo.com');

  final String label;
  final String envUrl;
  const ApiEnvironment(this.label, this.envUrl);

  // A build-time --dart-define=API_BASE_URL always wins (e.g. to point at a LAN
  // IP for a physical device); otherwise use the per-environment URL.
  String get url => const bool.hasEnvironment('API_BASE_URL')
      ? ApiConstants.baseUrl
      : envUrl;
}

class EnvConfigNotifier extends StateNotifier<ApiEnvironment> {
  static const _key = 'api_environment';

  // Production default: real devices / APK builds must hit the hosted API.
  // Defaulting to local pointed the app at http://localhost:5181, which is
  // unreachable on a phone and surfaced as a "no internet connection" error.
  // Only an explicit local toggle (or a build-time --dart-define) uses localhost.
  EnvConfigNotifier() : super(ApiEnvironment.render) {
    _load();
  }

  Future<void> _load() async {
    // Release builds always use the hosted Render backend — never honour a
    // persisted "local" override (the toggle UI is debug-only). This guarantees
    // a shipped app can't accidentally point at http://localhost.
    if (!kDebugMode) {
      state = ApiEnvironment.render;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == 'local') {
      state = ApiEnvironment.local;
    } else {
      state = ApiEnvironment.render;
    }
  }

  Future<void> toggle() async {
    final next = state == ApiEnvironment.local
        ? ApiEnvironment.render
        : ApiEnvironment.local;
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, next.name);
  }
}

final envConfigProvider =
    StateNotifierProvider<EnvConfigNotifier, ApiEnvironment>(
      (ref) => EnvConfigNotifier(),
    );
