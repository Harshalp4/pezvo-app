import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/analytics.dart';
import '../../home/presentation/widgets/home_quick_book.dart'
    show homeAddressesProvider;
import '../../orders/presentation/providers/create_order_provider.dart';
import '../domain/offer_ribbon.dart';

/// Runs a ribbon's tap action.
///
/// * `apply_code`: puts the code on the booking draft, shows a snackbar and,
///   when [navigate] is set, opens booking (summary if an address exists,
///   else the services screen).
/// * `route`: pushes the in-app route.
/// * `url`: opens the https link outside the app.
Future<void> runOfferAction(
  BuildContext context,
  WidgetRef ref,
  OfferRibbon ribbon, {
  bool navigate = true,
  String? screen,
}) async {
  Analytics().track('offer_ribbon_tapped', {
    'ribbon_id': ribbon.id,
    'action': ribbon.actionType,
    'screen': screen,
  });
  switch (ribbon.actionType) {
    case OfferAction.applyCode:
      if (!ribbon.hasCode) return;
      applyOfferCode(context, ref, ribbon, navigate: navigate);
    case OfferAction.route:
      final route = ribbon.actionValue;
      if (route == null || !route.startsWith('/')) return;
      GoRouter.maybeOf(context)?.push(route);
    case OfferAction.url:
      final uri = Uri.tryParse(ribbon.actionValue ?? '');
      if (uri == null || uri.scheme != 'https') return;
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    default:
      return;
  }
}

void applyOfferCode(
  BuildContext context,
  WidgetRef ref,
  OfferRibbon ribbon, {
  bool navigate = true,
  String? message,
}) {
  final flow = ref.read(createOrderFlowProvider.notifier);
  flow.setCouponCode(ribbon.code);
  Analytics().track('coupon_applied', {
    'code': ribbon.code,
    'source': 'offer_ribbon',
  });
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message ??
              (navigate
                  ? '${ribbon.code} applied'
                  : '${ribbon.code} applied to your next booking'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  if (navigate) openBookingForOffer(context, ref);
}

/// Opens booking after a code was applied: the summary when an address is
/// known (the default one is put on the draft), else the services screen.
void openBookingForOffer(BuildContext context, WidgetRef ref) {
  final flow = ref.read(createOrderFlowProvider.notifier);
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  var hasAddress = ref.read(createOrderFlowProvider).selectedAddress != null;
  if (!hasAddress) {
    final saved = ref.read(homeAddressesProvider).valueOrNull ?? const [];
    if (saved.isNotEmpty) {
      flow.setAddress(
        saved.firstWhere((a) => a.isDefault, orElse: () => saved.first),
      );
      hasAddress = true;
    }
  }
  if (hasAddress) {
    router.push('/order/summary');
  } else {
    router.go('/home/services');
  }
}

/// Removes the ribbon's code from the draft (the Undo on the applied bar).
void undoOfferCode(WidgetRef ref) {
  ref.read(createOrderFlowProvider.notifier).setCouponCode(null);
}
