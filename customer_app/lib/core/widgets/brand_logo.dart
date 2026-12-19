import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
