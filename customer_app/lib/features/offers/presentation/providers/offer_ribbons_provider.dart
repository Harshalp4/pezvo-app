import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/network/dio_client.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/offer_ribbons_repository.dart';
import '../../domain/offer_ribbon.dart';

final offerRibbonsRepositoryProvider = Provider<OfferRibbonsRepository>(
  (ref) => OfferRibbonsRepository(ref.watch(dioProvider)),
);

/// All live ribbons. Refetched when the account changes and when the app
/// comes back to the foreground (at most once a minute).
final offerRibbonsProvider = FutureProvider<OfferRibbonFeed>((ref) async {
  // Account change → new audience → refetch.
  ref.watch(authProvider.select((s) => s.user?.id));
  final fetchedAt = DateTime.now();
  final listener = AppLifecycleListener(
    onResume: () {
      if (DateTime.now().difference(fetchedAt) > const Duration(minutes: 1)) {
        ref.invalidateSelf();
      }
    },
  );
  ref.onDispose(listener.dispose);
  return ref.watch(offerRibbonsRepositoryProvider).fetch();
});

/// The feed once loaded; empty while loading or on error.
final offerFeedProvider = Provider<OfferRibbonFeed>(
  (ref) => ref.watch(offerRibbonsProvider).valueOrNull ?? OfferRibbonFeed.empty,
);

String _today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Hide keys (`OfferRibbon.hideKey`) hidden for the current local day.
class HiddenOfferRibbons extends StateNotifier<Set<String>> {
  HiddenOfferRibbons() : super(const {}) {
    _load();
  }

  static const _prefix = 'offer_ribbon_hidden_';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = _today();
      final hidden = <String>{};
      for (final k in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        if (prefs.getString(k) == today) {
          hidden.add(k);
        } else {
          await prefs.remove(k); // stale: an earlier day
        }
      }
      if (mounted && hidden.isNotEmpty) state = {...state, ...hidden};
    } catch (_) {}
  }

  /// Hides the ribbon until the next local day (or until its version changes).
  Future<void> hide(OfferRibbon ribbon) async {
    state = {...state, ribbon.hideKey};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(ribbon.hideKey, _today());
    } catch (_) {}
  }
}

final hiddenOfferRibbonsProvider =
    StateNotifierProvider<HiddenOfferRibbons, Set<String>>(
      (ref) => HiddenOfferRibbons(),
    );

bool _live(OfferRibbon r, DateTime now) =>
    r.endsAt == null || r.endsAt!.isAfter(now);

/// Ribbons for one screen token, live and not hidden today.
final offerRibbonsForScreenProvider =
    Provider.family<List<OfferRibbon>, String>((ref, screen) {
      final feed = ref.watch(offerFeedProvider);
      final hidden = ref.watch(hiddenOfferRibbonsProvider);
      final now = feed.now();
      return feed.items
          .where(
            (r) =>
                r.screens.contains(screen) &&
                !hidden.contains(r.hideKey) &&
                _live(r, now),
          )
          .toList();
    });

/// Ribbons listed in the Home side "OFFERS" tab.
final offerSideTabRibbonsProvider = Provider<List<OfferRibbon>>((ref) {
  final feed = ref.watch(offerFeedProvider);
  final now = feed.now();
  return feed.items.where((r) => r.showSideTab && _live(r, now)).toList();
});

/// First ribbon whose sash goes on this service's card, if any.
final offerSashForServiceProvider = Provider.family<OfferRibbon?, String>((
  ref,
  serviceId,
) {
  final feed = ref.watch(offerFeedProvider);
  final now = feed.now();
  for (final r in feed.items) {
    if (_live(r, now) && r.sashOnService(serviceId)) return r;
  }
  return null;
});

/// First ribbon with a sash on the Home book card.
final offerBookCardSashProvider = Provider<OfferRibbon?>((ref) {
  final feed = ref.watch(offerFeedProvider);
  final now = feed.now();
  for (final r in feed.items) {
    if (_live(r, now) && r.hasSash && r.cornerOnBookCard) return r;
  }
  return null;
});

/// First ribbon with a sash on the coins / wallet card.
final offerRewardsCardSashProvider = Provider<OfferRibbon?>((ref) {
  final feed = ref.watch(offerFeedProvider);
  final now = feed.now();
  for (final r in feed.items) {
    if (_live(r, now) && r.hasSash && r.cornerOnRewardsCard) return r;
  }
  return null;
});
