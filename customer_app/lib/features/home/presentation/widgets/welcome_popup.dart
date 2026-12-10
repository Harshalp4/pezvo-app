import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/celebration.dart';
import '../../domain/models/welcome_popup_data.dart';
import '../providers/welcome_popup_provider.dart';
import 'welcome_popup_media.dart';

/// Shows the post-login welcome / celebration popup.
///
/// Presents [WelcomePopup] inside a barrier dialog. Safe to call directly with
/// data returned by the service — the widget handles the ack + celebration.
Future<void> showWelcomePopup(BuildContext context, WelcomePopupData data) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withOpacity(0.55),
    builder: (_) => WelcomePopup(data: data),
  );
}

class WelcomePopup extends ConsumerStatefulWidget {
  final WelcomePopupData data;

  const WelcomePopup({super.key, required this.data});

  @override
  ConsumerState<WelcomePopup> createState() => _WelcomePopupState();
}

class _WelcomePopupState extends ConsumerState<WelcomePopup>
    with TickerProviderStateMixin {
  late final AnimationController _entrance; // card pop-in
  late final Animation<double> _cardScale;
  late final Animation<double> _cardFade;

  @override
  void initState() {
    super.initState();

    // Card entrance — a springy pop-in (scale + fade).
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _cardScale = CurvedAnimation(parent: _entrance, curve: Curves.easeOutBack);
    _cardFade = CurvedAnimation(parent: _entrance, curve: Curves.easeOut);
    _entrance.forward();

    // Count the popup as "shown" the moment it appears — even if the user
    // later dismisses it via the barrier. Fire-and-forget.
    // ignore: discarded_futures
    ref.read(welcomePopupServiceProvider).ack();
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _close() {
    Navigator.of(context).maybePop();
  }

  /// In-app link under the media (e.g. /home/services/123).
  void _openAppPath(String path) {
    final router = GoRouter.of(context);
    Navigator.of(context).maybePop();
    try {
      router.push(path);
    } catch (_) {
      router.go(path);
    }
  }

  void _onPrimary() {
    final router = GoRouter.of(context);
    Navigator.of(context).maybePop();
    switch (widget.data.buttonAction) {
      case 'offers':
        router.go('/home/rewards');
        break;
      case 'book':
        router.push('/order/services');
        break;
      case 'dismiss':
      default:
        break;
    }
  }

  // The welcome card is a clean WHITE modal in both themes (festive, always
  // pops on the dimmed home) — so its text uses fixed dark inks rather than the
  // theme's near-white text.
  static const _ink = Color(0xFF111827);
  static const _inkSoft = Color(0xFF4B5563);

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final screen = MediaQuery.sizeOf(context);
    // Small phones (e.g. iPhone SE): tighter spacing so everything fits.
    final compact = screen.height < 700;

    // Explicit full-screen size so the popper confetti renders over the WHOLE
    // screen (a dialog gives loose constraints, which would collapse a
    // StackFit.expand back to the card and clip the confetti). The card is
    // centered; empty areas stay transparent so a tap outside still dismisses.
    return SizedBox(
      width: screen.width,
      height: screen.height,
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: FadeTransition(
                  opacity: _cardFade,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.85,
                      end: 1.0,
                    ).animate(_cardScale),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 30,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      padding:
                          compact
                              ? const EdgeInsets.fromLTRB(20, 24, 20, 16)
                              : const EdgeInsets.fromLTRB(26, 40, 26, 30),
                      constraints: BoxConstraints(
                        maxHeight: screen.height - 48,
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Header(data: data),
                            if (data.hasMediaLink) ...[
                              const SizedBox(height: 4),
                              WelcomePopupMediaLink(
                                link: data.mediaLink,
                                label: data.mediaLinkLabel,
                                onAppPath: _openAppPath,
                              ),
                            ],
                            SizedBox(height: compact ? 16 : 24),
                            if (data.title.isNotEmpty)
                              Text(
                                data.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: _ink,
                                  height: 1.2,
                                ),
                              ),
                            if (data.message.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                data.message,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: _inkSoft,
                                  height: 1.5,
                                ),
                              ),
                            ],
                            if (data.hasReward) ...[
                              const SizedBox(height: 20),
                              _RewardChip(data: data),
                            ],
                            SizedBox(height: compact ? 20 : 30),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _onPrimary,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.brandBlue,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(
                                  data.buttonLabel.isNotEmpty
                                      ? data.buttonLabel
                                      : 'Got it',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: _close,
                              style: TextButton.styleFrom(
                                foregroundColor: _inkSoft,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                              ),
                              child: const Text(
                                'Maybe later',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Popper celebration over the whole screen ──────────────────────
          const Positioned.fill(child: CelebrationBurst()),
        ],
      ),
    );
  }
}

// ─── Header: banner image or emoji badge ──────────────────────────────────────

class _Header extends StatelessWidget {
  final WelcomePopupData data;

  const _Header({required this.data});

  @override
  Widget build(BuildContext context) {
    // Shorter media on small phones so the button stays on screen.
    final h = (MediaQuery.sizeOf(context).height * 0.2).clamp(110.0, 160.0);
    final emoji = _EmojiBadge(emoji: data.emoji);
    if (data.isVideo) {
      return WelcomePopupVideo(
        url: data.videoUrl,
        coverUrl: data.coverOrImage,
        height: h,
        fallback: emoji,
      );
    }
    if (data.isYouTube) {
      return WelcomePopupYouTube(
        videoId: data.youtubeId,
        thumbnailUrl:
            data.coverImageUrl.trim().isNotEmpty
                ? data.coverImageUrl
                : (data.youtubeThumbnailUrl.isNotEmpty
                    ? data.youtubeThumbnailUrl
                    : data.imageUrl),
        height: h,
      );
    }
    if (data.mediaType != 'none' && data.hasImage) {
      return WelcomePopupImage(url: data.imageUrl, height: h, fallback: emoji);
    }
    return emoji;
  }
}

class _EmojiBadge extends StatefulWidget {
  final String emoji;
  const _EmojiBadge({required this.emoji});

  @override
  State<_EmojiBadge> createState() => _EmojiBadgeState();
}

class _EmojiBadgeState extends State<_EmojiBadge>
    with TickerProviderStateMixin {
  late final AnimationController _in; // bounce-in
  late final AnimationController _pulse; // gentle idle pulse + wiggle

  @override
  void initState() {
    super.initState();
    _in = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    // Bounce in, then settle into a soft breathing pulse.
    _in.forward().whenComplete(() {
      if (mounted) _pulse.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _in.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_in, _pulse]),
      builder: (context, child) {
        final inScale = Tween<double>(
          begin: 0.4,
          end: 1.0,
        ).transform(Curves.elasticOut.transform(_in.value));
        final pulse = 1.0 + 0.05 * math.sin(_pulse.value * math.pi);
        final wiggle = 0.06 * math.sin(_pulse.value * math.pi * 2);
        return Transform.rotate(
          angle: wiggle,
          child: Transform.scale(scale: inScale * pulse, child: child),
        );
      },
      child: Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          color: AppColors.brandBlue.withValues(alpha: 0.10),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          widget.emoji.isNotEmpty ? widget.emoji : '\u{1F389}',
          style: const TextStyle(fontSize: 44),
        ),
      ),
    );
  }
}

// ─── Reward chip (gold-ish border) + optional coupon code ────────────────────

class _RewardChip extends StatelessWidget {
  final WelcomePopupData data;

  const _RewardChip({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold, width: 1.2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            data.rewardText,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
            ),
          ),
          if (data.hasCoupon) ...[
            const SizedBox(height: 4),
            Text(
              'Use code ${data.couponCode}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
                color: AppColors.goldInk,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
