import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';

/// Customer first name + due date for an order's tags, from the facility
/// order detail and the shop's turnaround hours. Never fails: without them a
/// tag still prints and scans.
Future<TagLabelContext> loadTagLabelContext(
  WidgetRef ref,
  String orderId,
) async {
  try {
    final d = await ref
        .read(facilityOrderDetailProvider(orderId).future)
        .timeout(const Duration(seconds: 6));
    final h = await ref
        .read(turnaroundHoursProvider.future)
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => const TurnaroundHours(),
        );
    final picked = d.pickedUpAt;
    return TagLabelContext(
      customerFirstName: TagLabelContext.firstName(d.customerName),
      dueAt: picked?.add(
        Duration(hours: d.isExpressDelivery ? h.express : h.standard),
      ),
    );
  } catch (_) {
    return TagLabelContext.empty;
  }
}

class TagPrintResult {
  /// The job left the app (dialog accepted / bytes written).
  final bool printed;

  /// The server recorded the attempt. If false after a successful print,
  /// the tags still work: scanning them is what counts.
  final bool saved;
  final String message;
  const TagPrintResult(this.printed, this.saved, this.message);
}

/// Print → record on the server, with one idempotency key per tap so a
/// retried record is stored once.
class TagPrintService {
  final GarmentRepository repo;
  const TagPrintService(this.repo);

  static bool needsReprintReason(List<PieceModel> pieces) =>
      pieces.any((p) => p.printCount > 0);

  Future<TagPrintResult> printPieces(
    List<PieceModel> pieces, {
    required TagPrinter printer,
    required LabelSpec spec,
    TagLabelContext context = TagLabelContext.empty,
    String? reason,
  }) async {
    if (pieces.isEmpty) {
      return const TagPrintResult(false, true, 'Nothing to print.');
    }
    final tags = [for (final p in pieces) TagLabelData.fromPiece(p, context)];
    final attempt = await printer.printTags(
      tags,
      spec,
      jobName: 'pezvo-tags-${pieces.first.orderNumber}',
    );
    final key = GarmentRepository.newIdempotencyKey();
    Object? lastError;
    for (var i = 0; i < 3; i++) {
      try {
        await repo.recordPrint(
          pieceIds: pieces.map((p) => p.id).toList(),
          submitted: attempt.submitted,
          adapter: printer.adapterId,
          idempotencyKey: key,
          reason: reason,
          error: attempt.error,
        );
        lastError = null;
        break;
      } catch (e) {
        lastError = e;
        if (i < 2) {
          await Future<void>.delayed(Duration(milliseconds: 400 * (i + 1)));
        }
      }
    }
    final n = pieces.length;
    final tagsWord = n == 1 ? 'tag' : 'tags';
    if (!attempt.submitted) {
      return TagPrintResult(
        false,
        lastError == null,
        '${attempt.error ?? 'Not printed'}. Nothing changed; try again.',
      );
    }
    if (lastError != null) {
      return TagPrintResult(
        true,
        false,
        '$n $tagsWord sent to the printer, but the app could not save it '
        '(${apiErrorMessage(lastError, fallback: 'network problem')}). '
        'Attach and scan them anyway.',
      );
    }
    return TagPrintResult(
      true,
      true,
      '$n $tagsWord sent to ${printer.name}. Stick each one on, then scan to check.',
    );
  }
}

final tagPrintServiceProvider = Provider<TagPrintService>(
  (ref) => TagPrintService(ref.watch(garmentRepositoryProvider)),
);
