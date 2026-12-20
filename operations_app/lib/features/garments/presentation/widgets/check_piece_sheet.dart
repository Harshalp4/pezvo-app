import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/domain/missing_items.dart';

/// What staff picked for one garment in a pack / handover check.
enum CheckPieceAction { reprint, byHand, missing, found }

/// Small photo of the garment (or a hanger icon), tap-safe on any URL.
class GarmentThumb extends StatelessWidget {
  final String? url;
  final double size;
  final IconData icon;
  final Color? iconColor;
  const GarmentThumb({
    super.key,
    required this.url,
    this.size = 44,
    this.icon = Icons.checkroom_outlined,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: AppColors.background,
      child: Icon(icon, color: iconColor ?? AppColors.textSecondary),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? placeholder
            : Image.network(
                url!,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// Bottom sheet for one garment row: shows what to look for (photo, label,
/// colour, description, code) and the ways out when the tag won't scan or
/// the garment isn't there. Staff are never stuck on a check.
Future<CheckPieceAction?> showCheckPieceSheet(
  BuildContext context,
  CheckPiece p, {
  required bool canReprint,
  required bool canConfirmByHand,
  required bool canReportMissing,
  required bool canMarkFound,
}) {
  return showModalBottomSheet<CheckPieceAction>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) {
      Widget action(
        CheckPieceAction a,
        IconData icon,
        String title,
        String sub, {
        Color? color,
      }) {
        final c = color ?? AppColors.primary;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: c.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: ValueKey('check-action-${a.name}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.pop(ctx, a),
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.withValues(alpha: .35)),
                ),
                child: Row(
                  children: [
                    Icon(icon, color: c, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: c,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            sub,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GarmentThumb(url: p.photoUrl, size: 96),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (p.description != null &&
                            p.description != p.label) ...[
                          const SizedBox(height: 2),
                          Text(
                            p.description!,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          'Tag ${p.pieceCode}',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .5,
                          ),
                        ),
                        if (p.statusText != null) ...[
                          const SizedBox(height: 6),
                          PieceStatusChip(p.statusText!),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (p.missing) ...[
                if (canMarkFound)
                  action(
                    CheckPieceAction.found,
                    Icons.task_alt,
                    'Found it',
                    'It turned up. Put it back in the order.',
                    color: AppColors.green,
                  ),
                Text(
                  canMarkFound
                      ? 'Or just scan its tag: it is added back automatically.'
                      : 'Found it? Scan its tag: it is added back automatically.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ] else ...[
                Text(
                  'Tag won’t scan, or garment not here?',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (canReprint)
                  action(
                    CheckPieceAction.reprint,
                    Icons.print_outlined,
                    'Tag damaged → reprint',
                    'Prints the same code again. Stick it on and scan it.',
                  ),
                if (canConfirmByHand)
                  action(
                    CheckPieceAction.byHand,
                    Icons.back_hand_outlined,
                    'Confirm by hand',
                    'The garment is here but the tag won’t scan.',
                  ),
                if (canReportMissing)
                  action(
                    CheckPieceAction.missing,
                    Icons.search_off,
                    'Item missing',
                    'Can’t find it. It won’t block the order.',
                    color: AppColors.red,
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// "✓ by hand" (green), "Missing" / "Lost" (red), anything else amber.
class PieceStatusChip extends StatelessWidget {
  final String text;
  const PieceStatusChip(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = text == 'Missing' || text == 'Lost'
        ? AppColors.red
        : text.startsWith('✓')
        ? AppColors.green
        : AppColors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// "Item missing" form: one of four reasons, an optional note and (shop
/// only) an optional photo. Returns null when cancelled.
Future<MissingReport?> askMissingReport(
  BuildContext context, {
  required String garmentName,
  required bool allowPhoto,
}) {
  final note = TextEditingController();
  String? reason;
  XFile? photo;
  return showModalBottomSheet<MissingReport>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Missing: $garmentName',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The owner is alerted. The rest of the order goes on.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: missingReasons
                    .map(
                      (r) => ChoiceChip(
                        key: ValueKey('missing-reason-${r.code}'),
                        label: Text(r.label),
                        labelStyle: const TextStyle(fontSize: 15),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        selected: reason == r.code,
                        onSelected: (_) => set(() => reason = r.code),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLength: 300,
                style: TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'Where was it last seen?',
                  border: OutlineInputBorder(),
                ),
              ),
              if (allowPhoto) ...[
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final f = await ImagePicker().pickImage(
                          source: ImageSource.camera,
                          imageQuality: 70,
                          maxWidth: 1600,
                        );
                        if (f != null) set(() => photo = f);
                      } catch (_) {}
                    },
                    icon: Icon(
                      photo == null ? Icons.photo_camera_outlined : Icons.check,
                    ),
                    label: Text(
                      photo == null ? 'Add photo (optional)' : 'Photo added',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: reason == null
                      ? null
                      : () => Navigator.pop(
                          ctx,
                          MissingReport(
                            reasonCode: reason!,
                            note: note.text.trim().isEmpty
                                ? null
                                : note.text.trim(),
                            photoPath: photo?.path,
                          ),
                        ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.red,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.border,
                  ),
                  child: Text(
                    reason == null ? 'Pick a reason' : 'Mark missing',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
