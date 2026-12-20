import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/verify_tags_screen.dart'
    show ScanNoteBanner;
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/scan_cues.dart';

/// One scanner screen for both after-cleaning checks: the shop's "Pack
/// check" before Ready and the rider's "Hand over" at the door. The camera
/// stays open; each tag ticks off with a beep. A tag from another order
/// gets a loud buzz and a red banner.
///
/// Pops `true` once [onFinish] succeeded or the rider skipped (optional
/// check only), `false` when they backed out.
class GarmentCheckScreen extends ConsumerStatefulWidget {
  final CheckWording wording;
  final Future<CheckList> Function() load;
  final Future<CheckScanResult> Function(String code) scan;
  final CheckGate Function(CheckList list) gateOf;

  /// Main button once everything is scanned, e.g. "All packed — Mark Ready".
  final String finishLabel;

  /// The action behind the main button. Throw to show the error and stay.
  final Future<void> Function() onFinish;

  /// Shown under the main button for an optional check.
  final String skipLabel;

  /// Already-fetched list, so the screen opens without a second load.
  final CheckList? initial;

  /// Tests swap the camera for a plain field.
  @visibleForTesting
  final Widget Function(Future<void> Function(String code) onCode)?
  scannerBuilder;

  const GarmentCheckScreen({
    super.key,
    required this.wording,
    required this.load,
    required this.scan,
    required this.gateOf,
    required this.finishLabel,
    required this.onFinish,
    this.skipLabel = 'Continue without scanning',
    this.initial,
    this.scannerBuilder,
  });

  @override
  ConsumerState<GarmentCheckScreen> createState() => _GarmentCheckScreenState();
}

class _GarmentCheckScreenState extends ConsumerState<GarmentCheckScreen> {
  CheckList? _list;
  String? _loadError;
  ScanNote? _note;
  String? _wrongOrder;
  bool _flash = false;
  Timer? _flashTimer;
  bool _finishing = false;
  String? _finishError;

  CheckWording get _w => widget.wording;

  @override
  void initState() {
    super.initState();
    _list = widget.initial;
    if (_list == null) _load();
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final l = await widget.load();
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) {
        setState(
          () => _loadError = apiErrorMessage(
            e,
            fallback: 'Could not load the garments. Check your internet.',
          ),
        );
      }
    }
  }

  void _show(ScanNote n, {bool wrongOrder = false}) {
    ScanCues.play(n.tone, loud: wrongOrder);
    if (!mounted) return;
    setState(() {
      _wrongOrder = wrongOrder ? n.message : null;
      _note = wrongOrder ? null : n;
    });
    if (n.tone == ScanTone.ok) {
      _flashTimer?.cancel();
      setState(() => _flash = true);
      _flashTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _flash = false);
      });
    }
  }

  Future<void> _onCode(String code) async {
    if (_finishing) return;
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      _show(
        const ScanNote(
          ScanTone.problem,
          'Offline. Reconnect, then scan this tag again.',
        ),
      );
      return;
    }
    final dup = _list?.alreadyDone(code);
    if (dup != null) {
      _show(
        ScanNote(
          ScanTone.info,
          'Already ${_w.doneWord}: ${dup.pieceCode} · ${dup.name}',
        ),
      );
      return;
    }
    try {
      final r = await widget.scan(code);
      if (!mounted) return;
      final l = _list;
      if (l != null) setState(() => _list = l.withScan(r));
      _show(_w.noteFor(r), wrongOrder: r.wrongOrder);
    } catch (e) {
      _show(
        ScanNote(
          ScanTone.problem,
          '${apiErrorMessage(e, fallback: 'Could not check this tag.')} Scan it again.',
        ),
      );
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() {
      _finishing = true;
      _finishError = null;
    });
    try {
      await widget.onFinish();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _finishError = apiErrorMessage(
          e,
          fallback: 'Could not save. Check your internet and try again.',
        );
      });
      // The server may know of scans this screen missed (or the reverse).
      unawaited(_reloadQuietly());
    }
  }

  Future<void> _reloadQuietly() async {
    try {
      final l = await widget.load();
      if (mounted) setState(() => _list = l);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    final number = l?.orderNumber ?? '';
    return PopScope(
      canPop: !_finishing,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          title: Text(number.isEmpty ? _w.title : '${_w.title} · #$number'),
        ),
        body: Stack(
          children: [
            Column(
              children: [
                const OfflineBanner(),
                if (_wrongOrder != null)
                  _WrongOrderBanner(
                    message: _wrongOrder!,
                    onClose: () => setState(() => _wrongOrder = null),
                  ),
                Expanded(child: _body(l)),
              ],
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _flash ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: ColoredBox(
                    color: AppColors.green.withValues(alpha: .18),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: l == null ? null : _actions(l),
      ),
    );
  }

  Widget _body(CheckList? l) {
    final gate = l == null ? CheckGate.required : widget.gateOf(l);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            if (l == null && _loadError != null)
              _Problem(message: _loadError!, onRetry: _load)
            else if (l == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              )
            else if (gate == CheckGate.none)
              const _Problem(
                message: 'No garment tags on this order. Nothing to scan.',
              )
            else ...[
              widget.scannerBuilder?.call(_onCode) ??
                  CodeScannerView(
                    onCode: _onCode,
                    height: 220,
                    hint: 'Scan each garment tag. It beeps for every one.',
                  ),
              const SizedBox(height: 12),
              if (_note != null) ...[
                ScanNoteBanner(note: _note!),
                const SizedBox(height: 12),
              ],
              _ProgressHeader(list: l, wording: _w),
              if (l.todo.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('STILL TO SCAN (${l.todo.length})'),
                ...l.todo.map((p) => _PieceRow(p)),
              ],
              if (l.scanned.isNotEmpty) ...[
                const SizedBox(height: 12),
                _section('${_w.doneWord.toUpperCase()} (${l.scanned.length})'),
                ...l.scanned.map((p) => _PieceRow(p)),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _actions(CheckList l) {
    final gate = widget.gateOf(l);
    final canFinish = canFinishCheck(l, gate);
    final canSkip = canSkipCheck(l, gate);
    final finishText = _finishing
        ? 'Please wait…'
        : canFinish
        ? widget.finishLabel
        : 'Scan all tags to continue (${l.remaining} left)';
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_finishError != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.red.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _finishError!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  height: 58,
                  child: ElevatedButton.icon(
                    onPressed: canFinish && !_finishing ? _finish : null,
                    icon: _finishing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            canFinish ? Icons.check_circle : Icons.lock_outline,
                            size: 22,
                          ),
                    label: Text(
                      finishText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.border,
                      disabledForegroundColor: AppColors.textSecondary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                if (canSkip) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: _finishing
                          ? null
                          : () => Navigator.of(context).pop(true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.primary),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        widget.skipLabel,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );
}

class _WrongOrderBanner extends StatelessWidget {
  final String message;
  final VoidCallback onClose;
  const _WrongOrderBanner({required this.message, required this.onClose});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.red,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(
        children: [
          const Icon(Icons.dangerous_outlined, color: Colors.white, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: 1.3,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: onClose,
          ),
        ],
      ),
    ),
  );
}

class _ProgressHeader extends StatelessWidget {
  final CheckList list;
  final CheckWording wording;
  const _ProgressHeader({required this.list, required this.wording});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: list.allDone ? AppColors.green : AppColors.border,
        width: list.allDone ? 2 : 1,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                wording.progress(list.done, list.total),
                style: TextStyle(
                  color: list.allDone ? AppColors.green : AppColors.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (!list.allDone)
              Text(
                '${list.remaining} to go',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: list.fraction,
          minHeight: 10,
          color: AppColors.green,
          backgroundColor: AppColors.border,
          borderRadius: BorderRadius.circular(8),
        ),
      ],
    ),
  );
}

class _PieceRow extends StatelessWidget {
  final CheckPiece p;
  const _PieceRow(this.p);

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    constraints: const BoxConstraints(minHeight: 60),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: p.done
          ? AppColors.green.withValues(alpha: .06)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: p.done
            ? AppColors.green.withValues(alpha: .4)
            : AppColors.border,
      ),
    ),
    child: Row(
      children: [
        Icon(
          p.done ? Icons.check_circle : Icons.radio_button_unchecked,
          color: p.done ? AppColors.green : AppColors.textSecondary,
          size: 30,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.name,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              Text(
                p.pieceCode,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Problem extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _Problem({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 16),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ),
        ],
      ],
    ),
  );
}
