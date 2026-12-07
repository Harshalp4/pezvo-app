import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_env.dart';

export 'api_env.dart';

/// Local = the API running on this machine (debug builds only).
/// Live  = https://api.pezvo.in (always used by release builds).
enum ApiEnvironment {
  local('Local'),
  live('Live');

  final String label;
  const ApiEnvironment(this.label);

  String get url => ApiEnv.baseUrl;
}

class EnvConfigNotifier extends StateNotifier<ApiEnvironment> {
  EnvConfigNotifier()
    : super(ApiEnv.isLive ? ApiEnvironment.live : ApiEnvironment.local);

  /// Debug builds only; release builds always stay on Live.
  Future<void> toggle() async {
    if (!ApiEnv.canSwitch) return;
    await ApiEnv.setLive(!ApiEnv.isLive);
    state = ApiEnv.isLive ? ApiEnvironment.live : ApiEnvironment.local;
  }
}

final envConfigProvider =
    StateNotifierProvider<EnvConfigNotifier, ApiEnvironment>(
      (ref) => EnvConfigNotifier(),
    );
