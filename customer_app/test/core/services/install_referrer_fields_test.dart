import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/services/install_attribution.dart';

void main() {
  test('reads utm fields from a Pezvo tracked link referrer', () {
    final f = parseInstallReferrer(
      'utm_source=pezvo_go&utm_campaign=meta-diwali&utm_medium=meta',
    );
    expect(f.source, 'pezvo_go');
    expect(f.campaign, 'meta-diwali');
    expect(f.medium, 'meta');
    expect(f.isTrackedLink, isTrue);
  });

  test('organic Play installs are kept but are not a tracked link', () {
    final f = parseInstallReferrer('utm_source=google-play&utm_medium=organic');
    expect(f.source, 'google-play');
    expect(f.campaign, isNull);
    expect(f.isTrackedLink, isFalse);
  });

  test('drops personal-data-like values and handles empty referrers', () {
    expect(parseInstallReferrer('utm_campaign=9876543210').isEmpty, isTrue);
    expect(parseInstallReferrer(null).isEmpty, isTrue);
    expect(parseInstallReferrer('').isEmpty, isTrue);
  });

  test('Refer & Earn links still give the friend code', () {
    expect(
      referralCodeFromCampaign(
        'utm_source=referral&utm_medium=share&utm_content=TE8U87YG',
      ),
      'TE8U87YG',
    );
    expect(parseInstallReferrer('utm_source=referral').isTrackedLink, isFalse);
  });

  test('attribution body per platform', () {
    final android =
        installAttributionBody(
          platform: 'android',
          rawReferrer: 'utm_source=pezvo_go&utm_campaign=poster-kalyan',
        )!;
    expect(android['platform'], 'android');
    expect(android['utmCampaign'], 'poster-kalyan');
    expect(android['utmSource'], 'pezvo_go');
    expect(android['installReferrer'], startsWith('utm_source=pezvo_go'));

    final long =
        installAttributionBody(platform: 'android', rawReferrer: 'x' * 900)!;
    expect((long['installReferrer'] as String).length, 500);

    expect(installAttributionBody(platform: 'ios'), {'platform': 'ios'});
    expect(installAttributionBody(platform: ''), isNull);
  });
}
