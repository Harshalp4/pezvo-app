import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';

/// Camera scanner + typed entry + hardware (keyboard-mode) scanner input.
///
/// - The same code read again within [repeatWindow] is ignored, and nothing
///   new is accepted while [onCode] is still running, so a tag held under
///   the camera is handled once.
/// - USB / Bluetooth scanners in keyboard mode "type" the code and press
///   Enter; those keystrokes are captured without opening the soft keyboard.
/// - A scan only identifies something. What happens next is decided by the
///   screen using this widget and checked by the server.
class CodeScannerView extends StatefulWidget {
  final Future<void> Function(String code) onCode;
  final double height;
  final String hint;
  final Duration repeatWindow;

  const CodeScannerView({
    super.key,
    required this.onCode,
    this.height = 260,
    this.hint = 'Point at the QR on the tag',
    this.repeatWindow = const Duration(seconds: 3),
  });

  @override
  State<CodeScannerView> createState() => _CodeScannerViewState();
}

class _CodeScannerViewState extends State<CodeScannerView> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128],
    detectionSpeed: DetectionSpeed.normal,
  );
  final _typed = TextEditingController();
  final _keyBuffer = StringBuffer();
  DateTime _lastKey = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastCode;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;
  bool _torch = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _controller.dispose();
    _typed.dispose();
    super.dispose();
  }

  Future<void> _handle(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy) return;
    final now = DateTime.now();
    if (code == _lastCode && now.difference(_lastAt) < widget.repeatWindow) {
      return; // same tag still in view
    }
    _lastCode = code;
    _lastAt = now;
    setState(() => _busy = true);
    try {
      await widget.onCode(code);
    } finally {
      if (mounted) setState(() => _busy = false);
      _lastAt = DateTime.now();
    }
  }

  // Keyboard-mode scanners send characters quickly then Enter. Only act when
  // no text field has focus, so typing in the code box still works normally.
  bool _onHardwareKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return false;
    final now = DateTime.now();
    if (now.difference(_lastKey) > const Duration(milliseconds: 300)) {
      _keyBuffer.clear();
    }
    _lastKey = now;
    if (e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _keyBuffer.toString();
      _keyBuffer.clear();
      if (code.length >= 4) _handle(code);
      return code.isNotEmpty;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 32) {
      _keyBuffer.write(ch);
    }
    return false;
  }

  void _submitTyped() {
    final v = _typed.text;
    _typed.clear();
    FocusScope.of(context).unfocus();
    _lastCode = null; // typed entry is always deliberate
    _handle(v);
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
                        _handle(v);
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
                  left: 12,
                  right: 56,
                  bottom: 10,
                  child: Text(
                    _busy ? 'Checking…' : widget.hint,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      shadows: [Shadow(blurRadius: 6)],
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 2,
                  child: IconButton(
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
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _typed,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submitTyped(),
                style: TextStyle(color: AppColors.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Or type the tag code, e.g. G-7KQ2M',
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              width: 88,
              child: ElevatedButton(
                onPressed: _busy ? null : _submitTyped,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Check'),
              ),
            ),
          ],
        ),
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
      color: const Color(0xFF1B2228),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              denied ? Icons.no_photography_outlined : Icons.videocam_off,
              color: Colors.white70,
              size: 36,
            ),
            const SizedBox(height: 10),
            Text(
              denied
                  ? 'Camera access is off'
                  : unsupported
                  ? 'No camera on this device'
                  : 'Camera could not start',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              denied
                  ? 'Open Settings → Pezvo Ops → Camera and allow it, then tap Try again. You can also type the code below.'
                  : 'Type the code below, or use a handheld scanner.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.35),
            ),
            if (!unsupported) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
