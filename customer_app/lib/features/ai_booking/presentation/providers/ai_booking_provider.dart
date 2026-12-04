import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../profile/data/profile_repository.dart';
import '../../data/ai_booking_service.dart';

/// The assistant's display name — greets by this and titles the chat. One place
/// to rebrand it everywhere.
const String kAiAssistantName = 'Bubbles';

/// The AI service wired to the authenticated Dio client.
final aiBookingServiceProvider = Provider<AiBookingService>((ref) {
  return AiBookingService(dio: ref.watch(dioProvider));
});

/// Whether the "Book with AI" entry should be shown on home. Cached for the
/// session; refreshes on app restart. Defaults to hidden until confirmed on.
final aiEnabledProvider = FutureProvider<bool>((ref) async {
  return ref.watch(aiBookingServiceProvider).isEnabled();
});

/// Whether the customer is inside a serviceable area. Checked once at startup:
/// we look at the user's saved addresses and, if they have any, keep the AI
/// assistant only when at least one address is in an active service zone. No
/// point spending AI on a booking we can't fulfil, and it keeps out-of-area
/// bots from reaching the model.
///
/// Fails OPEN in every uncertain case — no addresses yet (new user), an
/// unreadable pincode, or any network error → serviceable=true — so a real
/// customer is never blocked over a transient hiccup. (Order creation still
/// geo-fences on the server as the hard backstop.)
final aiServiceableProvider = FutureProvider<bool>((ref) async {
  try {
    final repo = ref.watch(profileRepositoryProvider);
    final res = await repo.getAddresses();
    final addresses = res.data ?? const <AddressModel>[];
    final pincodes =
        addresses
            .map((a) => a.pincode.trim())
            .where((p) => p.length == 6)
            .toSet();
    if (pincodes.isEmpty) return true; // can't determine → allow
    for (final p in pincodes) {
      final check = await repo.checkPincodeServiceability(p);
      if (check.isServiceable) return true; // at least one serviceable address
    }
    return false; // has addresses, none serviceable → out of area
  } catch (_) {
    return true; // fail open
  }
});
