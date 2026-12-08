import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';

/// Scan each tag after attaching it. Only a tag of THIS order verifies; a
/// scan from another order, a voided tag or an unknown code says exactly why.
class VerifyTagsScreen extends ConsumerStatefulWidget {
  final String orderId;
  const VerifyTagsScreen({super.key, required this.orderId});

  @override
  ConsumerState<VerifyTagsScreen> createState() => _VerifyTagsScreenState();
}

class _VerifyTagsScreenState extends ConsumerState<VerifyTagsScreen> {
  GarmentOrder? _order;
  VerifyResult? _last;
  String? _error;
  // Same code retried after a network error reuses its key.
  final _keys = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final o = await ref
          .read(garmentRepositoryProvider)
          .getOrder(widget.orderId);
      if (mounted) setState(() => _order = o);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e));
    }
  }

  Future<void> _onCode(String code) async {
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      setState(() {
        _last = null;
        _error = 'Offline. Reconnect, then scan again.';
      });
      return;
    }
    final key = _keys.putIfAbsent(code, GarmentRepository.newIdempotencyKey);
    try {
      final r = await ref
          .read(garmentRepositoryProvider)
          .verifyTag(widget.orderId, code, idempotencyKey: key);
      _keys.remove(code);
      if (r.ok) {
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.click);
      } else {
        HapticFeedback.heavyImpact();
      }
      if (!mounted) return;
      setState(() {
        _last = r;
        _error = null;
        if (r.order != null) _order = r.order;
      });
    } catch (e) {
      HapticFeedback.heavyImpact();
      if (mounted) {
        setState(() {
          _last = null;
          _error = '${apiErrorMessage(e)} Scan again to retry.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    final active = o?.activePieces ?? const <PieceModel>[];
    final done = active.where((p) => p.isVerified).length;
    final allDone = active.isNotEmpty && done == active.length;
    final sorted = [...active]
      ..sort((a, b) => (a.isVerified ? 1 : 0).compareTo(b.isVerified ? 1 : 0));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(o == null ? 'Scan tags' : 'Scan tags · #${o.orderNumber}'),
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                CodeScannerView(
                  onCode: _onCode,
                  height: 240,
                  hint: 'Scan the tag you just attached',
                ),
                const SizedBox(height: 12),
                if (_last != null)
                  ScanFeedback(ok: _last!.ok, message: _last!.message),
                if (_error != null) ScanFeedback(ok: false, message: _error!),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '$done of ${active.length} scanned',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    if (allDone)
                      Text(
                        'All tags verified',
                        style: TextStyle(
                          color: AppColors.green,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: active.isEmpty ? 0 : done / active.length,
                  minHeight: 6,
                  color: AppColors.green,
                  backgroundColor: AppColors.border,
                  borderRadius: BorderRadius.circular(6),
                ),
                const SizedBox(height: 10),
                ...sorted.map(
                  (p) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(
                      p.isVerified
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: p.isVerified
                          ? AppColors.green
                          : AppColors.textHint,
                    ),
                    title: Text(
                      '${p.pieceCode} · ${p.title}',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (p.colour != null) p.colour!,
                        p.routeLabel,
                      ].join(' · '),
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    trailing: TagChip(p),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: allDone
                        ? AppColors.green
                        : AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    allDone ? 'Done · back to release' : 'Back',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
