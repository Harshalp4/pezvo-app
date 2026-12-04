import 'package:flutter/widgets.dart';

/// Shared [GlobalKey]s for the first-time coach-mark tour.
///
/// Each key is attached to exactly one `Showcase` target across the home
/// screen. They live here (not inline) so the trigger that starts the tour and
/// the widgets being highlighted agree on the same identities, even though they
/// live in different files.
class TourKeys {
  TourKeys._();

  /// The location / address selector in the home app bar.
  static final GlobalKey location = GlobalKey(debugLabel: 'tour_location');

  /// The primary "Book a Pickup" call-to-action.
  static final GlobalKey bookPickup = GlobalKey(debugLabel: 'tour_book_pickup');

  /// The Pezvo-coins badge in the home app bar (rewards entry point).
  static final GlobalKey coins = GlobalKey(debugLabel: 'tour_coins');
}
