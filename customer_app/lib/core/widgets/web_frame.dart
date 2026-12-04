import 'package:flutter/material.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';

/// Web only: on screens wider than a phone, the app sits in a centred
/// phone-width column on a soft teal backdrop, so layouts built for mobile
/// keep their proportions. On phones it changes nothing.
class WebFrame extends StatelessWidget {
  const WebFrame({super.key, required this.child});
  final Widget child;

  static const maxWidth = 480.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth + 40) return child;
    return ColoredBox(
      color: AppColors.primary.withValues(alpha: .08),
      child: Center(
        child: Container(
          width: maxWidth,
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .12),
                blurRadius: 30,
              ),
            ],
          ),
          child: ClipRect(
            // Children measure themselves against the column, not the window.
            child: MediaQuery(
              data: media.copyWith(size: Size(maxWidth, media.size.height)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
