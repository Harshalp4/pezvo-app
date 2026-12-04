import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/router/nav_extensions.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';

/// Pickup confirmation. Pickup no longer requires a customer OTP — the rider
/// confirms collection after photographing and counting the items. (Delivery
/// still uses an OTP; see [DeliveryOtpScreen].)
class OtpConfirmScreen extends ConsumerStatefulWidget {
  final String assignmentId;
  final int count;
  final String? notes;
  final int photosTaken;

  const OtpConfirmScreen({
    super.key,
    required this.assignmentId,
    required this.count,
    this.notes,
    this.photosTaken = 0,
  });

  @override
  ConsumerState<OtpConfirmScreen> createState() => _OtpConfirmScreenState();
}

class _OtpConfirmScreenState extends ConsumerState<OtpConfirmScreen> {
  bool _isSubmitting = false;
  String? _errorMessage;

  Future<void> _confirmPickup() async {
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(riderRepositoryProvider).confirmPickup(
            assignmentId: widget.assignmentId,
            count: widget.count,
            notes: widget.notes,
          );
      if (mounted) {
        context.go(
          '/rider/job/${widget.assignmentId}/complete',
          extra: {
            'count': widget.count,
            'photosTaken': widget.photosTaken,
          },
        );
      }
    } catch (e) {
      setState(() {
        _errorMessage = apiErrorMessage(
          e,
          fallback: 'Could not confirm pickup. Please try again.',
        );
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF50686C)),
          onPressed: () => context.popOrGo('/rider/dashboard'),
        ),
        title: const Text(
          'Confirm Pickup',
          style:
              TextStyle(color: Color(0xFF16363C), fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.primary.withOpacity(0.3)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.inventory_2_outlined,
                        color: AppColors.primary, size: 40),
                    const SizedBox(height: 12),
                    Text(
                      'Confirm you have collected the items',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Make sure the photos and item count are correct '
                      'before confirming.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SummaryRow(
                  label: 'Items counted', value: '${widget.count}'),
              const SizedBox(height: 8),
              _SummaryRow(
                  label: 'Photos taken', value: '${widget.photosTaken}'),
              const SizedBox(height: 28),
              if (_errorMessage != null) ...[
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: AppColors.red,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _confirmPickup,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Confirm Pickup',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style:
                  TextStyle(color: AppColors.textSecondary, fontSize: 14)),
          Text(value,
              style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
