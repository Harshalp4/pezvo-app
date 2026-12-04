import '../constants/api_constants.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ApiEnvironment {
  local('Local', 'http://localhost:5181'),
  render('Configured API', ApiConstants.baseUrl);

  final String label;
  final String url;
  const ApiEnvironment(this.label, this.url);
}

class EnvConfigNotifier extends StateNotifier<ApiEnvironment> {
  static const _key = 'api_environment';

  // Production default: real customers (incl. TestFlight) must hit the hosted
  // API. Only fall back to local if a developer explicitly toggled it.
  EnvConfigNotifier() : super(ApiEnvironment.render) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == 'local') {
      state = ApiEnvironment.local;
    } else {
      state = ApiEnvironment.render;
    }
  }

  Future<void> toggle() async {
    final next =
        state == ApiEnvironment.local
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
