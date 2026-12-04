// Navigation helpers for go_router.
//
// Screens in this app are reached two ways: via context.push() (which keeps a
// back stack) and via context.go() (which REPLACES the stack). A plain
// context.pop() in an AppBar back button silently does nothing when the screen
// was reached via go() or is a bottom-nav tab root, because there is no route
// below it to pop. popOrGo() pops when it can and otherwise navigates to a safe
// fallback destination, so back buttons always do something sensible.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

extension PezvoNav on BuildContext {
  /// Pop the current route if there is one below it; otherwise navigate to
  /// [fallback] (typically the relevant dashboard).
  void popOrGo(String fallback) {
    if (canPop()) {
      pop();
    } else {
      go(fallback);
    }
  }
}
