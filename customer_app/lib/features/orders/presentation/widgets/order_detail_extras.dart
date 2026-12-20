import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/orders/domain/care_promise.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/delivery_time_picker.dart';

/// Small "Premium" / "Express" / "Regular" pill for a care level. Nothing
/// for an unknown level.
class CareLevelBadge extends StatelessWidget {
  final String? code;
  final String? name;
  const CareLevelBadge({super.key, required this.code, this.name});

  @override
  Widget build(BuildContext context) {
    final label = careLevelDisplayName(code, name);
    if (label == null) return const SizedBox.shrink();
    final premium = isPremiumCare(code);
    final fg = premium ? AppColors.accent : context.colors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color:
            premium
                ? AppColors.gold.withValues(alpha: 0.16)
                : context.colors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color:
              premium
                  ? AppColors.gold.withValues(alpha: 0.6)
                  : context.colors.border,
          width: 0.8,
        ),
      ),
      child: Text(
        premium ? '★ $label' : label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

/// "★ Premium care" on the order header.
class PremiumCareChip extends StatelessWidget {
  const PremiumCareChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: .25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold),
      ),
      child: const Text(
        '★ Premium care',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFFF5DDB0),
        ),
      ),
    );
  }
}

/// Prominent "Your clothes are ready — choose a delivery time" card.
class ChooseDeliveryCard extends StatelessWidget {
  final String orderId;
  const ChooseDeliveryCard({super.key, required this.orderId});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: AppColors.green.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap:
            () => showChangeDeliveryTimeSheet(
              context,
              orderId: orderId,
              choosing: true,
            ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.green.withValues(alpha: 0.5),
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.green,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your clothes are ready',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Choose a delivery time that suits you.',
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed:
                    () => showChangeDeliveryTimeSheet(
                      context,
                      orderId: orderId,
                      choosing: true,
                    ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  minimumSize: const Size(72, 40),
                ),
                child: const Text('Choose'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Delivery: Mon 22 Dec · 10 AM–12 PM" with Change while allowed.
class DeliveryTimeCard extends StatelessWidget {
  final OrderDetailModel order;
  const DeliveryTimeCard({super.key, required this.order});

  /// Shown when a delivery day is known or the customer can choose one.
  /// Hidden while the "choose a delivery time" card is up.
  static bool showsFor(OrderDetailModel order) =>
      !order.needsDeliveryChoice &&
      (order.deliveryDisplay != null ||
          order.promisedBy != null ||
          order.canChangeDeliverySlot);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final display = order.deliveryDisplay;
    final promised = order.promisedBy;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Row(
        children: [
          Icon(Icons.local_shipping_outlined, size: 20, color: c.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  display == null ? 'Delivery' : 'Delivery: $display',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: c.textPrimary,
                  ),
                ),
                if (display == null && order.canChangeDeliverySlot)
                  Text(
                    'Pick a time, or we\u2019ll deliver at the earliest '
                    'free time.',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  )
                else if (promised != null)
                  Text(
                    readyByLabel(promised),
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
              ],
            ),
          ),
          if (order.canChangeDeliverySlot)
            TextButton(
              onPressed:
                  () => showChangeDeliveryTimeSheet(
                    context,
                    orderId: order.id,
                    choosing: display == null,
                  ),
              style: TextButton.styleFrom(
                minimumSize: const Size(64, 40),
                foregroundColor: c.primary,
              ),
              child: Text(
                display == null ? 'Choose' : 'Change',
                semanticsLabel:
                    display == null
                        ? 'Choose delivery time'
                        : 'Change delivery time',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Your garments (7)": each tagged piece with photos, notes and care level.
class GarmentsSection extends StatelessWidget {
  final List<OrderGarment> garments;
  const GarmentsSection({super.key, required this.garments});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        children: [
          for (var i = 0; i < garments.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 0.5, color: c.divider),
            _GarmentRow(garment: garments[i]),
          ],
        ],
      ),
    );
  }
}

class _GarmentRow extends StatelessWidget {
  final OrderGarment garment;
  const _GarmentRow({required this.garment});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = garment;
    final photos = g.photoUrls;
    final notes = <String>[
      if (g.description != null) g.description!,
      if (g.careNotes != null) g.careNotes!,
    ];
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumb(photos: photos, title: g.title),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        g.title,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    CareLevelBadge(code: g.careLevelCode),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (g.colour != null) g.colour!,
                    if (g.pieceCode.isNotEmpty) 'Tag ${g.pieceCode}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                for (final n in notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      n,
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                    ),
                  ),
                if (g.conditionNotes != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Noted at intake: ${g.conditionNotes}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.amber,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (photos.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '${photos.length} photos',
                      style: TextStyle(fontSize: 11.5, color: c.textHint),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final List<String> photos;
  final String title;
  const _Thumb({required this.photos, required this.title});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = BoxDecoration(
      color: c.surfaceLight,
      borderRadius: BorderRadius.circular(8),
    );
    if (photos.isEmpty) {
      return Container(
        width: 56,
        height: 56,
        decoration: box,
        child: Icon(Icons.checkroom_rounded, color: c.textHint, size: 26),
      );
    }
    return Semantics(
      button: true,
      label: 'View photos of $title',
      child: GestureDetector(
        onTap:
            () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => GarmentPhotoViewer(title: title, urls: photos),
              ),
            ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: photos.first,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            placeholder: (_, __) => Container(decoration: box),
            errorWidget:
                (_, __, ___) => Container(
                  width: 56,
                  height: 56,
                  decoration: box,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: c.textHint,
                    size: 22,
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen, zoomable photos of one garment.
class GarmentPhotoViewer extends StatefulWidget {
  final String title;
  final List<String> urls;
  const GarmentPhotoViewer({
    super.key,
    required this.title,
    required this.urls,
  });

  @override
  State<GarmentPhotoViewer> createState() => _GarmentPhotoViewerState();
}

class _GarmentPhotoViewerState extends State<GarmentPhotoViewer> {
  var _index = 0;

  @override
  Widget build(BuildContext context) {
    final total = widget.urls.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          total > 1 ? '${widget.title} (${_index + 1}/$total)' : widget.title,
          style: const TextStyle(fontSize: 15, color: Colors.white),
        ),
      ),
      body: PageView.builder(
        itemCount: total,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder:
            (_, i) => PhotoView(
              imageProvider: CachedNetworkImageProvider(widget.urls[i]),
              backgroundDecoration: const BoxDecoration(color: Colors.black),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3,
              errorBuilder:
                  (_, __, ___) => const Center(
                    child: Icon(
                      Icons.broken_image_rounded,
                      color: Colors.white54,
                      size: 48,
                    ),
                  ),
            ),
      ),
    );
  }
}

/// The care promise under an order line ("Hand finish · …"), or nothing.
class CarePromiseText extends StatelessWidget {
  final String? promise;
  const CarePromiseText({super.key, required this.promise});

  @override
  Widget build(BuildContext context) {
    final p = promise;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        p,
        style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary),
      ),
    );
  }
}
