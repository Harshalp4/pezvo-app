import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';

void main() {
  test('an unconfigured copy has no production endpoint or OAuth client', () {
    expect(ApiConstants.baseUrl, isEmpty);
    expect(ApiConstants.googleServerClientId, isEmpty);
  });
}
