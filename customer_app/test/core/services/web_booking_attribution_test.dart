import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/services/install_attribution.dart';

void main() {
  const tag =
      'utm_source=google&utm_medium=business_profile&utm_campaign=palava-2027-01-02';
  const url = 'https://app.pezvo.in/?$tag';
  test(
    'only validated tags reach checkout after server confirmation',
    () async {
      final session = WebBookingAttribution(
        Uri.parse('$url&email=private&phone=1234567890'),
      );
      String? first;
      await session.register((p) async {
        first = p['installationId'];
        throw Exception();
      });
      expect(session.reportedId, isNull);
      await session.register((p) async {
        expect(p, {'installationId': first, 'utm': tag});
      });
      expect(session.reportedId, isNotNull);
      expect(session.reportedId, first);
      var repeated = false;
      await session.register((p) async {
        repeated = true;
      });
      expect(repeated, isFalse);
      expect(WebBookingAttribution(Uri.parse(url)).reportedId, isNull);
    },
  );
  test(
    'ignore anonymous, malformed, ambiguous and off-domain visits',
    () async {
      for (final raw in [
        'https://app.pezvo.in/',
        url.replaceAll('app.', 'other.'),
        url.replaceAll('01-02', '02-31'),
        url.replaceAll('google', 'user'),
        url.replaceAll('business_profile', 'email'),
        '$url&utm_source=google',
      ]) {
        final session = WebBookingAttribution(Uri.parse(raw));
        var sent = false;
        await session.register((_) async {
          sent = true;
        });
        expect(sent, isFalse);
      }
    },
  );
}
