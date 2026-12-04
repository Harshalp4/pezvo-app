// Navigate screen — wireframe screen 4. Shown after the rider taps
// "Accept Pickup" on JobDetailScreen. Larger map, teal gradient ETA card,
// compact customer card, and a green "I've Arrived" button that calls
// markArrived and advances to the photo capture screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/rider_map.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';

class NavigateScreen extends ConsumerStatefulWidget {
  final String assignmentId;

  const NavigateScreen({super.key, required this.assignmentId});

  @override
  ConsumerState<NavigateScreen> createState() => _NavigateScreenState();
}

class _NavigateScreenState extends ConsumerState<NavigateScreen> {
  bool _isMarkingArrived = false;

  @override
  Widget build(BuildContext context) {
    final jobAsync = ref.watch(jobDetailProvider(widget.assignmentId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF50686C)),
          onPressed: () => context.popOrGo('/rider/dashboard'),
        ),
        title: const Text(
          'Navigate to pickup',
          style: TextStyle(
            color: Color(0xFF16363C),
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        centerTitle: true,
      ),
      body: jobAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (err, _) => Center(
          child: Text(
            'Failed to load job',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        data: (job) => _buildContent(job),
      ),
    );
  }

  Widget _buildContent(AssignmentModel job) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildMap(job),
          const SizedBox(height: 14),
          _buildOpenMapsCard(job),
          const SizedBox(height: 14),
          _buildCompactCustomerCard(job),
          const SizedBox(height: 24),
          _buildArrivedButton(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  void _openExternalMaps(AssignmentModel job) {
    final address = job.address;
    final Uri uri;
    if (address != null && address.hasValidCoordinates) {
      uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${address.latitude},${address.longitude}',
      );
    } else {
      final query = Uri.encodeComponent(
        address?.fullAddress ?? 'Pickup location',
      );
      uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$query');
    }
    launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  // Free OpenStreetMap preview via flutter_map (no API key). Falls back to
  // the address text when the order has no valid coordinates. Tapping the map
  // or the "Open Maps" button hands off to Google Maps for turn-by-turn.
  Widget _buildMap(AssignmentModel job) {
    final hasCoords = job.address?.hasValidCoordinates ?? false;

    return GestureDetector(
      onTap: () => _openExternalMaps(job),
      child: Container(
        height: 220,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasCoords)
              buildRiderMap(
                  job.address!.latitude!, job.address!.longitude!)
            else
              _mapFallback(job),
            Positioned(
              bottom: 12,
              right: 12,
              child: ElevatedButton.icon(
                onPressed: () => _openExternalMaps(job),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Open Maps'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mapFallback(AssignmentModel job) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.navigation, color: AppColors.primary, size: 48),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              job.address?.fullAddress ?? 'Pickup location',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  // Honest replacement for the old hardcoded ETA/turn card. Pushes
  // routing to Google Maps where the rider has real turn-by-turn audio.
  Widget _buildOpenMapsCard(AssignmentModel job) {
    return GestureDetector(
      onTap: () => _openExternalMaps(job),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0E7C8A), Color(0xFF29B6C4)],
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.directions, color: Colors.white, size: 26),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Open turn-by-turn directions',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Routes through Google Maps with live traffic',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward, color: Colors.white, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactCustomerCard(AssignmentModel job) {
    final name = job.customer?.name ?? 'Customer';
    final initials = name.isNotEmpty
        ? name
              .trim()
              .split(RegExp(r'\s+'))
              .take(2)
              .map((w) => w.isNotEmpty ? w[0].toUpperCase() : '')
              .join()
        : '?';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  job.address?.fullAddress ?? '',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () {
              // Dial the REAL phone; the masked number is display-only.
              final phone = job.customer?.phone;
              if (phone != null && phone.isNotEmpty) {
                launchUrl(Uri.parse('tel:$phone'));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'No phone number on file for this customer. Use the in-app codes at the door.'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.phone, color: AppColors.green, size: 22),
            tooltip: 'Call',
          ),
        ],
      ),
    );
  }

  Widget _buildArrivedButton() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isMarkingArrived
            ? null
            : () async {
                setState(() => _isMarkingArrived = true);
                try {
                  await ref
                      .read(riderRepositoryProvider)
                      .markArrived(widget.assignmentId);
                  if (mounted) {
                    context.pushReplacement(
                      '/rider/job/${widget.assignmentId}/garment-confirm',
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Failed to mark arrived: $e'),
                        backgroundColor: AppColors.red,
                      ),
                    );
                  }
                } finally {
                  if (mounted) setState(() => _isMarkingArrived = false);
                }
              },
        icon: _isMarkingArrived
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.location_on, size: 22),
        label: Text(
          _isMarkingArrived ? 'Marking...' : "I've Arrived",
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.green,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.green.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}
