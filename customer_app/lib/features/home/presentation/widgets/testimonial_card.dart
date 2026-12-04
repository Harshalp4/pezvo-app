import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class TestimonialCard extends ConsumerStatefulWidget {
  const TestimonialCard({super.key});

  @override
  ConsumerState<TestimonialCard> createState() => _TestimonialCardState();
}

class _TestimonialCardState extends ConsumerState<TestimonialCard> {
  int _current = 0;
  Timer? _timer;

  static const _fallbackReviews = [
    _Review(
      name: 'Sneha Patil',
      location: 'Vashi, Navi Mumbai',
      text:
          'Switched from my local dhobi to Pezvo 3 months ago. The quality is night and day. My husband\'s formal shirts look brand new every time!',
      rating: 5,
      avatarColor: Color(0xFF1B4D3E),
    ),
    _Review(
      name: 'Rahul Sharma',
      location: 'Kharghar, Navi Mumbai',
      text:
          'Amazing 24h delivery! I book in the morning and get my clothes back next day. Perfect for my work shirts. Highly recommend!',
      rating: 5,
      avatarColor: Color(0xFF8B5CF6),
    ),
    _Review(
      name: 'Priya Desai',
      location: 'Panvel, Navi Mumbai',
      text:
          'My silk sarees came back looking brand new. The dry cleaning quality is premium and prices are very reasonable. Love the coin rewards too!',
      rating: 5,
      avatarColor: Color(0xFFFF6B35),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted) return;
      final reviews = _getReviews();
      if (reviews.isEmpty) return;
      setState(() => _current = (_current + 1) % reviews.length);
    });
  }

  List<_Review> _getReviews() {
    final dbReviews = ref.read(appConfigProvider).testimonials;
    if (dbReviews.isNotEmpty) {
      return dbReviews.map((item) {
        final map = item as Map<String, dynamic>;
        final name = map['name'] as String? ?? '';
        final colorHex = (map['color'] as String? ?? '#1B4D3E').replaceFirst(
          '#',
          '',
        );
        return _Review(
          name: name,
          location: map['location'] as String? ?? '',
          text: map['text'] as String? ?? '',
          rating: (map['rating'] as num?)?.toInt() ?? 5,
          avatarColor: Color(int.parse('FF$colorHex', radix: 16)),
        );
      }).toList();
    }
    return _fallbackReviews;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reviews = _getReviews();
    if (reviews.isEmpty) return const SizedBox.shrink();
    final review = reviews[_current % reviews.length];
    final initials =
        review.name
            .split(' ')
            .map((w) => w.isNotEmpty ? w[0] : '')
            .take(2)
            .join()
            .toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'What Customers Say',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: context.colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: Container(
            key: ValueKey(_current),
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.colors.border, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.03),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: List.generate(
                    review.rating,
                    (_) => const Icon(
                      Icons.star_rounded,
                      size: 16,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '"${review.text}"',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textSecondary,
                    height: 1.6,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: review.avatarColor.withOpacity(0.15),
                      ),
                      child: Center(
                        child: Text(
                          initials,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: review.avatarColor,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          review.name,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        Text(
                          review.location,
                          style: TextStyle(
                            fontSize: 10,
                            color: context.colors.textHint,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      children: List.generate(
                        reviews.length,
                        (i) => Container(
                          width: i == _current % reviews.length ? 12 : 5,
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color:
                                i == _current % reviews.length
                                    ? context.colors.primary
                                    : context.colors.border,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Review {
  final String name;
  final String location;
  final String text;
  final int rating;
  final Color avatarColor;

  const _Review({
    required this.name,
    required this.location,
    required this.text,
    required this.rating,
    required this.avatarColor,
  });
}
