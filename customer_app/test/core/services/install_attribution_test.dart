import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/services/install_attribution.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('checkout omits unreported installations', () async {
    SharedPreferences.setMockInitialValues({'install_id_v1': 'pending'});
    expect(await InstallAttribution.reportedInstallationId(), isNull);
  });
  test('checkout includes successfully reported installation', () async {
    SharedPreferences.setMockInitialValues({
      'install_id_v1': 'known',
      'install_reported_v1': true,
    });
    expect(await InstallAttribution.reportedInstallationId(), 'known');
  });
  test('keeps only campaign labels from Play referrer', () {
    final result = Uri.splitQueryString(
      sanitizeCampaign(
        'utm_source=instagram&utm_medium=organic_social&email=private',
      ),
    );
    expect(result, {'utm_source': 'instagram', 'utm_medium': 'organic_social'});
  });
  test('rejects personal-data-like and oversized labels', () {
    expect(sanitizeCampaign('utm_source=a%40b.com&utm_term=9876543210'), '');
    expect(sanitizeCampaign('utm_source=${'a' * 121}'), '');
    expect(sanitizeCampaign('x' * 2001), '');
  });
  test('missing campaign stays unknown', () {
    expect(sanitizeCampaign(null), '');
    expect(sanitizeCampaign(''), '');
  });
}
