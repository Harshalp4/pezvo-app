import 'package:flutter/material.dart';
import '../../../../core/widgets/pezvo_extras.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/widgets/service_promise.dart';
import '../../../ai_booking/presentation/providers/ai_booking_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../ai_booking/presentation/widgets/ai_chat_panel.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../../orders/presentation/widgets/saved_booking_widgets.dart';
import '../providers/home_provider.dart';
import '../providers/care_preferences_provider.dart';
import '../widgets/pezvo_home_view.dart';
import '../widgets/care_preferences_sheet.dart';
import '../widgets/home_quick_book.dart';
import '../widgets/home_care_selector.dart';
import '../widgets/home_engagement.dart';
import '../../../rewards/presentation/widgets/free_order_card.dart';
import '../../../rewards/data/engagement.dart';
import '../widgets/promo_carousel.dart';
import '../../../offers/presentation/widgets/corner_sash.dart';
import '../../../offers/presentation/widgets/offer_side_tab.dart';
import '../../../offers/presentation/widgets/offer_ticket.dart';
import '../../../offers/presentation/providers/offer_ribbons_provider.dart';
import '../../../rewards/presentation/providers/rewards_provider.dart';
import '../widgets/rewards_ribbon.dart';
import '../widgets/welcome_popup_gate.dart';
import '../widgets/price_ticker.dart';
import '../../../auth/presentation/widgets/heard_from_picker.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    // No active-order card on home: orders are tracked from the Orders tab
    // and the order tracker, so home stays focused on booking.
    final draft = ref.watch(createOrderFlowProvider);
    final care = ref.watch(carePreferencesProvider);
    final name = (user?.name ?? '').trim().split(' ').first;
    // Home adapts to the customer's moment (new, order in progress, just
    // delivered, regular, lapsed). Until it's known, nothing extra shows.
    final moment = ref.watch(homeMomentProvider).valueOrNull;
    final isNew = moment == HomeMoment.newCustomer;
    final home = PezvoHomeView(
      name: name,
      greeting: homeGreeting(moment, name),
      showIntro: isNew,
      showCare: isNew,
      // Orders are tracked from the Orders tab; home only surfaces the
      // delivered-order scratch card.
      topCard:
          (ref.watch(scratchCardsProvider).valueOrNull ?? const []).any(
                (c) => !c.isRevealed,
              )
              ? const DeliveredScratchCard()
              : null,
      // Regulars: engagement tiles plus the stamp card (every 6th order free).
      engagement:
          moment == null || isNew
              ? null
              : const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EngagementTiles(),
                  SizedBox(height: 12),
                  FreeOrderCard(margin: EdgeInsets.zero),
                ],
              ),
      // Only counted items are a draft worth resuming; Book starts fresh and
      // drops services picked without counts.
      hasDraft: draft.totalItemCount > 0,
      draftItems: draft.totalItemCount,
      careCount: care.valueOrNull?.length ?? 0,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Offer ribbon / ticket at the very top (nothing when no offer).
          const OfferHomeTop(margin: EdgeInsets.only(bottom: 12)),
          HomeAddressHeader(
            onAddress: () => context.push('/profile/addresses'),
            onSupport: () => context.push('/profile/support'),
          ),
          // A booking started (e.g. as a guest) and not confirmed yet.
          const ContinueBookingCard(margin: EdgeInsets.only(top: 12)),
          // Once, for customers never asked "How did you hear about Pezvo?"
          // (nothing shows otherwise). Also reports install-link signals.
          if (user != null)
            const HeardFromHomeCard(margin: EdgeInsets.only(top: 12)),
        ],
      ),
      // One booking card: for regulars it becomes the gold "Same as last
      // time?" card with the time chips inside it.
      bookingCard: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OfferBookCardSash(
            child: QuickBookCard(
              onMoreTimes: () => context.push('/order/slots'),
              // Book goes straight to the summary; what they're sending is an
              // optional row there. Leftover uncounted services from an earlier
              // visit are dropped so the booking starts clean.
              onContinue: (hasAddress) {
                ref
                    .read(createOrderFlowProvider.notifier)
                    .clearUncountedServices();
                context.push(hasAddress ? '/order/summary' : '/order/address');
              },
            ),
          ),
          // Rolling prices in the coupon hint's place, still on the first
          // screen. Tap opens the price finder; it never pops up.
          const PriceTicker(slot: 'booking', margin: EdgeInsets.only(top: 10)),
        ],
      ),
      serviceTiles: Column(
        children: [
          // Care level choice (only when a service has care levels); it
          // carries into the service page and a booking without items.
          const HomeCareSelector(margin: EdgeInsets.only(bottom: 12)),
          HomeServiceTiles(onTap: (id) => context.push('/home/services/$id')),
          // Slim rolling prices; tap opens the price finder (never pops up).
          const PriceTicker(
            slot: 'services',
            margin: EdgeInsets.only(top: 10),
          ),
          const SizedBox(height: 10),
          // Turnaround and free pickup, shown up front on home.
          Builder(
            builder: (context) {
              final config = ref.watch(appConfigProvider);
              final hrs = config.deliveryHoursStandard;
              return ServicePromiseStrip(
                readyIn:
                    hrs % 24 == 0 && hrs > 48
                        ? '${hrs ~/ 24} days'
                        : '$hrs hrs',
                expressHours: config.deliveryHoursExpress,
              );
            },
          ),
          Align(
            child: TextButton(
              onPressed: () => context.go('/home/services'),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: const Text(
                'See all prices →',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      offers: const Column(children: [FestiveBanner(), PromoCarousel()]),
      onBook: () => context.push('/order/slots'),
      onServices: () => context.go('/home/services'),
      onOrders: () => context.go('/home/orders'),
      onAddress: () => context.push('/profile/addresses'),
      onSupport: () => context.push('/profile/support'),
      // Saved bag: straight to the Order Summary with the saved items, the
      // time chosen earlier (or the next free one) and the default address,
      // instead of the old cart → time picker steps.
      onCart: () => bookWith(context, ref),
      onCare: () => showCarePreferencesSheet(context, ref),
      onAssistant:
          ref.watch(aiEnabledProvider).valueOrNull == true
              ? () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder:
                      (_) => const FractionallySizedBox(
                        heightFactor: .92,
                        child: AiChatPanel(inSheet: true),
                      ),
                );
              }
              : null,
      onRefresh: () async {
        ref.invalidate(activeOrderProvider);
        ref.invalidate(nextSlotsProvider);
        ref.invalidate(homeAddressesProvider);
        ref.invalidate(couponsProvider);
        ref.invalidate(bookAgainProvider);
        ref.invalidate(homeMomentProvider);
        ref.invalidate(scratchCardsProvider);
        ref.invalidate(spinStatusProvider);
        refreshEngagement(ref);
        ref.invalidate(bannersProvider);
        try {
          await ref.read(activeOrderProvider.future);
        } catch (_) {
          /* Inline retry state. */
        }
        ref.invalidate(offerRibbonsProvider);
      },
    );
    // Side "OFFERS" tab on the right edge (nothing when no side-tab offer).
    // Rewards ribbon fixed at the bottom, above the tab bar.
    return WelcomePopupGate(
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                home,
                const Positioned(right: 0, top: 180, child: OfferSideTab()),
              ],
            ),
          ),
          const HomeRewardsRibbon(),
        ],
      ),
    );
  }
}
