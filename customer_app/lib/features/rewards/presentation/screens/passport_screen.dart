import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../data/engagement.dart';

/// Wardrobe passport: a gold stamp for each kind of care tried. Five
/// different services earn a free order (a coupon the API issues).
class PassportScreen extends ConsumerWidget {
  const PassportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final async = ref.watch(passportProvider);
    final p = async.valueOrNull;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'Wardrobe passport',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ),
      body:
          p == null
              ? Center(
                child:
                    async.isLoading
                        ? const CircularProgressIndicator()
                        : Text(
                          'Couldn’t load your passport.',
                          style: TextStyle(color: c.textSecondary),
                        ),
              )
              : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  Text(
                    p.rewardIssued
                        ? 'You filled your passport!'
                        : 'Try ${p.remaining} more kind${p.remaining == 1 ? '' : 's'} of care for a free order',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'A stamp for each different service delivered. '
                    '${p.earnedCount} of ${p.required} collected.',
                    style: TextStyle(color: c.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  GoldEdge(
                    child: Container(
                      color:
                          Theme.of(context).brightness == Brightness.dark
                              ? c.surface
                              : const Color(0xFFFBF6EE),
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 14,
                        alignment: WrapAlignment.center,
                        children: [
                          for (var i = 0; i < p.stamps.length; i++)
                            _Stamp(
                              label: p.stamps[i].serviceName,
                              earned: p.stamps[i].earned,
                              tilt: (i.isEven ? -1 : 1) * (3 + i % 3) * .02,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (p.rewardIssued && p.rewardCouponCode != null)
                    _RewardCode(code: p.rewardCouponCode!)
                  else
                    FilledButton(
                      onPressed: () => context.go('/home/services'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Explore services',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
    );
  }
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.label, required this.earned, required this.tilt});
  final String label;
  final bool earned;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = math.min(96.0, (MediaQuery.sizeOf(context).width - 92) / 3);
    return SizedBox(
      width: w,
      child: Column(
        children: [
          Transform.rotate(
            angle: earned ? tilt : 0,
            child: Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: earned ? AppColors.gold : c.cardBorder,
                  width: 2,
                  style: BorderStyle.solid,
                ),
              ),
              child:
                  earned
                      ? Icon(
                        Icons.check_rounded,
                        color: GoldTones.text(context),
                        size: 28,
                      )
                      : Text(
                        '?',
                        style: TextStyle(color: c.textHint, fontSize: 20),
                      ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: earned ? FontWeight.w600 : FontWeight.w400,
              color: earned ? c.textPrimary : c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RewardCode extends StatelessWidget {
  const _RewardCode({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GoldTones.tint.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? .14 : 1,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your free order code',
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
                Text(
                  code,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .5,
                    color: GoldTones.text(context),
                  ),
                ),
                Text(
                  'Applied automatically on your next booking',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy code',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Code copied')));
            },
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
    );
  }
}
