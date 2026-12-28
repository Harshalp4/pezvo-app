import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

const _onboardingSeenKey = 'onboarding_seen';

class _OnboardingSlide {
  final IconData icon;
  final String title;
  final String body;

  const _OnboardingSlide({
    required this.icon,
    required this.title,
    required this.body,
  });
}

const _slides = [
  _OnboardingSlide(
    icon: Icons.local_shipping_outlined,
    title: 'Pickup from your door',
    body:
        'Schedule a slot. Our rider arrives at your address and picks up your laundry.',
  ),
  _OnboardingSlide(
    icon: Icons.camera_alt_outlined,
    title: 'Every garment photographed',
    body:
        'See proof of collection instantly. Your clothes are always safe and accounted for.',
  ),
  _OnboardingSlide(
    icon: Icons.auto_awesome_outlined,
    title: 'Fresh delivery + Pezvo Cash',
    body:
        'Back within {hours} hours. Rewards come as rupees in your Pezvo Cash, ready for your next order.',
  ),
];

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _markOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeenKey, true);
  }

  void _navigateToAuth() {
    _markOnboardingSeen();
    context.go('/auth/email');
  }

  void _nextPage() {
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    } else {
      _navigateToAuth();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == _slides.length - 1;

    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Column(
          children: [
            // ── Skip button ──
            Align(
              alignment: Alignment.topRight,
              child: TextButton(
                onPressed: _navigateToAuth,
                child: Text(
                  'Skip',
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ),
            ),

            // ── Slides ──
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (context, index) {
                  final slide = _slides[index];
                  return _SlideWidget(slide: slide);
                },
              ),
            ),

            // ── Page indicator ──
            AnimatedSmoothIndicator(
              activeIndex: _currentPage,
              count: _slides.length,
              effect: ExpandingDotsEffect(
                dotColor: context.colors.surfaceLight,
                activeDotColor: context.colors.primary,
                dotWidth: 8,
                dotHeight: 6,
                spacing: 6,
                expansionFactor: 2.5,
              ),
            ),

            const SizedBox(height: 32),

            // ── CTA button ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: PezvoButton(
                label: isLastPage ? 'Get Started →' : 'Next →',
                onPressed: _nextPage,
              ),
            ),

            const SizedBox(height: 12),

            // ── Skip text button ──
            TextButton(
              onPressed: _navigateToAuth,
              child: Text(
                'Skip',
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _SlideWidget extends ConsumerWidget {
  final _OnboardingSlide slide;

  const _SlideWidget({required this.slide});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // {hours} = standard turnaround from admin config (delivery_hours_standard).
    final body = slide.body.replaceAll(
      '{hours}',
      '${ref.watch(appConfigProvider).deliveryHoursStandard}',
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Icon container
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: context.colors.border, width: 0.8),
            ),
            alignment: Alignment.center,
            child: Icon(slide.icon, size: 44, color: context.colors.primary),
          ),

          const SizedBox(height: 36),

          // Title
          Text(
            slide.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.3,
            ),
          ),

          const SizedBox(height: 12),

          // Body
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 13,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
