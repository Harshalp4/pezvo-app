import 'package:flutter/foundation.dart';
import 'package:pezvo_app/core/widgets/brand_logo.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/pending_checkout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/saved_booking_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/powered_by_footer.dart';

const _onboardingSeenKey = 'onboarding_seen';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _logoScaleController;
  late final AnimationController _textFadeController;
  late final AnimationController _taglineFadeController;

  late final Animation<double> _logoScaleAnim;
  late final Animation<double> _textFadeAnim;
  late final Animation<double> _taglineFadeAnim;

  @override
  void initState() {
    super.initState();

    // Logo scale: 0.5 → 1.0, 600ms easeOut
    _logoScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _logoScaleAnim = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _logoScaleController, curve: Curves.easeOut),
    );

    // "Pezvo" text fades in after 400ms delay
    _textFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _textFadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _textFadeController, curve: Curves.easeIn),
    );

    // Tagline fades in after 600ms delay
    _taglineFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _taglineFadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _taglineFadeController, curve: Curves.easeIn),
    );

    _runAnimations();
    // Start the session check after the first frame. initialize() updates
    // authProvider straight away, and Riverpod forbids provider writes while
    // the widget tree is building (initState runs during build). Calling it
    // here directly threw, the catch below sent signed-in users to onboarding,
    // and they had to log in again on every app start.
    WidgetsBinding.instance.addPostFrameCallback((_) => _initializeAuth());
  }

  Future<void> _runAnimations() async {
    if (!mounted) return;
    _logoScaleController.forward();
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    _textFadeController.forward();
    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;
    _taglineFadeController.forward();
  }

  Future<void> _initializeAuth() async {
    // Wait for animations to complete before deciding navigation
    // Route as soon as session validation completes.
    if (!mounted) return;

    try {
      // Validate stored JWT against the API
      final authNotifier = ref.read(authProvider.notifier);
      await authNotifier.initialize();

      if (!mounted) return;

      final authState = ref.read(authProvider);

      if (authState.isAuthenticated) {
        // User has valid JWT — check if profile is complete
        if (authState.needsProfileSetup) {
          context.go('/auth/setup');
        } else {
          final next = PendingCheckout.take();
          // Back to a guest booking after login / profile setup.
          if (next != null) PendingCheckout.justLoggedIn = true;
          // Debug-only: store screenshots open a chosen screen after sign-in.
          const shot = String.fromEnvironment('AFTER_LOGIN_ROUTE');
          const shotExtra = String.fromEnvironment('AFTER_LOGIN_EXTRA');
          if (!kReleaseMode && shot.isNotEmpty) {
            context.go(shot, extra: shotExtra.isEmpty ? null : shotExtra);
            return;
          }
          context.go('/home');
          if (next != null) context.push(next);
        }
      } else {
        // Unauthenticated: first-time users see onboarding, returning users
        // go straight to the primary (email OTP) login.
        final seenOnboarding = await _hasSeenOnboarding();
        if (!mounted) return;
        // A guest with a saved booking goes straight to login, where it's
        // shown as saved.
        final hasBooking = ref.read(savedBookingProvider);
        context.go(
          seenOnboarding || hasBooking ? '/auth/email' : '/onboarding',
        );
      }
    } catch (_) {
      if (!mounted) return;
      context.go('/onboarding');
    }
  }

  Future<bool> _hasSeenOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_onboardingSeenKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _logoScaleController.dispose();
    _textFadeController.dispose();
    _taglineFadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Brand teal, same as the header band on sign-in.
      backgroundColor: AppColors.primary,
      body: Stack(
        children: [
          // Center content
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Animated logo
                ScaleTransition(
                  scale: _logoScaleAnim,
                  child: Image.asset(
                    BrandBand.reverseAsset,
                    width: 240,
                    semanticLabel: 'Pezvo',
                  ),
                ),
                const SizedBox(height: 16),
                // Brand tagline
                FadeTransition(
                  opacity: _taglineFadeAnim,
                  child: const Text(
                    BrandBand.tagline,
                    style: TextStyle(
                      color: Color(0xFFE2B877),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                // _textFadeAnim is unused after the redesign — keep the
                // controller so the existing dispose() chain stays intact.
                SizedBox(
                  height: 0,
                  child: FadeTransition(
                    opacity: _textFadeAnim,
                    child: const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),

          // Bottom progress indicator
          Positioned(
            bottom: 60,
            left: 80,
            right: 80,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppColors.gold,
                ),
                minHeight: 2,
              ),
            ),
          ),

          // Brand credit, pinned at the very bottom.
          const Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: PoweredByFooter(safeArea: true),
          ),
        ],
      ),
    );
  }
}
