import 'package:flutter/material.dart';

/// Each authentication state has its own locally bundled, branded artwork.
enum ConciergeStage {
  welcome('assets/auth/concierge-branded-welcome.png'),
  email('assets/auth/concierge-branded-email.png'),
  code('assets/auth/concierge-branded-code.png'),
  success('assets/auth/concierge-branded-success.png');

  const ConciergeStage(this.assetPath);
  final String assetPath;
}

/// Still-pose transitions, not video. Never crop the bag, hands or uniform logo.
class ConciergeHero extends StatelessWidget {
  const ConciergeHero({super.key, required this.stage, this.paused = false});
  final ConciergeStage stage;
  final bool paused;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedSwitcher(
      duration: Duration(
        milliseconds:
            MediaQuery.disableAnimationsOf(context) || paused ? 0 : 320,
      ),
      child: SizedBox.expand(
        key: ValueKey(stage),
        child: Image.asset(
          stage.assetPath,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}
