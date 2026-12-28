import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/onboarding_screen.dart';
import '../../features/auth/presentation/screens/phone_auth_screen.dart';
import '../../features/auth/presentation/screens/email_auth_screen.dart';
import '../../features/auth/presentation/screens/otp_screen.dart';
import '../../features/auth/presentation/screens/profile_setup_screen.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import 'pending_checkout.dart';
import '../../features/orders/presentation/screens/order_history_screen.dart';
import '../../features/orders/presentation/screens/service_selection_screen.dart';
import '../../features/orders/presentation/screens/garment_count_screen.dart';
import '../../features/orders/presentation/screens/pickup_slot_screen.dart';
import '../../features/orders/presentation/screens/address_screen.dart';
import '../../features/orders/presentation/screens/order_summary_screen.dart';
import '../../features/orders/presentation/screens/order_confirmed_screen.dart';
import '../../features/orders/presentation/screens/treatment_selection_screen.dart';
import '../../features/orders/presentation/screens/item_type_selection_screen.dart';
import '../../features/orders/presentation/screens/treatment_summary_screen.dart';
import '../../features/orders/presentation/screens/order_tracker_screen.dart';
import '../../features/orders/presentation/screens/add_items_screen.dart';
import '../../features/orders/presentation/screens/order_detail_screen.dart';
import '../../features/orders/presentation/screens/photo_viewer_screen.dart';
import '../../features/orders/presentation/screens/cart_screen.dart';
import '../../features/savings/presentation/screens/savings_screen.dart';
import '../../features/referral/presentation/screens/refer_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../features/profile/presentation/screens/saved_addresses_screen.dart';
import '../../features/profile/presentation/screens/add_address_screen.dart';
import '../../features/profile/presentation/screens/notifications_screen.dart';
import '../../features/profile/presentation/screens/student_verify_screen.dart';
import '../../features/profile/presentation/screens/help_support_screen.dart';
import '../../features/profile/presentation/screens/about_screen.dart';
import '../../features/rewards/presentation/screens/rewards_hub_screen.dart';
import '../services/realtime_order_sync.dart';
import 'main_shell.dart';
import '../../features/rewards/presentation/screens/wallet_screen.dart';
import '../../features/rewards/presentation/screens/passport_screen.dart';
import '../../features/rewards/presentation/screens/offers_screen.dart';
import '../../features/services/presentation/screens/services_catalog_screen.dart';

// ── Router provider ────────────────────────────────────────────────────────────

final appRouterProvider = Provider<GoRouter>((ref) {
  // Re-evaluate the redirect whenever the auth state changes (login, logout,
  // profile completed) so guards below stay in sync without a manual go().
  final authRefresh = ValueNotifier<int>(0);
  ref.listen<AuthState>(authProvider, (_, __) => authRefresh.value++);
  ref.onDispose(authRefresh.dispose);

  return GoRouter(
    initialLocation: const String.fromEnvironment(
      'START_ROUTE',
      defaultValue: '/splash',
    ),
    debugLogDiagnostics: false,
    refreshListenable: authRefresh,
    // An authenticated user with an incomplete profile (missing name/phone)
    // must ALWAYS land on /auth/setup — including after killing the app
    // mid-setup — and cannot back-navigate out of it into the main app.
    // Splash is exempt so it can run its own auth initialization first.
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loc = state.matchedLocation;
      // Guests can browse prices, add items and pick a time; login is asked
      // only when they move on to the address / confirm step.
      final public =
          loc == '/splash' ||
          loc == '/onboarding' ||
          loc == '/browse' ||
          loc.startsWith('/browse/') ||
          // The whole booking flow; login is asked on "Confirm pickup".
          loc == '/order/slots' ||
          loc == '/order/address' ||
          loc == '/order/summary' ||
          loc == '/profile/add-address' ||
          loc.startsWith('/auth/');
      if (!auth.isAuthenticated && !public) {
        if (loc.startsWith('/order/')) PendingCheckout.next = loc;
        return '/auth/email';
      }
      if (auth.isAuthenticated &&
          auth.needsProfileSetup &&
          loc != '/auth/setup' &&
          // The login screen briefly welcomes verified users, then sends
          // incomplete profiles to setup. Protected routes still require it.
          loc != '/auth/email' &&
          loc != '/splash') {
        return '/auth/setup';
      }
      return null;
    },
    routes: [
      // ── Splash ──
      GoRoute(
        path: '/splash',
        name: 'splash',
        pageBuilder:
            (ctx, state) => const NoTransitionPage(child: SplashScreen()),
      ),

      // ── Onboarding ──
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        pageBuilder:
            (ctx, state) => _fadeTransition(state, const OnboardingScreen()),
      ),

      // ── Auth ──
      // Email OTP is now the primary login flow. The phone route is kept
      // intact for backwards-compatibility but new users are routed here.
      GoRoute(
        path: '/auth/email',
        name: 'auth-email',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const EmailAuthScreen()),
      ),
      GoRoute(
        path: '/auth/phone',
        name: 'auth-phone',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const PhoneAuthScreen()),
      ),
      GoRoute(
        path: '/auth/otp',
        name: 'auth-otp',
        pageBuilder: (ctx, state) {
          final extra = state.extra;
          final phone =
              extra is Map<String, dynamic>
                  ? (extra['phone'] as String? ?? '')
                  : '';
          final verificationId =
              extra is Map<String, dynamic>
                  ? (extra['verificationId'] as String? ?? '')
                  : '';
          final resendToken =
              extra is Map<String, dynamic>
                  ? extra['resendToken'] as int?
                  : null;
          return _slideTransition(
            state,
            OtpScreen(
              phone: phone,
              verificationId: verificationId,
              resendToken: resendToken,
            ),
          );
        },
      ),
      GoRoute(
        path: '/auth/setup',
        name: 'auth-setup',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const ProfileSetupScreen()),
      ),

      // ── Guest browse (no login) — App Store Guideline 5.1.1(v) ──
      // Lets users view the (non-account) service menu without registering.
      GoRoute(
        path: '/browse',
        name: 'browse',
        pageBuilder:
            (ctx, state) => _slideTransition(
              state,
              const ServicesCatalogScreen(guest: true),
            ),
        routes: [
          GoRoute(
            path: ':id',
            pageBuilder:
                (ctx, state) => _slideTransition(
                  state,
                  ServiceDetailScreen(serviceId: state.pathParameters['id']!),
                ),
          ),
        ],
      ),

      // ── Main Shell with bottom nav (5 branches) ──
      StatefulShellRoute.indexedStack(
        builder: (ctx, state, navigationShell) {
          // RealtimeOrderSync keeps a single app-wide SignalR connection alive
          // while logged in, so order data auto-refreshes on home, the orders
          // list, detail AND the tracker — not just the tracker screen.
          return RealtimeOrderSync(
            child: MainShell(navigationShell: navigationShell),
          );
        },
        branches: [
          // Branch 0 — Home
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                pageBuilder:
                    (ctx, state) => const NoTransitionPage(child: HomeScreen()),
              ),
            ],
          ),

          // Branch 1 — Services
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home/services',
                name: 'services-tab',
                // Browse services and prices. Booking selection lives at
                // /order/services.
                pageBuilder:
                    (ctx, state) =>
                        const NoTransitionPage(child: ServicesCatalogScreen()),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: 'service-detail',
                    pageBuilder:
                        (ctx, state) => _slideTransition(
                          state,
                          ServiceDetailScreen(
                            serviceId: state.pathParameters['id'] ?? '',
                          ),
                        ),
                  ),
                ],
              ),
            ],
          ),

          // Branch 2 — Orders: tracking is a primary task.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home/orders',
                name: 'orders',
                pageBuilder:
                    (ctx, state) =>
                        const NoTransitionPage(child: OrderHistoryScreen()),
              ),
            ],
          ),

          // Branch 3 — Rewards: games, Pezvo Cash, scratch cards, free 6th order.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home/rewards',
                name: 'rewards-tab',
                pageBuilder:
                    (ctx, state) =>
                        const NoTransitionPage(child: RewardsHubScreen()),
              ),
            ],
          ),

          // Branch 4 — Profile
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home/profile',
                name: 'profile-tab',
                pageBuilder:
                    (ctx, state) =>
                        const NoTransitionPage(child: ProfileScreen()),
              ),
            ],
          ),
        ],
      ),

      // ── Order flow ──
      GoRoute(
        path: '/order/services',
        name: 'order-services',
        pageBuilder:
            (ctx, state) => _slideTransition(
              state,
              ServiceSelectionScreen(
                itemsOnly: state.uri.queryParameters['mode'] == 'items',
              ),
            ),
      ),
      GoRoute(
        path: '/order/treatment/:serviceId/types',
        name: 'order-treatment-types',
        pageBuilder: (ctx, state) {
          final serviceId = state.pathParameters['serviceId'] ?? '';
          return _slideTransition(
            state,
            ItemTypeSelectionScreen(serviceId: serviceId),
          );
        },
      ),
      GoRoute(
        path: '/order/treatment/:serviceId/pick',
        name: 'order-treatment-pick',
        pageBuilder: (ctx, state) {
          final serviceId = state.pathParameters['serviceId'] ?? '';
          return _slideTransition(
            state,
            TreatmentSelectionScreen(serviceId: serviceId),
          );
        },
      ),
      GoRoute(
        path: '/order/treatment/:serviceId/summary',
        name: 'order-treatment-summary',
        pageBuilder: (ctx, state) {
          final serviceId = state.pathParameters['serviceId'] ?? '';
          return _slideTransition(
            state,
            TreatmentSummaryScreen(serviceId: serviceId),
          );
        },
      ),
      GoRoute(
        path: '/order/garments',
        name: 'order-garments',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const GarmentCountScreen()),
      ),
      GoRoute(
        path: '/order/slots',
        name: 'order-slots',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const PickupSlotScreen()),
      ),
      GoRoute(
        path: '/order/address',
        name: 'order-address',
        pageBuilder:
            (ctx, state) => _slideTransition(
              state,
              AddressScreen(
                returnToSummary: state.uri.queryParameters['return'] == '1',
              ),
            ),
      ),
      GoRoute(
        path: '/order/summary',
        name: 'order-summary',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const OrderSummaryScreen()),
      ),
      GoRoute(
        path: '/order/confirmed',
        name: 'order-confirmed',
        pageBuilder: (ctx, state) {
          final extra = state.extra;
          final orderId =
              extra is String
                  ? extra
                  : extra is Map<String, dynamic>
                  ? (extra['orderId'] as String? ?? '')
                  : '';
          return _slideTransition(
            state,
            OrderConfirmedScreen(orderId: orderId),
          );
        },
      ),

      // ── Order detail routes (parameterized) ──
      GoRoute(
        path: '/order/:id/track',
        name: 'order-track',
        pageBuilder: (ctx, state) {
          final id = state.pathParameters['id'] ?? '';
          return _slideTransition(state, OrderTrackerScreen(orderId: id));
        },
      ),
      GoRoute(
        path: '/order/:id/detail',
        name: 'order-detail',
        pageBuilder: (ctx, state) {
          final id = state.pathParameters['id'] ?? '';
          return _slideTransition(state, OrderDetailScreen(orderId: id));
        },
      ),
      // Customer-side "Add items to existing order" — only allowed while
      // the order is pre-pickup. Server enforces the same policy.
      GoRoute(
        path: '/order/:id/add-items',
        name: 'order-add-items',
        pageBuilder: (ctx, state) {
          final id = state.pathParameters['id'] ?? '';
          return _slideTransition(state, AddItemsScreen(orderId: id));
        },
      ),
      GoRoute(
        path: '/order/:id/photos',
        name: 'order-photos',
        pageBuilder: (ctx, state) {
          final id = state.pathParameters['id'] ?? '';
          // photoUrls can be passed via extra as List<String>
          final extra = state.extra;
          final photoUrls =
              extra is List<String>
                  ? extra
                  : extra is Map<String, dynamic>
                  ? (extra['photoUrls'] as List<String>? ?? [])
                  : <String>[];
          return _slideTransition(
            state,
            PhotoViewerScreen(orderId: id, photoUrls: photoUrls),
          );
        },
      ),

      // ── Savings (standalone push route — accessed from home widgets) ──
      GoRoute(
        path: '/savings',
        name: 'savings',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const SavingsScreen()),
      ),
      GoRoute(
        path: '/home/savings',
        name: 'home-savings',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const SavingsScreen()),
      ),

      GoRoute(
        path: '/home/cart',
        name: 'cart',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const CartScreen()),
      ),

      // ── Referral (standalone push route) ──
      GoRoute(
        path: '/referral',
        name: 'referral',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const ReferScreen()),
      ),

      // ── Profile (standalone push route) ──
      GoRoute(
        path: '/profile',
        name: 'profile',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const ProfileScreen()),
      ),

      // ── Profile sub-routes ──
      GoRoute(
        path: '/profile/edit',
        name: 'profile-edit',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const EditProfileScreen()),
      ),
      GoRoute(
        path: '/profile/addresses',
        name: 'profile-addresses',
        pageBuilder:
            (ctx, state) =>
                _slideTransition(state, const SavedAddressesScreen()),
      ),
      GoRoute(
        path: '/profile/add-address',
        name: 'profile-add-address',
        pageBuilder: (ctx, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return _slideTransition(
            state,
            AddAddressScreen(
              initialLine1: extra?['line1'] as String?,
              initialPincode: extra?['pincode'] as String?,
            ),
          );
        },
      ),
      GoRoute(
        path: '/profile/notifications',
        name: 'profile-notifications',
        pageBuilder:
            (ctx, state) =>
                _slideTransition(state, const NotificationsScreen()),
      ),
      GoRoute(
        path: '/profile/student-verify',
        name: 'profile-student-verify',
        pageBuilder:
            (ctx, state) =>
                _slideTransition(state, const StudentVerifyScreen()),
      ),
      GoRoute(
        path: '/wallet',
        name: 'wallet',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const WalletScreen()),
      ),
      GoRoute(
        path: '/offers',
        name: 'offers',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const OffersScreen()),
      ),
      GoRoute(
        path: '/rewards/passport',
        name: 'rewards-passport',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const PassportScreen()),
      ),
      GoRoute(
        path: '/profile/refer',
        name: 'profile-refer',
        // Same screen as /referral: code, real reward, friends list and the
        // "Have a friend's code?" box.
        pageBuilder:
            (ctx, state) => _slideTransition(state, const ReferScreen()),
      ),
      GoRoute(
        path: '/profile/support',
        name: 'profile-support',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const HelpSupportScreen()),
      ),
      GoRoute(
        path: '/about',
        name: 'about',
        pageBuilder:
            (ctx, state) => _slideTransition(state, const AboutScreen()),
      ),
    ],
  );
});

// ── Transition helpers ─────────────────────────────────────────────────────────

CustomTransitionPage<void> _slideTransition(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
      const begin = Offset(1.0, 0.0);
      const end = Offset.zero;
      const curve = Curves.easeInOut;
      final tween = Tween(
        begin: begin,
        end: end,
      ).chain(CurveTween(curve: curve));
      if (MediaQuery.disableAnimationsOf(ctx)) return child;
      return SlideTransition(position: animation.drive(tween), child: child);
    },
    transitionDuration: const Duration(milliseconds: 280),
  );
}

CustomTransitionPage<void> _fadeTransition(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(ctx)) return child;
      return FadeTransition(opacity: animation, child: child);
    },
    transitionDuration: const Duration(milliseconds: 300),
  );
}
