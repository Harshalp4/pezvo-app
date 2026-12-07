import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/home_repository.dart';
import '../providers/home_provider.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';

/// App screens a banner is allowed to open. Mirrors BannerPolicy.AppRoutes on
/// the server; anything else coming from the API is ignored, never pushed.
const Set<String> kBannerRoutes = {
  '/order/services',
  '/home/services',
  '/home/orders',
  '/home/rewards',
  '/home/savings',
  '/profile/refer',
  '/profile/student-verify',
  '/profile/support',
};

/// Batches banner views/taps and posts them a few seconds later. One view per
/// banner per app session; taps always count.
class BannerEvents {
  BannerEvents._();
  static final BannerEvents instance = BannerEvents._();

  final Set<String> _viewed = {};
  final List<Map<String, dynamic>> _pending = [];
  Timer? _flush;
  HomeRepository? _repo;

  void attach(HomeRepository repo) => _repo = repo;

  void view(String bannerId) {
    if (bannerId.isEmpty || !_viewed.add(bannerId)) return;
    _queue(bannerId, 'view');
  }

  void click(String bannerId) {
    if (bannerId.isEmpty) return;
    _queue(bannerId, 'click');
  }

  void _queue(String id, String type) {
    _pending.add({'bannerId': id, 'type': type, 'count': 1, 'surface': 'app'});
    _flush ??= Timer(const Duration(seconds: 3), _send);
  }

  void _send() {
    _flush = null;
    final batch = List<Map<String, dynamic>>.from(_pending);
    _pending.clear();
    _repo?.postBannerEvents(batch);
  }
}

/// Opens the banner's destination safely and records the tap.
void openBanner(BuildContext context, WidgetRef ref, BannerItem banner) {
  BannerEvents.instance.attach(ref.read(homeRepositoryProvider));
  BannerEvents.instance.click(banner.id);
  final promo = banner.promoCode;
  if (promo != null && promo.isNotEmpty) {
    ref.read(createOrderFlowProvider.notifier).setCouponCode(promo);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$promo applied to your next booking'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'Offers',
          onPressed: () => context.push('/offers'),
        ),
      ),
    );
  }
  final value = banner.actionValue?.trim();
  switch (banner.actionType) {
    case 'route':
      if (value != null && kBannerRoutes.contains(value)) {
        // Bottom-tab screens are switched to, not pushed on top of Home.
        const tabs = {'/home/services', '/home/orders', '/home/rewards'};
        tabs.contains(value) ? context.go(value) : context.push(value);
      }
      break;
    case 'url':
      final uri = value == null ? null : Uri.tryParse(value);
      if (uri != null && uri.scheme == 'https') {
        launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      break;
    default:
      break;
  }
}

/// One banner rendered as an image (with shimmer while loading) and a
/// brand-gradient card carrying the title when there is no image or it fails.
class BannerCard extends ConsumerWidget {
  final BannerItem banner;

  /// Width / height, e.g. 2 for the carousel, 3 for the wide card, 5 for the strip.
  final double aspectRatio;

  /// Prefer the wide (3:1) image when available.
  final bool preferWide;
  final double radius;

  const BannerCard({
    super.key,
    required this.banner,
    required this.aspectRatio,
    this.preferWide = false,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    BannerEvents.instance.attach(ref.read(homeRepositoryProvider));
    BannerEvents.instance.view(banner.id);

    final url =
        preferWide ? (banner.wideImageUrl ?? banner.imageUrl) : banner.imageUrl;
    final kind = preferWide && banner.wideImageUrl != null ? 'wide' : 'main';

    return Semantics(
      button: banner.actionType != 'none',
      label: '${banner.title}. ${banner.subtitle}',
      child: GestureDetector(
        onTap: () => openBanner(context, ref, banner),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child:
                url == null || url.isEmpty
                    ? _Fallback(banner: banner, compact: aspectRatio >= 4)
                    : Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: url,
                          cacheKey: '${banner.id}:${banner.version}:$kind',
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 200),
                          placeholder: (_, __) => _Shimmer(banner: banner),
                          errorWidget:
                              (_, __, ___) => _Fallback(
                                banner: banner,
                                compact: aspectRatio >= 4,
                              ),
                        ),
                        if (banner.mediaType == 'video')
                          const Positioned(
                            right: 10,
                            bottom: 10,
                            child: _PlayBadge(),
                          ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }
}

class _Shimmer extends StatelessWidget {
  final BannerItem banner;
  const _Shimmer({required this.banner});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Shimmer.fromColors(
      baseColor: isDark ? const Color(0xFF1E2A44) : const Color(0xFFE6EAF3),
      highlightColor:
          isDark ? const Color(0xFF2A3A5C) : const Color(0xFFF5F7FB),
      child: Container(color: Colors.white),
    );
  }
}

/// Title on the banner's own gradient. Used while there is no image, when the
/// image fails, and by older banners that were created without media.
class _Fallback extends StatelessWidget {
  final BannerItem banner;
  final bool compact;
  const _Fallback({required this.banner, required this.compact});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [banner.startColor, banner.endColor],
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 8 : 14),
      child: Row(
        children: [
          if (banner.emoji != null && banner.emoji!.isNotEmpty) ...[
            Text(banner.emoji!, style: TextStyle(fontSize: compact ? 20 : 28)),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  banner.title,
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 14 : 18,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                if (banner.subtitle.isNotEmpty && !compact) ...[
                  const SizedBox(height: 4),
                  Text(
                    banner.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (banner.actionType != 'none')
            Icon(
              Icons.arrow_forward_rounded,
              color: Colors.white,
              size: compact ? 18 : 22,
            ),
        ],
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.play_arrow_rounded, color: Colors.white, size: 14),
          SizedBox(width: 2),
          Text('Video', style: TextStyle(color: Colors.white, fontSize: 10)),
        ],
      ),
    );
  }
}

/// A single-banner slot on the home page ("mid" wide card or "strip" bar).
/// Renders nothing when no banner is live for that slot, so the page looks
/// exactly like today until admin schedules one.
class HomeBannerSlot extends ConsumerWidget {
  final String slot;
  const HomeBannerSlot({super.key, required this.slot});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banners = ref.watch(bannersProvider).valueOrNull ?? const [];
    final banner = banners.where((b) => b.slot == slot).firstOrNull;
    if (banner == null) return const SizedBox.shrink();
    final isStrip = slot == 'strip';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: BannerCard(
        banner: banner,
        aspectRatio: isStrip ? 5 : 3,
        preferWide: !isStrip,
        radius: isStrip ? 14 : 18,
      ),
    );
  }
}

/// Re-fetches banners when the app comes back to the foreground, so an
/// expired banner disappears without the customer pulling to refresh.
class BannerResumeRefresher extends ConsumerStatefulWidget {
  final Widget child;
  const BannerResumeRefresher({super.key, required this.child});

  @override
  ConsumerState<BannerResumeRefresher> createState() =>
      _BannerResumeRefresherState();
}

class _BannerResumeRefresherState extends ConsumerState<BannerResumeRefresher>
    with WidgetsBindingObserver {
  DateTime _lastRefresh = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (DateTime.now().difference(_lastRefresh) < const Duration(seconds: 30))
      return;
    _lastRefresh = DateTime.now();
    ref.invalidate(bannersProvider);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

extension on Iterable<BannerItem> {
  BannerItem? get firstOrNull => isEmpty ? null : first;
}

/// Colour helper kept here so the carousel and slots share one dot style.
Color bannerDotColor(BuildContext context, bool active) =>
    active ? context.colors.brandBlue : context.colors.divider;
