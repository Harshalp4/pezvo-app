import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';

/// Camera scanner + typed entry + hardware (keyboard-mode) scanner input.
///
/// - Continuous: the camera stays open. The same code read again within
///   [repeatWindow] is ignored (a tag held under the camera is handled
///   once); a different code is accepted immediately.
/// - USB / Bluetooth handheld scanners in keyboard mode "type" the code and
///   press Enter; those keystrokes are captured without opening the soft
///   keyboard. Codes from a handheld or typed in while the previous one is
///   still being checked are queued, never dropped.
/// - Only the screen on top listens: a scanner on a covered route or on a
///   hidden tab ignores keys and releases the camera.
/// - A scan only identifies something. What happens next is decided by the
///   screen using this widget and checked by the server.
class CodeScannerView extends StatefulWidget {
  final Future<void> Function(String code) onCode;
  final double height;
  final String hint;
  final Duration repeatWindow;

  /// Show the built-in "type the code" row under the camera. Screens that
  /// provide their own single input field turn this off.
  final bool showTypedEntry;

  const CodeScannerView({
    super.key,
    required this.onCode,
    this.height = 260,
    this.hint = 'Point at the barcode on the tag',
    this.repeatWindow = const Duration(seconds: 3),
    this.showTypedEntry = true,
  });

  @override
  State<CodeScannerView> createState() => _CodeScannerViewState();
}

enum _Source { camera, handheld, typed }

/// The text field that has keyboard focus, if any. The focused node's
/// context is the [Focus] inside [EditableText], so look up from there.
@visibleForTesting
EditableTextState? focusedEditableText() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return null;
  if (ctx is StatefulElement && ctx.state is EditableTextState) {
    return ctx.state as EditableTextState;
  }
  return ctx.findAncestorStateOfType<EditableTextState>();
}

class _CodeScannerViewState extends State<CodeScannerView> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128],
    detectionSpeed: DetectionSpeed.normal,
  );
  final _typed = TextEditingController();
  final _typedFocus = FocusNode(debugLabel: 'Type code');
  late final _cameraDebounce = ScanDebouncer(window: widget.repeatWindow);
  final _handheldDebounce = ScanDebouncer(
    window: const Duration(milliseconds: 1200),
  );
  final _wedge = KeyboardWedgeBuffer();
  final _queue = <String>[];
  bool _busy = false;
  bool _torch = false;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Covered by another page / sheet, or on a hidden tab: stop listening
    // and free the camera for the screen that is in front.
    final active =
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (active == _active) return;
    _active = active;
    if (!active) _wedge.enter(DateTime.now());
    (active ? _controller.start() : _controller.stop()).catchError((_) {});
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _controller.dispose();
    _typed.dispose();
    _typedFocus.dispose();
    super.dispose();
  }

  Future<void> _handle(String raw, _Source source) async {
    final code = raw.trim();
    if (code.isEmpty || !mounted) return;
    final now = DateTime.now();
    switch (source) {
      case _Source.camera:
        if (_busy || !_cameraDebounce.accept(code, now)) return;
      case _Source.handheld:
        if (!_handheldDebounce.accept(code, now)) return;
      case _Source.typed:
        _cameraDebounce.reset(); // typed entry is always deliberate
    }
    if (_busy) {
      if (_queue.length < 50) _queue.add(code);
      return;
    }
    setState(() => _busy = true);
    var next = code;
    while (true) {
      try {
        await widget.onCode(next);
      } catch (_) {
        // The screen reports its own errors; keep the scanner alive.
      }
      if (!mounted || _queue.isEmpty) break;
      next = _queue.removeAt(0);
    }
    _cameraDebounce.touch(DateTime.now());
    if (mounted) setState(() => _busy = false);
  }

  // Keyboard-mode scanners send characters quickly then Enter. Only act when
  // this screen is in front and no text field has focus, so typing in a code
  // box still works normally (the box then gets the Enter itself and is
  // cleared by its own submit).
  bool _onHardwareKey(KeyEvent e) {
    if (!_active || !mounted) return false;
    final editable = focusedEditableText();
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      // Never let Backspace reach the platform, where it can act as "back"
      // and leave the screen. A text field with something to delete still
      // gets it (every key handler runs; this only marks it handled).
      return editable == null || editable.textEditingValue.text.isEmpty;
    }
    if (e is! KeyDownEvent || editable != null) return false;
    final now = DateTime.now();
    if (e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final had = !_wedge.isEmpty;
      final code = _wedge.enter(now);
      if (code != null) _handle(code, _Source.handheld);
      return had;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1) _wedge.addChar(ch, now);
    return false;
  }

  void _submitTyped() {
    final v = _typed.text;
    // Clear straight away (the check result doesn't matter) and keep the
    // box focused so the next code can be typed at once.
    _typed.clear();
    _typedFocus.requestFocus();
    _handle(v, _Source.typed);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    for (final b in capture.barcodes) {
                      final v = b.rawValue;
                      if (v != null && v.isNotEmpty) {
                        _handle(v, _Source.camera);
                        break;
                      }
                    }
                  },
                  errorBuilder: (context, error) => _CameraProblem(
                    error: error,
                    onRetry: () => _controller.start(),
                  ),
                  placeholderBuilder: (_) => const ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: widget.height * .62,
                      height: widget.height * .62,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: _busy ? AppColors.amber : Colors.white,
                          width: 3,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 60,
                  bottom: 14,
                  child: Text(
                    _busy ? 'Checking…' : widget.hint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(blurRadius: 6)],
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 4,
                  child: IconButton(
                    iconSize: 24,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black38,
                    ),
                    tooltip: _torch ? 'Torch off' : 'Torch on',
                    icon: Icon(
                      _torch ? Icons.flash_on : Icons.flash_off,
                      color: Colors.white,
                    ),
                    onPressed: () async {
                      try {
                        await _controller.toggleTorch();
                        setState(() => _torch = !_torch);
                      } catch (_) {}
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.showTypedEntry) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _typed,
                  focusNode: _typedFocus,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _submitTyped(),
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                  decoration: InputDecoration(
                    labelText: 'Type code',
                    hintText: 'e.g. G-7KQ2M',
                    filled: true,
                    fillColor: AppColors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 2,
                      ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 88, minHeight: 52),
                child: FilledButton(
                  onPressed: _busy ? null : _submitTyped,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Check',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CameraProblem extends StatelessWidget {
  final MobileScannerException error;
  final VoidCallback onRetry;
  const _CameraProblem({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    final unsupported = error.errorCode == MobileScannerErrorCode.unsupported;
    return ColoredBox(
      color: const Color(0xFFEAF2F1),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 200),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                denied ? Icons.no_photography_outlined : Icons.videocam_off,
                color: AppColors.primary,
                size: 36,
              ),
              const SizedBox(height: 10),
              Text(
                denied
                    ? 'Camera access is off'
                    : unsupported
                    ? 'No camera on this device'
                    : 'Camera could not start',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PezvoTokens.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                denied
                    ? 'Allow camera access to scan. If nothing happens, open Settings → Pezvo Ops → Camera. You can still type the code below.'
                    : 'You can still type the code below, or use a handheld scanner.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PezvoTokens.textSecondary,
                  fontSize: 14,
                  height: 1.35,
                ),
              ),
              if (!unsupported) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: Icon(
                    denied ? Icons.photo_camera_outlined : Icons.refresh,
                  ),
                  label: Text(denied ? 'Allow camera' : 'Try again'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(160, 48),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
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
