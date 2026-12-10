import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/welcome_popup_provider.dart';
import 'welcome_popup.dart';

/// Asks the server once per app launch whether this customer should see the
/// welcome popup (Admin → Offers & marketing → Welcome popup decides who and
/// how often) and shows it over Home.
class WelcomePopupGate extends ConsumerStatefulWidget {
  const WelcomePopupGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WelcomePopupGate> createState() => _WelcomePopupGateState();
}

class _WelcomePopupGateState extends ConsumerState<WelcomePopupGate> {
  // One check per app launch, even if Home is rebuilt or revisited.
  static bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  Future<void> _maybeShow() async {
    if (_checked || !mounted) return;
    if (!ref.read(authProvider).isAuthenticated) return;
    _checked = true;
    // Let Home settle first so the popup doesn't flash over a loading screen.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    final data = await ref.read(welcomePopupServiceProvider).fetch();
    if (data == null || !mounted) return;
    // Only over Home itself, not over a screen pushed on top meanwhile.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    await showWelcomePopup(context, data);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
