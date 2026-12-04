import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/ai_booking_provider.dart';
import '../screens/ai_booking_screen.dart';
import 'bubbles_face.dart';

/// A global floating ✨ button that lives on top of every screen. Tapping it
/// opens the assistant as an in-place bottom sheet (the current screen stays
/// put). Hosted once in the app root, above the router, so it follows the user
/// everywhere.
///
/// It hides itself when: the AI feature is off (no key), the user isn't signed
/// in, or the route is a pre-login / full-screen-assistant screen where a bubble
/// would be redundant.
class AiAssistantBubble extends ConsumerStatefulWidget {
  final GoRouter router;
  const AiAssistantBubble({super.key, required this.router});

  @override
  ConsumerState<AiAssistantBubble> createState() => _AiAssistantBubbleState();
}

class _AiAssistantBubbleState extends ConsumerState<AiAssistantBubble> {
  @override
  void initState() {
    super.initState();
    // Rebuild on navigation so route-based visibility stays correct.
    widget.router.routerDelegate.addListener(_onRouteChange);
    // Hide while the Bubbles sheet itself is open (don't float over the chat).
    aiSheetOpen.addListener(_onRouteChange);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_onRouteChange);
    aiSheetOpen.removeListener(_onRouteChange);
    super.dispose();
  }

  void _onRouteChange() {
    if (mounted) setState(() {});
  }

  String get _location {
    try {
      return widget.router.routerDelegate.currentConfiguration.uri.path;
    } catch (_) {
      return '';
    }
  }

  bool get _hiddenRoute {
    final loc = _location;
    // Hide during pre-login screens and the active booking flow — the bubble
    // would float over cart / pricing / summary content (and it's redundant
    // there: the user is already booking).
    const hidden = ['/splash', '/onboarding', '/auth', '/order'];
    return hidden.any((h) => loc.startsWith(h));
  }

  void _open() {
    final navCtx = widget.router.routerDelegate.navigatorKey.currentContext;
    // Tapping the droplet = "talk to me": open already listening.
    if (navCtx != null) showAiAssistantSheet(navCtx, autoListen: true);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(aiEnabledProvider).value ?? false;
    final authed = ref.watch(authProvider).isAuthenticated;
    // Out-of-area customers don't get the assistant (fail open while it loads).
    final serviceable = ref.watch(aiServiceableProvider).value ?? true;
    if (!enabled ||
        !authed ||
        !serviceable ||
        _hiddenRoute ||
        aiSheetOpen.value) {
      return const SizedBox.shrink();
    }

    return Positioned(
      right: 14,
      bottom: 92,
      child: Material(
        color: Colors.transparent,
        child: GestureDetector(
          onTap: _open,
          behavior: HitTestBehavior.opaque,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // "Book with AI" hint pill so users know the drop is tappable
              // and leads straight to placing an order.
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B57C9),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0B3E8F).withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Text(
                  'Book with AI',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                  ),
                ),
              ),
              const SizedBox(
                width: 66,
                height: 66,
                child: Center(child: BubblesFace(size: 62)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
