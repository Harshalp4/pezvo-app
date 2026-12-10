// Bag photos, inline on the "Photos & count" page.
//
// Same offline-first behaviour as the old standalone PhotoCaptureScreen:
// each shot is copied into the PhotoUploadQueue and uploads in the
// background (with retry), so the rider never waits on the network. Photos
// stay optional — the count is what the pickup needs.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/rider/data/photo_upload_queue.dart';

const int kMaxBagPhotos = 9;

/// Photos queued for [assignmentId] (any upload state).
int bagPhotoCount(WidgetRef ref, String assignmentId) => ref
    .read(photoUploadQueueProvider)
    .where((p) => p.assignmentId == assignmentId)
    .length;

class BagPhotosSection extends ConsumerStatefulWidget {
  final String assignmentId;

  const BagPhotosSection({super.key, required this.assignmentId});

  @override
  ConsumerState<BagPhotosSection> createState() => _BagPhotosSectionState();
}

class _BagPhotosSectionState extends ConsumerState<BagPhotosSection> {
  final ImagePicker _picker = ImagePicker();

  Future<void> _capture() async {
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );
      if (photo == null) return;
      await ref
          .read(photoUploadQueueProvider.notifier)
          .enqueue(widget.assignmentId, File(photo.path));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open the camera. Please try again. ($e)'),
          backgroundColor: AppColors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final queued = ref
        .watch(photoUploadQueueProvider)
        .where((p) => p.assignmentId == widget.assignmentId)
        .toList();
    final uploaded =
        queued.where((p) => p.status == QueuedPhotoStatus.uploaded).length;
    final pending = queued
        .where((p) =>
            p.status == QueuedPhotoStatus.pending ||
            p.status == QueuedPhotoStatus.uploading)
        .length;
    final failed =
        queued.where((p) => p.status == QueuedPhotoStatus.failed).length;

    String status;
    Color statusColor;
    if (queued.isEmpty) {
      status = 'Optional. Add a photo of the bag, stains or damage.';
      statusColor = AppColors.textSecondary;
    } else if (failed > 0 && pending == 0) {
      status = '$failed photo${failed == 1 ? '' : 's'} failed. Tap a red photo to try again.';
      statusColor = AppColors.red;
    } else if (pending > 0) {
      status = '$uploaded of ${queued.length} uploaded. The rest upload in the background.';
      statusColor = AppColors.primary;
    } else {
      status = 'All ${queued.length} photo${queued.length == 1 ? '' : 's'} uploaded.';
      statusColor = AppColors.green;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.photo_camera_outlined,
                  color: AppColors.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bag photos',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${queued.length}/$kMaxBagPhotos',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(status, style: TextStyle(color: statusColor, fontSize: 13)),
          const SizedBox(height: 12),
          SizedBox(
            height: 88,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                if (queued.length < kMaxBagPhotos) _cameraTile(),
                for (var i = 0; i < queued.length; i++) ...[
                  const SizedBox(width: 8),
                  _thumb(queued[i], i),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cameraTile() {
    return Semantics(
      button: true,
      label: 'Take a bag photo',
      child: Material(
        color: AppColors.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: _capture,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: AppColors.primary.withValues(alpha: .45), width: 1.5),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined,
                    color: AppColors.primary, size: 28),
                SizedBox(height: 4),
                Text(
                  'Take photo',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumb(QueuedPhoto photo, int index) {
    final (Color color, IconData icon) = switch (photo.status) {
      QueuedPhotoStatus.uploaded => (AppColors.green, Icons.check),
      QueuedPhotoStatus.uploading => (AppColors.primary, Icons.cloud_upload),
      QueuedPhotoStatus.failed => (AppColors.red, Icons.refresh),
      QueuedPhotoStatus.pending => (AppColors.amber, Icons.schedule),
    };
    final failed = photo.status == QueuedPhotoStatus.failed;
    return GestureDetector(
      onTap: failed
          ? () => ref.read(photoUploadQueueProvider.notifier).retry(photo.id)
          : null,
      child: Stack(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: .7), width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.file(
                File(photo.localPath),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: AppColors.surfaceLight,
                  child: Icon(Icons.broken_image,
                      color: AppColors.textSecondary),
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, color: Colors.white, size: 14),
            ),
          ),
          Positioned(
            bottom: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
