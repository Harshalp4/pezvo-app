import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';

/// Edit one garment at intake: colour, care, condition, photo, set parts,
/// reprint or void. Saved only when the server accepts it.
Future<void> showPieceSheet(BuildContext context, WidgetRef ref, PieceModel p) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (_) => _PieceSheet(piece: p),
  );
}

class _PieceSheet extends ConsumerStatefulWidget {
  final PieceModel piece;
  const _PieceSheet({required this.piece});
  @override
  ConsumerState<_PieceSheet> createState() => _PieceSheetState();
}

class _PieceSheetState extends ConsumerState<_PieceSheet> {
  late final _desc = TextEditingController(
    text: widget.piece.description ?? '',
  );
  late final _colour = TextEditingController(text: widget.piece.colour ?? '');
  late final _care = TextEditingController(text: widget.piece.careNotes ?? '');
  late final _cond = TextEditingController(
    text: widget.piece.conditionNotes ?? '',
  );
  bool _busy = false;
  String? _error;

  static const _colours = [
    'White',
    'Black',
    'Blue',
    'Grey',
    'Red',
    'Green',
    'Printed',
    'Multi',
  ];

  GarmentRepository get _repo => ref.read(garmentRepositoryProvider);
  PieceModel get p => widget.piece;

  @override
  void dispose() {
    for (final c in [_desc, _colour, _care, _cond]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _do(Future<void> Function() f, {bool close = true}) async {
    if (_busy) return;
    if (!(ref.read(onlineProvider).valueOrNull ?? true)) {
      setState(() => _error = 'Offline. Nothing was saved.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
      if (close && mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _do(
    () => _repo.updatePiece(
      p.id,
      description: _desc.text,
      colour: _colour.text,
      careNotes: _care.text,
      conditionNotes: _cond.text,
    ),
  );

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (x == null) return;
    await _do(() => _repo.addPhoto(p.id, x), close: false);
    if (_error == null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Photo saved')));
    }
  }

  Future<void> _addPart() async {
    final label = await askReason(
      context,
      title: 'Add a separate part',
      presets: const ['Trousers', 'Jacket', 'Dupatta', 'Waistcoat', 'Belt'],
      hint: 'Part name',
    );
    if (label != null) await _do(() => _repo.addComponent(p.id, label));
  }

  Future<void> _void() async {
    final reason = await askReason(
      context,
      title: 'Void tag ${p.pieceCode}?',
      presets: const ['Tag torn', 'Made by mistake', 'Wrong garment'],
    );
    if (reason != null) await _do(() => _repo.voidPiece(p.id, reason));
  }

  @override
  Widget build(BuildContext context) {
    final atIntake = !p.isReleased && !p.isVoided;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.pieceCode,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                TagChip(p),
              ],
            ),
            Text(
              '#${p.orderNumber} · ${p.routeLabel}',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            _field(_desc, 'Description', 'e.g. Formal shirt'),
            const SizedBox(height: 10),
            _field(_colour, 'Colour', 'e.g. Blue checks'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: _colours
                  .map(
                    (c) => ActionChip(
                      label: Text(c),
                      onPressed: () => setState(() => _colour.text = c),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 10),
            _field(_care, 'Care notes', 'e.g. Cold wash, no bleach'),
            const SizedBox(height: 10),
            _field(
              _cond,
              'Condition at intake',
              'e.g. Stain on cuff, missing button',
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              ScanFeedback(ok: false, message: _error!),
            ],
            const SizedBox(height: 12),
            // The app theme makes buttons full-width; keep these compact.
            OutlinedButtonTheme(
              data: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _photo,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(
                      p.photoUrls.isEmpty
                          ? 'Photo'
                          : 'Photo (${p.photoUrls.length})',
                    ),
                  ),
                  if (atIntake && !p.isComponent)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _addPart,
                      icon: const Icon(Icons.call_split),
                      label: const Text('Add part'),
                    ),
                  if (!p.isVoided)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              final nav = Navigator.of(context);
                              final ok = await printTagsNow(context, ref, [p]);
                              if (!mounted) return;
                              setState(() => _busy = false);
                              if (ok) nav.pop();
                            },
                      icon: const Icon(Icons.print_outlined),
                      label: Text(p.isPrinted ? 'Reprint tag' : 'Print tag'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      context.push('/facility/garment/${p.id}');
                    },
                    icon: const Icon(Icons.history),
                    label: const Text('History'),
                  ),
                  if (atIntake)
                    TextButton.icon(
                      onPressed: _busy ? null : _void,
                      icon: Icon(Icons.block, color: AppColors.red),
                      label: Text(
                        'Void tag',
                        style: TextStyle(color: AppColors.red),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _busy || p.isVoided ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Save',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, String hint) =>
      TextField(
        controller: c,
        enabled: !p.isVoided,
        style: TextStyle(color: AppColors.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      );
}
