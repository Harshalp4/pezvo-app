import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/home_provider.dart';
import 'banner_card.dart';

/// Top-of-home banner carousel (slot "top"). Shows only banners that the
/// server says are live right now; when there are none it takes no space.
/// Images come from admin uploads; the title is the fallback, never an
/// invented offer.
class PromoCarousel extends ConsumerStatefulWidget {
  const PromoCarousel({super.key});

  @override
  ConsumerState<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends ConsumerState<PromoCarousel> {
  final PageController _controller = PageController(viewportFraction: 0.92);
  int _current = 0;
  Timer? _autoScroll;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _autoScroll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _count < 2 || !_controller.hasClients) return;
      final next = (_current + 1) % _count;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banners =
        (ref.watch(bannersProvider).valueOrNull ?? const [])
            .where((b) => b.slot == 'top')
            .toList();
    _count = banners.length;
    if (banners.isEmpty) return const SizedBox.shrink();
    if (_current >= banners.length) _current = 0;

    final width = MediaQuery.sizeOf(context).width;
    final cardHeight = (width * 0.92 - 8) / 2; // 2:1 at the page fraction

    return BannerResumeRefresher(
      child: Column(
        children: [
          const SizedBox(height: 4),
          SizedBox(
            height: cardHeight,
            child: PageView.builder(
              controller: _controller,
              itemCount: banners.length,
              onPageChanged: (i) => setState(() => _current = i),
              itemBuilder:
                  (context, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: BannerCard(banner: banners[i], aspectRatio: 2),
                  ),
            ),
          ),
          if (banners.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(banners.length, (i) {
                final active = i == _current;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: active ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: bannerDotColor(context, active),
                    borderRadius: BorderRadius.circular(10),
                  ),
                );
              }),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
