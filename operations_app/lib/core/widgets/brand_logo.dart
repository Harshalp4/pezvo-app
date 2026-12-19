import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_operations/core/config/api_env.dart';
import 'package:pezvo_operations/core/services/app_update_gate.dart';

/// Logo uploaded in admin (Settings → Brand logo) as a full URL, or null to
/// use the logo built into the app.
final brandLogoUrlProvider = Provider<String?>((ref) {
  final raw = ref.watch(opsConfigProvider).valueOrNull?['brand_logo_url']?.trim();
  if (raw == null || raw.isEmpty) return null;
  return raw.startsWith('http') ? raw : '${ApiEnv.baseUrl}$raw';
});

/// The Pezvo logo: the admin-uploaded one when set, otherwise (and while it
/// loads, offline, or on error) the logo built into the app.
class BrandLogo extends ConsumerWidget {
  const BrandLogo({super.key, this.width, this.height});

  static const asset = 'assets/logo/pezvo_logo.png';

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(brandLogoUrlProvider);
    final builtIn = Image.asset(asset,
        width: width, height: height, fit: BoxFit.contain, semanticLabel: 'Pezvo');
    if (url == null) return builtIn;
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: BoxFit.contain,
      fadeInDuration: Duration.zero,
      placeholder: (_, _) => builtIn,
      errorWidget: (_, _, _) => builtIn,
    );
  }
}
