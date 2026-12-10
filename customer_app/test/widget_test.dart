import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/config/api_env.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';

void main() {
  test('debug builds use the local API, not production', () {
    expect(ApiEnv.isLive, isFalse);
    expect(
      ApiConstants.baseUrl,
      anyOf('http://localhost:5181', 'http://10.0.2.2:5181'),
    );
    expect(ApiConstants.googleServerClientId, isEmpty);
  });

  test('switching to Live in a debug build uses the deployed API', () async {
    await ApiEnv.setLive(true);
    expect(ApiConstants.baseUrl, ApiEnv.liveUrl);
    await ApiEnv.setLive(false);
    expect(ApiConstants.baseUrl, isNot(ApiEnv.liveUrl));
  });
}
