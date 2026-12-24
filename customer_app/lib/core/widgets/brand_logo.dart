import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';

/// The Pezvo logo. Shows the logo uploaded in admin (Settings → Brand logo)
/// when there is one, otherwise the logo built into the app. The built-in
/// logo also shows while the uploaded one loads, offline, or if it fails.
class BrandLogo extends ConsumerWidget {
  const BrandLogo({super.key, this.width, this.height, this.fit = BoxFit.contain});

  static const asset = 'assets/logo/pezvo_logo.png';

  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(appConfigProvider.select((c) => c.brandLogoUrl));
    final builtIn = Image.asset(
      asset,
      width: width,
      height: height,
      fit: fit,
      semanticLabel: 'Pezvo',
    );
    if (url == null) return builtIn;
    return Semantics(
      label: 'Pezvo',
      image: true,
      child: CachedNetworkImage(
        imageUrl: url,
        width: width,
        height: height,
        fit: fit,
        fadeInDuration: Duration.zero,
        placeholder: (_, _) => builtIn,
        errorWidget: (_, _, _) => builtIn,
      ),
    );
  }
}

/// The brand header: white-and-gold PEZVO logo with the tagline on a
/// deep-teal band. Used at the top of sign-in, splash, OTP and About.
///
/// Uses the logo built into the app (the uploaded admin logo has a white
/// background, which would show as a box on the teal).
class BrandBand extends StatelessWidget {
  const BrandBand({
    super.key,
    this.logoWidth = 160,
    this.padding = const EdgeInsets.fromLTRB(16, 18, 16, 16),
    this.radius = BorderRadius.zero,
    this.showTagline = true,
  });

  static const reverseAsset = 'assets/logo/pezvo_logo_reverse.png';
  static const tagline = 'Confidence in Every Fold.';

  final double logoWidth;
  final EdgeInsets padding;
  final BorderRadius radius;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: ColoredBox(
        color: AppColors.primary,
        child: Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                reverseAsset,
                width: logoWidth,
                fit: BoxFit.contain,
                semanticLabel: 'Pezvo',
              ),
              if (showTagline) ...[
                const SizedBox(height: 6),
                const Text(
                  tagline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFFE2B877),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
