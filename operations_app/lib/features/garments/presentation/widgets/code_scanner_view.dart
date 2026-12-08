import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';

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

  /// Show the built-in "type the code" row under the camera. Screens that
  /// provide their own single input field turn this off.
  final bool showTypedEntry;

  const CodeScannerView({
    super.key,
    required this.onCode,
    this.height = 260,
    this.hint = 'Point at the QR on the tag',
    this.repeatWindow = const Duration(seconds: 3),
    this.showTypedEntry = true,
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
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _submitTyped(),
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                  decoration: InputDecoration(
                    labelText: 'Tag code',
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
