import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:showcaseview/showcaseview.dart';
import '../constants/app_colors.dart';
import 'pezvo_mascot.dart';
import 'tour_keys.dart';
import 'tour_prefs.dart';

/// One step of copy for the home coach-mark tour.
class HomeTourStep {
  final String title;
  final String body;
  const HomeTourStep(this.title, this.body);
}

/// Definition + control of the first-time home walkthrough.
class HomeTour {
  HomeTour._();

  static const steps = <HomeTourStep>[
    HomeTourStep(
      'Set your address',
      "Tap here to set your pickup & delivery location — we'll check that we "
          'serve your area.',
    ),
    HomeTourStep(
      'Book a pickup',
      'Start here. Schedule a pickup and our rider collects your clothes right '
          'from your door.',
    ),
    HomeTourStep(
      'Earn Pezvo coins',
      'You collect coins on every order. Tap to open Rewards and play games to '
          'win even more!',
    ),
  ];

  static int get total => steps.length;

  /// The order spotlights are shown in — must match [steps].
  static List<GlobalKey> get order => [
    TourKeys.location,
    TourKeys.bookPickup,
    TourKeys.coins,
  ];
}

/// Wraps the home screen in a [ShowCaseWidget] and auto-starts the first-time
/// tour exactly once. Drop this around the home `Scaffold`.
class HomeTourScope extends StatelessWidget {
  final Widget child;
  const HomeTourScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ShowCaseWidget(
      enableAutoScroll: true,
      disableMovingAnimation: false,
      onFinish: () => _showFinale(context),
      builder: (ctx) => _AutoStartTour(child: child),
    );
  }

  /// Celebratory finale: drops the user into the Rewards hub to claim their
  /// welcome coins through the real spin/scratch mechanic.
  static void _showFinale(BuildContext context) {
    if (!context.mounted) return;
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: AppColors.textSecondary.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const PezvoMascot(size: 72, cheering: true),
              const SizedBox(height: 16),
              const Text(
                "You're all set! \u{1F389}",
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Spin the wheel in Rewards to claim your welcome coins — then '
                'book your first pickup.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    context.go('/home/rewards');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Win bonus coins  \u{2192}',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                child: Text(
                  'Maybe later',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AutoStartTour extends StatefulWidget {
  final Widget child;
  const _AutoStartTour({required this.child});

  @override
  State<_AutoStartTour> createState() => _AutoStartTourState();
}

class _AutoStartTourState extends State<_AutoStartTour> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStart());
  }

  Future<void> _maybeStart() async {
    if (!mounted) return;
    if (await TourPrefs.seenHomeTour()) return;
    if (!mounted) return;
    // Mark seen up-front so an interrupted tour never replays.
    await TourPrefs.markHomeTourSeen();
    if (!mounted) return;
    ShowCaseWidget.of(context).startShowCase(HomeTour.order);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
