import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/providers/app_config_provider.dart';

class ReferBanner extends ConsumerWidget {
  final String referralCode;

  const ReferBanner({super.key, required this.referralCode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final title = config.referTitle;
    final subtitle = config.referSubtitle;
    final shareTemplate = config.referShareText;

    void shareCode() {
      final text =
          shareTemplate.isNotEmpty
              ? shareTemplate.replaceAll('{code}', referralCode)
              : 'Hey! I use Pezvo for laundry \u{2014} it\'s amazing! \u{1F455}\u{2728}\n\nGet fresh laundry delivered to your door.\nUse my referral code and we both get \u{20B9}50 off!\n\nCode: $referralCode';
      Share.share(
        text,
        subject: 'Try Pezvo Laundry \u{2014} Get \u{20B9}50 off!',
      );
    }

    return GestureDetector(
      onTap: shareCode,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF8B5CF6), Color(0xFFA78BFA)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF8B5CF6).withOpacity(0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withOpacity(0.85),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Text(
                'Share',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF8B5CF6),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
