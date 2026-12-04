import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

/// Round "G" icon button rendered by Google Identity Services.
Widget googleWebButton() => SizedBox(
  width: 56,
  height: 56,
  child: Center(
    child: web.renderButton(
      configuration: web.GSIButtonConfiguration(
        type: web.GSIButtonType.icon,
        shape: web.GSIButtonShape.pill,
        size: web.GSIButtonSize.large,
        theme: web.GSIButtonTheme.outline,
      ),
    ),
  ),
);
