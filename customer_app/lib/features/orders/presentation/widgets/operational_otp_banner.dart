import 'package:flutter/material.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// Prominent banner that shows a 4-digit operational OTP (pickup or delivery)
/// the customer reads out to the rider. Gradient card with big tabular-figure
/// digits so it's legible from a phone held at arm's length. Shown on both the
/// order tracker and the order detail screens.
class OperationalOtpBanner extends StatelessWidget {
  final String otp;
  final String title;
  final String help;

  const OperationalOtpBanner({
    super.key,
    required this.otp,
    required this.title,
    required this.help,
  });

  @override
  Widget build(BuildContext context) {
    final digits = otp.split('');
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.colors.primary, context.colors.primaryLight],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children:
                digits
                    .map(
                      (d) => Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: 48,
                        height: 60,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          d,
                          style: TextStyle(
                            color: context.colors.primary,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    )
                    .toList(),
          ),
          const SizedBox(height: 10),
          Text(
            help,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
