import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';

// Customer-facing reward wording. Every reward is Pezvo Cash in rupees and
// every amount comes from admin → Settings → Rewards (₹) via /api/config.

/// "Win up to ₹2 a play (₹5 a day). It goes to your Pezvo Cash."
String gameWinText(AppConfigState c) {
  final play = c.gameMaxRupeesPerPlay;
  final day = c.gameMaxRupeesPerDay;
  if (play <= 0) return 'Play for fun!';
  final daily = day > 0 ? ' (₹$day a day)' : '';
  return 'Win up to ₹$play a play$daily. It goes to your Pezvo Cash.';
}

/// Same as [gameWinText], for game screens.
String winTextFor(WidgetRef ref) => gameWinText(ref.watch(appConfigProvider));
