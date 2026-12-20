import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/domain/models/auth_state.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/change_password_screen.dart';
import '../../features/auth/presentation/screens/account_screen.dart';

import '../../features/rider/presentation/screens/rider_shell_screen.dart';
import '../../features/rider/presentation/screens/rider_dashboard_screen.dart';
import '../../features/rider/presentation/screens/job_detail_screen.dart';
import '../../features/rider/presentation/screens/navigate_screen.dart';
import '../../features/rider/presentation/screens/photo_capture_screen.dart';
import '../../features/rider/presentation/screens/shoe_photo_capture_screen.dart';
import '../../features/rider/presentation/screens/garment_count_confirm_screen.dart';
import '../../features/rider/presentation/screens/otp_confirm_screen.dart';
import '../../features/rider/presentation/screens/pickup_complete_screen.dart';
import '../../features/rider/presentation/screens/delivery_screen.dart';
import '../../features/rider/presentation/screens/delivery_otp_screen.dart';
import '../../features/rider/presentation/screens/handover_check_screen.dart';
import '../../features/facility/presentation/screens/pack_check_screen.dart';
import '../../features/garments/domain/garment_check.dart';
import '../../features/rider/presentation/screens/earnings_screen.dart';
import '../../features/rider/presentation/screens/history_list_screen.dart';
import '../../features/rider/presentation/screens/history_detail_screen.dart';
import '../../features/rider/presentation/screens/job_offer_screen.dart';
import '../../features/rider/presentation/screens/job_locked_screen.dart';
import '../../features/rider/presentation/screens/drop_at_facility_screen.dart';

import '../../features/facility/presentation/screens/facility_shell_screen.dart';
import '../../features/facility/presentation/screens/facility_dashboard_screen.dart';
import '../../features/facility/presentation/screens/scan_order_screen.dart';
import '../../features/facility/presentation/screens/facility_order_detail_screen.dart';
import '../../features/facility/presentation/screens/facility_add_items_screen.dart';
import '../../features/facility/presentation/screens/status_update_screen.dart';
import '../../features/facility/presentation/screens/dispatch_screen.dart';
import '../../features/facility/presentation/screens/drop_verify_screen.dart';
import '../../features/facility/presentation/screens/facility_intake_screen.dart';

import '../../features/admin/presentation/screens/service_zones_screen.dart';
import '../../features/admin/presentation/screens/create_zone_screen.dart';

import '../../features/operator/presentation/screens/operator_dashboard_screen.dart';
import '../../features/operator/presentation/screens/counter_order_screen.dart';

import '../../features/rider/presentation/screens/incoming_alert_screen.dart';

import '../../features/rider/domain/models/job_model.dart';
import '../../features/garments/presentation/screens/garment_intake_screen.dart';
import '../../features/garments/presentation/screens/piece_detail_screen.dart';
import '../../features/garments/presentation/screens/printer_settings_screen.dart';
import '../../features/garments/presentation/screens/tag_print_screen.dart';
import '../../features/garments/presentation/screens/verify_tags_screen.dart';
import '../../features/lookup/presentation/lookup_screen.dart';

final _riderShellNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'riderShell',
);
final _facilityShellNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'facilityShell',
);

/// Bridges the Riverpod auth provider to GoRouter's [refreshListenable] so the
/// redirect re-runs whenever auth state changes (login, logout, hard 401).
class _AuthRouterNotifier extends ChangeNotifier {
  _AuthRouterNotifier(this._ref) {
    _ref.listen<AuthState>(authProvider, (prev, next) => notifyListeners());
  }
  final Ref _ref;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final authNotifier = _AuthRouterNotifier(ref);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loc = state.matchedLocation;
      final atSplash = loc == '/splash';
      final atLogin = loc == '/login';

      // Let the splash screen finish its checkAuth() bootstrap, and never
      // redirect while auth is still resolving or in a degraded (offline)
      // state — a network blip must not bounce a logged-in user to /login.
      if (atSplash || auth.isLoading || auth.isDegraded) return null;

      final loggedIn = auth.isAuthenticated;

      // Unauthenticated: force to /login (except when already there).
      if (!loggedIn) return atLogin ? null : '/login';

      // Temporary password from the admin: only "Choose your password" until changed.
      final atChangePw = loc == '/change-password';
      if (auth.mustChangePassword)
        return atChangePw ? null : '/change-password';

      // Authenticated but sitting on /login: send to the role home.
      if (atLogin) return _homeForRole(auth.role);

      // Role-gate the areas so a rider can't deep-link into facility or admin
      // routes and vice-versa. An Operator is a superset — their token carries
      // Rider + FacilityStaff claims and their dashboard PUSHES the existing
      // rider/facility screens, so they are allowed into both trees.
      if (loc.startsWith('/rider/') && !auth.isRider && !auth.isOperator) {
        return _homeForRole(auth.role);
      }
      if (loc.startsWith('/facility/') &&
          !auth.isFacilityStaff &&
          !auth.isOperator) {
        return _homeForRole(auth.role);
      }
      if (loc.startsWith('/operator/') && !auth.isOperator) {
        return _homeForRole(auth.role);
      }
      if (loc.startsWith('/admin/') && !auth.isAdmin) {
        return _homeForRole(auth.role);
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),

      // Incoming-call-style full-screen alert for a new/urgent pickup. Reachable
      // by any authenticated role (rider or operator); shown on urgent SignalR
      // while open and when a full-screen-intent notification wakes the app.
      GoRoute(
        path: '/alert',
        builder: (context, state) {
          final args = state.extra is IncomingAlertArgs
              ? state.extra as IncomingAlertArgs
              : const IncomingAlertArgs();
          return IncomingAlertScreen(args: args);
        },
      ),

      // === Rider shell with persistent bottom nav ===
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            RiderShellScreen(navigationShell: navigationShell),
        branches: [
          // Branch 0: Jobs
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/dashboard',
                builder: (context, state) => const RiderDashboardScreen(),
              ),
            ],
          ),
          // Branch 1: History
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/history',
                builder: (context, state) => const HistoryListScreen(),
              ),
            ],
          ),
          // Branch 2: Earnings
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/earnings',
                builder: (context, state) => const EarningsScreen(),
              ),
            ],
          ),
          // Branch 3: Account
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/account',
                builder: (context, state) => AccountScreen(
                    focusAlarm: state.uri.queryParameters['section'] == 'alarm'),
              ),
            ],
          ),
        ],
      ),

      // Rider sub-pages (outside shell — full screen, no bottom nav)
      GoRoute(
        path: '/rider/history/:assignmentId',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! AssignmentModel) {
            // Defensive: the history list always passes the model in `extra`.
            // If a deeplink lands here without it, bounce back to the list.
            return const HistoryListScreen();
          }
          return HistoryDetailScreen(job: extra);
        },
      ),
      GoRoute(
        path: '/rider/job/:assignmentId',
        builder: (context, state) => JobDetailScreen(
          assignmentId: state.pathParameters['assignmentId']!,
        ),
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/navigate',
        builder: (context, state) =>
            NavigateScreen(assignmentId: state.pathParameters['assignmentId']!),
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/photos',
        builder: (context, state) {
          final extras = state.extra as Map<String, dynamic>? ?? {};
          return PhotoCaptureScreen(
            assignmentId: state.pathParameters['assignmentId']!,
            verifiedCount: extras['count'] as int? ?? 0,
            notes: extras['notes'] as String?,
          );
        },
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/shoe-photos',
        builder: (context, state) {
          final extras = state.extra as Map<String, dynamic>? ?? {};
          return ShoePhotoCaptureScreen(
            assignmentId: state.pathParameters['assignmentId']!,
            shoeItems: extras['shoeItems'] as List<ShoeItemModel>? ?? const [],
            verifiedCount: extras['count'] as int? ?? 0,
            notes: extras['notes'] as String?,
            garmentPhotosTaken: extras['photosTaken'] as int? ?? 0,
          );
        },
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/garment-confirm',
        builder: (context, state) => GarmentCountConfirmScreen(
          assignmentId: state.pathParameters['assignmentId']!,
        ),
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/otp',
        builder: (context, state) {
          final extras = state.extra as Map<String, dynamic>? ?? {};
          return OtpConfirmScreen(
            assignmentId: state.pathParameters['assignmentId']!,
            count: extras['count'] as int? ?? 0,
            notes: extras['notes'] as String?,
            photosTaken: extras['photosTaken'] as int? ?? 0,
          );
        },
      ),
      GoRoute(
        path: '/rider/job/:assignmentId/complete',
        builder: (context, state) {
          final extras = state.extra as Map<String, dynamic>;
          return PickupCompleteScreen(
            assignmentId: state.pathParameters['assignmentId']!,
            count: extras['count'] as int,
            photosTaken: extras['photosTaken'] as int,
          );
        },
      ),
      GoRoute(
        path: '/rider/delivery/:assignmentId',
        builder: (context, state) =>
            DeliveryScreen(assignmentId: state.pathParameters['assignmentId']!),
      ),
      GoRoute(
        path: '/rider/delivery/:assignmentId/otp',
        builder: (context, state) => DeliveryOtpScreen(
          assignmentId: state.pathParameters['assignmentId']!,
        ),
      ),
      // Garment handover check at the door (before the delivery code).
      GoRoute(
        path: '/rider/delivery/:assignmentId/handover',
        builder: (context, state) => HandoverCheckScreen(
          assignmentId: state.pathParameters['assignmentId']!,
          initial: state.extra is CheckList ? state.extra as CheckList : null,
        ),
      ),

      // Wireframe screen 5 — full-screen offer takeover with 60s countdown.
      GoRoute(
        path: '/rider/offer',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! AssignmentModel) {
            return const RiderDashboardScreen();
          }
          return JobOfferScreen(offer: extra);
        },
      ),
      // Wireframe screen 6 — offer expired / lost the race.
      GoRoute(
        path: '/rider/offer/locked',
        builder: (context, state) {
          final reason = state.extra is String
              ? state.extra as String
              : 'unavailable';
          return JobLockedScreen(reason: reason);
        },
      ),
      // Wireframe screen 7 — drop bag at facility after pickup.
      GoRoute(
        path: '/rider/job/:assignmentId/drop',
        builder: (context, state) => DropAtFacilityScreen(
          assignmentId: state.pathParameters['assignmentId']!,
        ),
      ),

      // === Facility shell with persistent bottom nav ===
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            FacilityShellScreen(navigationShell: navigationShell),
        branches: [
          // Branch 0: Orders
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/facility/dashboard',
                builder: (context, state) => const FacilityDashboardScreen(),
              ),
            ],
          ),
          // Branch 1: Scan
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/facility/scan',
                builder: (context, state) => const ScanOrderScreen(),
              ),
            ],
          ),
          // Branch 2: Drop-offs (rider→facility OTP handshake)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/facility/drop',
                builder: (context, state) => const DropVerifyScreen(),
              ),
            ],
          ),
          // Branch 3: Account
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/facility/account',
                builder: (context, state) => AccountScreen(
                    focusAlarm: state.uri.queryParameters['section'] == 'alarm'),
              ),
            ],
          ),
        ],
      ),

      // Facility sub-pages (outside shell — full screen)
      GoRoute(
        path: '/facility/order/:orderId',
        builder: (context, state) => FacilityOrderDetailScreen(
          orderId: state.pathParameters['orderId']!,
        ),
      ),
      GoRoute(
        path: '/facility/order/:orderId/status',
        builder: (context, state) =>
            StatusUpdateScreen(orderId: state.pathParameters['orderId']!),
      ),
      // Facility fallback: rider didn't submit items at pickup. Staff can
      // count the bag here and the bill broadcasts to the customer via SignalR.
      GoRoute(
        path: '/facility/order/:orderId/add-items',
        builder: (context, state) =>
            FacilityAddItemsScreen(orderId: state.pathParameters['orderId']!),
      ),
      GoRoute(
        path: '/facility/order/:orderId/intake',
        builder: (context, state) =>
            FacilityIntakeScreen(orderId: state.pathParameters['orderId']!),
      ),
      // Garment tags: count & tag → print tags → scan to check (auto-release).
      GoRoute(
        path: '/facility/order/:orderId/garments',
        builder: (context, state) =>
            GarmentIntakeScreen(orderId: state.pathParameters['orderId']!),
      ),
      GoRoute(
        path: '/facility/order/:orderId/garments/scan',
        builder: (context, state) =>
            VerifyTagsScreen(orderId: state.pathParameters['orderId']!),
      ),
      // Pack check: scan every tag into the bag, then mark Ready.
      GoRoute(
        path: '/facility/order/:orderId/pack',
        builder: (context, state) => PackCheckScreen(
          orderId: state.pathParameters['orderId']!,
          initial: state.extra is CheckList ? state.extra as CheckList : null,
        ),
      ),
      GoRoute(
        path: '/facility/garments/print',
        builder: (context, state) => TagPrintScreen(
          args: state.extra is TagPrintArgs
              ? state.extra as TagPrintArgs
              : const TagPrintArgs([]),
        ),
      ),
      GoRoute(
        path: '/facility/printer',
        builder: (context, state) => const PrinterSettingsScreen(),
      ),
      GoRoute(
        path: '/facility/garment/:pieceId',
        builder: (context, state) =>
            PieceDetailScreen(pieceId: state.pathParameters['pieceId']!),
      ),
      // Wireframe screen 14 — facility dispatches a delivery rider.
      GoRoute(
        path: '/facility/order/:orderId/dispatch',
        builder: (context, state) => DispatchScreen(
          orderId: state.pathParameters['orderId']!,
          orderNumber: state.extra is String ? state.extra as String : '',
        ),
      ),

      // Scan lookup: any tag / order number → the whole order. Shared by shop
      // staff, operators and riders (riders get only their own jobs; the
      // screen picks the API route by role).
      GoRoute(
        path: '/lookup',
        builder: (context, state) => const LookupScreen(),
      ),

      // === Operator (solo staff) — single dashboard that drives an order
      // through the whole lifecycle by pushing the existing rider/facility
      // screens. No shell/bottom nav: one working list is the whole app. ===
      GoRoute(
        path: '/operator/dashboard',
        builder: (context, state) => const OperatorDashboardScreen(),
      ),
      GoRoute(
        path: '/operator/account',
        builder: (context, state) => AccountScreen(
            focusAlarm: state.uri.queryParameters['section'] == 'alarm'),
      ),
      GoRoute(
        path: '/operator/counter-order',
        builder: (context, state) => const CounterOrderScreen(),
      ),

      // Admin routes
      GoRoute(
        path: '/admin/zones',
        builder: (context, state) => const ServiceZonesScreen(),
      ),
      GoRoute(
        path: '/admin/zones/create',
        builder: (context, state) => const CreateZoneScreen(),
      ),
      GoRoute(
        path: '/admin/zones/edit/:zoneId',
        builder: (context, state) =>
            CreateZoneScreen(zoneId: state.pathParameters['zoneId']!),
      ),
    ],
  );
});

/// Public: home screen for a role (used when a test alarm is tapped).
String homeRouteForRole(String? role) => _homeForRole(role);

/// Landing route for an authenticated role. Unknown/other roles fall back to
/// /login (the app only supports Rider / FacilityStaff / Admin).
String _homeForRole(String? role) {
  switch (role) {
    case 'Rider':
      return '/rider/dashboard';
    case 'FacilityStaff':
      return '/facility/dashboard';
    case 'Operator':
      return '/operator/dashboard';
    case 'Admin':
      return '/admin/zones';
    default:
      return '/login';
  }
}
