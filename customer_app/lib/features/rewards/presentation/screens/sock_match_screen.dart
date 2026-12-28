import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../../data/engagement.dart';
import '../../domain/reward_texts.dart';

const _gameType = 'sock_match';
const _gameDuration = 30; // seconds

// 8 laundry-themed pairs for a 4x4 grid
const _icons = [
  '\u{1F9E6}',
  '\u{1F455}',
  '\u{1F456}',
  '\u{1F9E3}',
  '\u{1F457}',
  '\u{1F451}',
  '\u{1F9E4}',
  '\u{1F45A}',
];

class SockMatchScreen extends ConsumerStatefulWidget {
  const SockMatchScreen({super.key});

  @override
  ConsumerState<SockMatchScreen> createState() => _SockMatchScreenState();
}

enum _Phase { intro, playing, submitting, done }

class _Card {
  final int id;
  final String icon;
  bool flipped = false;
  bool matched = false;
  _Card(this.id, this.icon);
}

class _SockMatchScreenState extends ConsumerState<SockMatchScreen> {
  _Phase _phase = _Phase.intro;
  List<_Card> _cards = [];
  int? _firstIndex;
  bool _busy = false;
  int _moves = 0;
  int _matchedPairs = 0;
  int _secondsLeft = _gameDuration;
  Timer? _timer;

  int _rupeesWon = 0;
  String? _resultMessage;
  bool _canPlayAgain = false;

  static const _pairs = 8;

  void _startGame() {
    final deck = <_Card>[];
    var id = 0;
    for (final icon in _icons) {
      deck.add(_Card(id++, icon));
      deck.add(_Card(id++, icon));
    }
    deck.shuffle();
    setState(() {
      _cards = deck;
      _firstIndex = null;
      _busy = false;
      _moves = 0;
      _matchedPairs = 0;
      _secondsLeft = _gameDuration;
      _phase = _Phase.playing;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) _endGame();
    });
  }

  void _onCardTap(int index) {
    if (_busy || _phase != _Phase.playing) return;
    final card = _cards[index];
    if (card.flipped || card.matched) return;

    HapticFeedback.selectionClick();
    setState(() => card.flipped = true);

    if (_firstIndex == null) {
      _firstIndex = index;
      return;
    }

    // Second card flipped
    _moves++;
    final first = _cards[_firstIndex!];
    if (first.icon == card.icon) {
      // Match
      setState(() {
        first.matched = true;
        card.matched = true;
        _matchedPairs++;
        _firstIndex = null;
      });
      HapticFeedback.lightImpact();
      if (_matchedPairs == _pairs) _endGame();
    } else {
      // No match — flip both back after a beat
      _busy = true;
      final firstIdx = _firstIndex!;
      _firstIndex = null;
      Future.delayed(const Duration(milliseconds: 800), () {
        if (!mounted) return;
        setState(() {
          _cards[firstIdx].flipped = false;
          card.flipped = false;
          _busy = false;
        });
      });
    }
  }

  int _computeScore() {
    // Reward scales with pairs matched within the time limit.
    // All 8 pairs = 100 = the most one play can win (server decides the ₹).
    return ((_matchedPairs / _pairs) * 100).round().clamp(0, 100);
  }

  Future<void> _endGame() async {
    if (_phase == _Phase.submitting || _phase == _Phase.done) return;
    _timer?.cancel();
    setState(() => _phase = _Phase.submitting);
    final score = _computeScore();

    final repo = ref.read(rewardsRepositoryProvider);
    final res = await repo.playGame(_gameType, score);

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
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF2A1A05),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Sock Match',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2A1A05), Color(0xFF4A2F08)],
          ),
        ),
        child: SafeArea(
          child: switch (_phase) {
            _Phase.intro => _introView(),
            _Phase.playing => _gameView(),
            _Phase.submitting => _gameView(),
            _Phase.done => _doneView(),
          },
        ),
      ),
    );
  }

  Widget _introView() {
    final statusAsync = ref.watch(gameStatusProvider(_gameType));
    return Center(
      child: statusAsync.when(
        loading: () => const CircularProgressIndicator(color: Colors.white),
        error: (_, __) => _introContent(true, 3),
        data:
            (s) => _introContent(
              s?.canPlay ?? true,
              s == null ? 3 : (s.maxPlaysPerDay - s.playsToday),
            ),
      ),
    );
  }

  Widget _introContent(bool canPlay, int playsLeft) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('\u{1F9E6}', style: TextStyle(fontSize: 64)),
          const SizedBox(height: 12),
          const Text(
            'Match the Pairs!',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Match as many laundry pairs as you can\nin ${_gameDuration} seconds. More pairs = more Pezvo Cash!\n${winTextFor(ref)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withOpacity(0.75),
              fontSize: 14,
              height: 1.4,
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
                  'Come back tomorrow!',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Text(
            'Plays left today: ${playsLeft < 0 ? 0 : playsLeft}',
            style: TextStyle(
              color: Colors.white.withOpacity(0.5),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gameView() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _hudChip('Pairs', '$_matchedPairs/$_pairs'),
              _hudChip('Moves', '$_moves'),
              _hudChip('Time', '${_secondsLeft}s'),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _cards.length,
              itemBuilder: (context, i) => _cardWidget(i),
            ),
          ),
        ),
        if (_phase == _Phase.submitting)
          const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(color: Colors.white),
          ),
      ],
    );
  }

  Widget _cardWidget(int index) {
    final card = _cards[index];
    final showFace = card.flipped || card.matched;
    return GestureDetector(
      onTap: () => _onCardTap(index),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder:
            (child, anim) => ScaleTransition(scale: anim, child: child),
        child:
            showFace
                ? Container(
                  key: const ValueKey('face'),
                  decoration: BoxDecoration(
                    color:
                        card.matched ? const Color(0xFF2E7D32) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      card.icon,
                      style: const TextStyle(fontSize: 32),
                    ),
                  ),
                )
                : Container(
                  key: const ValueKey('back'),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFB74D), Color(0xFFF57C00)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Text('\u{1F9FA}', style: TextStyle(fontSize: 28)),
                  ),
                ),
      ),
    );
  }

  Widget _hudChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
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

  Widget _doneView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _rupeesWon > 0 ? '\u{1F389}' : '\u{1F9E6}',
              style: const TextStyle(fontSize: 64),
            ),
            const SizedBox(height: 8),
            Text(
              'Matched $_matchedPairs / $_pairs pairs!',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            if (_rupeesWon > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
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
              child: const Text(
                'Done',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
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
            colors: [Color(0xFFFFB74D), Color(0xFFF57C00)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFF57C00).withOpacity(0.5),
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
