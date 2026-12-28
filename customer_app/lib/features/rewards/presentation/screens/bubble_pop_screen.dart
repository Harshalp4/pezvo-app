import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../../data/engagement.dart';
import '../../domain/reward_texts.dart';

const _gameType = 'bubble_pop';
const _gameDuration = 30; // seconds
const _comboWindow = 1.5; // seconds to keep a combo alive

class BubblePopScreen extends ConsumerStatefulWidget {
  const BubblePopScreen({super.key});

  @override
  ConsumerState<BubblePopScreen> createState() => _BubblePopScreenState();
}

enum _Phase { intro, playing, submitting, done }

enum _Kind { normal, golden, stain }

class _Bubble {
  final int id;
  double x; // 0..1 fraction of width
  double y; // pixels from bottom
  final double radius;
  final double speed;
  final double drift;
  final Color color;
  final _Kind kind;
  bool popped = false;

  _Bubble({
    required this.id,
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.drift,
    required this.color,
    required this.kind,
  });
}

class _PopEffect {
  final double x; // pixels
  final double y; // pixels (from top)
  final double radius;
  final Color color;
  double age = 0;
  _PopEffect(this.x, this.y, this.radius, this.color);
}

class _BubblePopScreenState extends ConsumerState<BubblePopScreen>
    with SingleTickerProviderStateMixin {
  final _rng = Random();
  late Ticker _ticker;
  Duration _lastTick = Duration.zero;

  final List<_Bubble> _bubbles = [];
  final List<_PopEffect> _effects = [];
  int _nextId = 0;
  double _spawnAccumulator = 0;

  _Phase _phase = _Phase.intro;

  int _points = 0; // combo-multiplied score (display)
  int _bubblesPopped = 0; // the score sent to the server
  int _combo = 0;
  double _comboRemaining = 0;
  int _bestCombo = 0;

  int _secondsLeft = _gameDuration;
  double _gameTimeAccumulator = 0;

  String? _resultMessage;
  int _rupeesWon = 0;
  bool _canPlayAgain = false;

  Size _arena = Size.zero;

  static const _bubbleColors = [
    Color(0xFF4FC3F7),
    Color(0xFF4DD0E1),
    Color(0xFF81D4FA),
    Color(0xFFB39DDB),
    Color(0xFF80DEEA),
  ];

  int get _multiplier {
    if (_combo >= 12) return 5;
    if (_combo >= 8) return 4;
    if (_combo >= 5) return 3;
    if (_combo >= 3) return 2;
    return 1;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _startGame() {
    setState(() {
      _phase = _Phase.playing;
      _points = 0;
      _bubblesPopped = 0;
      _combo = 0;
      _comboRemaining = 0;
      _bestCombo = 0;
      _secondsLeft = _gameDuration;
      _bubbles.clear();
      _effects.clear();
      _spawnAccumulator = 0;
      _gameTimeAccumulator = 0;
      _lastTick = Duration.zero;
    });
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (dt <= 0 || _arena == Size.zero) return;

    // Countdown
    _gameTimeAccumulator += dt;
    if (_gameTimeAccumulator >= 1.0) {
      _gameTimeAccumulator -= 1.0;
      _secondsLeft--;
      if (_secondsLeft <= 0) {
        _endGame();
        return;
      }
    }

    // Combo decay
    if (_combo > 0) {
      _comboRemaining -= dt;
      if (_comboRemaining <= 0) _combo = 0;
    }

    // Spawn (ramps up)
    _spawnAccumulator += dt;
    final progress = 1 - (_secondsLeft / _gameDuration);
    final spawnInterval = 0.5 - 0.28 * progress;
    if (_spawnAccumulator >= spawnInterval) {
      _spawnAccumulator = 0;
      _spawnBubble(progress);
    }

    // Move bubbles
    for (final b in _bubbles) {
      b.y += b.speed * dt;
      b.x += sin(elapsed.inMilliseconds / 600 + b.id) * b.drift * dt;
      b.x = b.x.clamp(0.0, 1.0);
    }
    _bubbles.removeWhere((b) => b.popped || b.y - b.radius > _arena.height);

    // Age pop effects
    for (final e in _effects) {
      e.age += dt;
    }
    _effects.removeWhere((e) => e.age > 0.4);

    setState(() {});
  }

  void _spawnBubble(double progress) {
    final roll = _rng.nextDouble();
    final _Kind kind;
    if (roll < 0.20) {
      kind = _Kind.stain;
    } else if (roll < 0.28) {
      kind = _Kind.golden;
    } else {
      kind = _Kind.normal;
    }
    final radius = (24.0 + _rng.nextDouble() * 16) - 4 * progress;
    final baseSpeed = 95 + _rng.nextDouble() * 90 + 70 * progress;
    _bubbles.add(
      _Bubble(
        id: _nextId++,
        x: _rng.nextDouble(),
        y: -radius,
        radius: kind == _Kind.golden ? radius * 0.85 : radius,
        speed: kind == _Kind.golden ? baseSpeed * 1.25 : baseSpeed,
        drift: 0.05 + _rng.nextDouble() * 0.12,
        color: _bubbleColors[_rng.nextInt(_bubbleColors.length)],
        kind: kind,
      ),
    );
  }

  void _pop(_Bubble b) {
    if (b.popped || _phase != _Phase.playing) return;
    b.popped = true;

    // pixel position for the burst effect
    final px = b.x * (_arena.width - b.radius * 2) + b.radius;
    final py = _arena.height - (b.y - b.radius) - b.radius;

    switch (b.kind) {
      case _Kind.stain:
        _combo = 0;
        _comboRemaining = 0;
        _points = (_points - 30).clamp(0, 1 << 30);
        HapticFeedback.heavyImpact();
        _effects.add(_PopEffect(px, py, b.radius, const Color(0xFF6D4C41)));
        break;
      case _Kind.golden:
        _combo++;
        _comboRemaining = _comboWindow;
        _bubblesPopped += 3; // golden counts as 3 toward the score
        _points += 50 * _multiplier;
        HapticFeedback.mediumImpact();
        _effects.add(
          _PopEffect(px, py, b.radius * 1.4, const Color(0xFFFFD54A)),
        );
        break;
      case _Kind.normal:
        _combo++;
        _comboRemaining = _comboWindow;
        _bubblesPopped++;
        _points += 10 * _multiplier;
        HapticFeedback.lightImpact();
        _effects.add(_PopEffect(px, py, b.radius, b.color));
        break;
    }
    if (_combo > _bestCombo) _bestCombo = _combo;
    setState(() {});
  }

  Future<void> _endGame() async {
    _ticker.stop();
    setState(() => _phase = _Phase.submitting);

    final repo = ref.read(rewardsRepositoryProvider);
    final res = await repo.playGame(_gameType, _bubblesPopped);

    if (!mounted) return;
    if (res.isSuccess && res.data != null) {
      _rupeesWon = res.data!.rupeesAwarded;
      _resultMessage = res.data!.message;
      _canPlayAgain = res.data!.canPlayAgain;
      ref.invalidate(gameStatusProvider(_gameType));
      ref.invalidate(rewardsHubProvider);
      ref.invalidate(walletProvider);
      ref.invalidate(rewardsSummaryProvider);
    } else {
      _rupeesWon = 0;
      _resultMessage = res.errorMessage;
      _canPlayAgain = false;
    }
    setState(() => _phase = _Phase.done);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B2A3A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Bubble Pop',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B2A3A), Color(0xFF13405A)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _hudChip('⭐', 'Score', '$_points'),
                    _hudChip('⏱️', 'Time', '${_secondsLeft}s'),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _arena = Size(constraints.maxWidth, constraints.maxHeight);
                    return Stack(
                      children: [
                        // Pop burst effects
                        for (final e in _effects)
                          Positioned(
                            left: e.x - e.radius * (1 + e.age * 3),
                            top: e.y - e.radius * (1 + e.age * 3),
                            child: IgnorePointer(
                              child: Opacity(
                                opacity: (1 - e.age / 0.4).clamp(0.0, 1.0),
                                child: Container(
                                  width: e.radius * 2 * (1 + e.age * 3),
                                  height: e.radius * 2 * (1 + e.age * 3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: e.color.withOpacity(0.8),
                                      width: 3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Bubbles
                        for (final b in _bubbles)
                          Positioned(
                            left: b.x * (_arena.width - b.radius * 2),
                            bottom: b.y - b.radius,
                            child: GestureDetector(
                              onTapDown: (_) => _pop(b),
                              child: _BubbleWidget(
                                radius: b.radius,
                                color: b.color,
                                kind: b.kind,
                              ),
                            ),
                          ),

                        // Combo badge (center-top)
                        if (_combo >= 3 && _phase == _Phase.playing)
                          Align(
                            alignment: const Alignment(0, -0.7),
                            child: _ComboBadge(
                              combo: _combo,
                              multiplier: _multiplier,
                            ),
                          ),

                        if (_phase == _Phase.intro) _introOverlay(),
                        if (_phase == _Phase.submitting) _submittingOverlay(),
                        if (_phase == _Phase.done) _doneOverlay(),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hudChip(String emoji, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: TextStyle(
              color: Colors.white.withOpacity(0.7),
              fontSize: 13,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _introOverlay() {
    final statusAsync = ref.watch(gameStatusProvider(_gameType));
    return _overlay(
      child: statusAsync.when(
        loading: () => const CircularProgressIndicator(color: Colors.white),
        error: (_, __) => _introContent(canPlay: true, playsLeft: 3),
        data:
            (s) => _introContent(
              canPlay: s?.canPlay ?? true,
              playsLeft: s == null ? 3 : (s.maxPlaysPerDay - s.playsToday),
            ),
      ),
    );
  }

  Widget _introContent({required bool canPlay, required int playsLeft}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('\u{1FAE7}', style: TextStyle(fontSize: 64)),
        const SizedBox(height: 12),
        const Text(
          'Pop & Combo!',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Pop bubbles fast to build a COMBO (x2…x5)!\n'
          '⭐ Gold bubbles = big bonus  ·  \u{26A0}\u{FE0F} Stains break your combo.\n'
          '${winTextFor(ref)}',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withOpacity(0.75),
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 20),
        if (canPlay)
          _bigButton('START', _startGame)
        else
          Column(
            children: const [
              Icon(Icons.lock_clock_rounded, color: Colors.white54, size: 32),
              SizedBox(height: 8),
              Text(
                'Come back tomorrow for more plays!',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Text(
          'Plays left today: ${playsLeft < 0 ? 0 : playsLeft}',
          style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12),
        ),
      ],
    );
  }

  Widget _submittingOverlay() =>
      _overlay(child: const CircularProgressIndicator(color: Colors.white));

  Widget _doneOverlay() {
    return _overlay(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _rupeesWon > 0 ? '\u{1F389}' : '\u{1F9FC}',
            style: const TextStyle(fontSize: 64),
          ),
          const SizedBox(height: 8),
          Text(
            '$_points points!',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$_bubblesPopped bubbles · best combo x$_bestCombo',
            style: TextStyle(
              color: Colors.white.withOpacity(0.7),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          if (_rupeesWon > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                '+₹$_rupeesWon Pezvo Cash',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ),
          if (_resultMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _resultMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withOpacity(0.7)),
            ),
          ],
          const SizedBox(height: 20),
          if (_canPlayAgain) _bigButton('PLAY AGAIN', _startGame),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done', style: TextStyle(color: Colors.white70)),
          ),
        ],
      ),
    );
  }

  Widget _overlay({required Widget child}) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.55),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: child,
      ),
    );
  }

  Widget _bigButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF4FC3F7), Color(0xFF0288D1)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0288D1).withOpacity(0.5),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 16,
            letterSpacing: 1,
          ),
        ),
      ),
    );
  }
}

class _ComboBadge extends StatelessWidget {
  final int combo;
  final int multiplier;
  const _ComboBadge({required this.combo, required this.multiplier});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF6B35), Color(0xFFF7931E)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF6B35).withOpacity(0.5),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Text(
        'COMBO x$multiplier  ($combo)',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: 16,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _BubbleWidget extends StatelessWidget {
  final double radius;
  final Color color;
  final _Kind kind;
  const _BubbleWidget({
    required this.radius,
    required this.color,
    required this.kind,
  });

  @override
  Widget build(BuildContext context) {
    if (kind == _Kind.stain) {
      return Container(
        width: radius * 2,
        height: radius * 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.3, -0.3),
            colors: [Color(0xFF6D4C41), Color(0xFF3E2723)],
          ),
          border: Border.all(color: const Color(0xFF8D6E63), width: 1.5),
        ),
        child: const Center(
          child: Text('\u{26A0}\u{FE0F}', style: TextStyle(fontSize: 18)),
        ),
      );
    }
    if (kind == _Kind.golden) {
      return Container(
        width: radius * 2,
        height: radius * 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.4, -0.4),
            colors: [Color(0xFFFFF59D), Color(0xFFFFD54A), Color(0xFFFFB300)],
            stops: [0.0, 0.5, 1.0],
          ),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFFD54A).withOpacity(0.7),
              blurRadius: 10,
              spreadRadius: 1,
            ),
          ],
        ),
        child: const Center(child: Text('⭐', style: TextStyle(fontSize: 16))),
      );
    }
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.4, -0.4),
          colors: [
            Colors.white.withOpacity(0.9),
            color.withOpacity(0.55),
            color.withOpacity(0.25),
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.5), width: 1.5),
      ),
      child: Align(
        alignment: const Alignment(-0.35, -0.35),
        child: Container(
          width: radius * 0.45,
          height: radius * 0.45,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withOpacity(0.7),
          ),
        ),
      ),
    );
  }
}
