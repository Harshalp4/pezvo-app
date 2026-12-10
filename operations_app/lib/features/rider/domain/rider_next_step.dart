// Single source of truth for "what does the rider do next?" on a job.
//
// Derived only from the server's assignment type + status (see api
// Domain/Enums/AssignmentStatus.cs), so the dashboard card, job detail and
// delivery screens always agree on the step and the one button to show.
//
//   Pickup   1 Accept job → 2 Go to customer → 3 Photos & count → 4 Drop at shop
//   Delivery 1 Accept job → 2 Go to customer → 3 Payment & customer code
//
// Pickup confirmation has no customer OTP (the rider confirms after the count);
// delivery does — the customer reads a 4-digit code from their Pezvo app.

import 'package:flutter/material.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

class RiderNextStep {
  /// 1-based step the rider is on now. Equals [total] + 1 when done.
  final int step;
  final int total;

  /// Short name of the current step, e.g. "Go to customer".
  final String stepName;

  /// Label of the one primary button, or null when there is nothing to do
  /// (bag handed to the shop / job finished).
  final String? actionLabel;
  final IconData icon;

  /// Route the button opens (null when [actionLabel] is null).
  final String? route;

  /// `extra` passed to the route (the offer screen needs the model).
  final Object? extra;

  const RiderNextStep({
    required this.step,
    required this.total,
    required this.stepName,
    required this.icon,
    this.actionLabel,
    this.route,
    this.extra,
  });

  bool get isDone => step > total;
  bool get hasAction => actionLabel != null && route != null;

  /// "Step 2 of 4" / "Done".
  String get progressLabel => isDone ? 'Done' : 'Step $step of $total';
}

const pickupStepNames = [
  'Accept job',
  'Go to customer',
  'Photos & count',
  'Drop at shop',
];

const deliveryStepNames = [
  'Accept job',
  'Go to customer',
  'Payment & code',
];

/// The pickup "Photos & count" step (3 of 4), for the screen that does it.
/// That screen can open while the assignment is still pre-arrival
/// (Accepted), so it shows its own step rather than [riderNextStep].
RiderNextStep pickupPhotosCountStep() => RiderNextStep(
      step: 3,
      total: pickupStepNames.length,
      stepName: pickupStepNames[2],
      icon: Icons.photo_camera_outlined,
    );

bool isDeliveryAssignment(AssignmentModel job) =>
    job.type.toLowerCase() == 'delivery';

RiderNextStep riderNextStep(AssignmentModel job) {
  final id = job.id;
  final status = job.status;
  final offered = status == 'Offered' || status == 'Available';

  if (isDeliveryAssignment(job)) {
    final total = deliveryStepNames.length;
    if (offered) {
      return RiderNextStep(
        step: 1,
        total: total,
        stepName: deliveryStepNames[0],
        actionLabel: 'View & accept delivery',
        icon: Icons.notifications_active_outlined,
        route: '/rider/offer',
        extra: job,
      );
    }
    switch (status) {
      case 'Assigned':
      case 'Accepted':
        return RiderNextStep(
          step: 2,
          total: total,
          stepName: deliveryStepNames[1],
          actionLabel: 'Start delivery',
          icon: Icons.local_shipping_outlined,
          route: '/rider/delivery/$id',
        );
      case 'InProgress':
        final unpaid = job.order != null &&
            job.order!.totalAmount > 0 &&
            job.order!.isUnpaid;
        return RiderNextStep(
          step: 3,
          total: total,
          stepName: deliveryStepNames[2],
          actionLabel: unpaid
              ? 'Collect ₹${job.order!.totalAmount.toStringAsFixed(0)} & get code'
              : 'Get delivery OTP',
          icon: Icons.pin_outlined,
          route: '/rider/delivery/$id/otp',
        );
      default: // Completed / Cancelled / Expired / Declined
        return RiderNextStep(
          step: total + 1,
          total: total,
          stepName: 'Delivered',
          icon: Icons.check_circle_outline,
        );
    }
  }

  final total = pickupStepNames.length;
  if (offered) {
    return RiderNextStep(
      step: 1,
      total: total,
      stepName: pickupStepNames[0],
      actionLabel: 'View & accept pickup',
      icon: Icons.notifications_active_outlined,
      route: '/rider/offer',
      extra: job,
    );
  }
  switch (status) {
    case 'Assigned':
    case 'Accepted':
      return RiderNextStep(
        step: 2,
        total: total,
        stepName: pickupStepNames[1],
        actionLabel: 'Start pickup',
        icon: Icons.navigation_outlined,
        route: '/rider/job/$id/navigate',
      );
    case 'InProgress':
      return RiderNextStep(
        step: 3,
        total: total,
        stepName: pickupStepNames[2],
        actionLabel: 'Take photos & count',
        icon: Icons.photo_camera_outlined,
        route: '/rider/job/$id/garment-confirm',
      );
    case 'InTransitToFacility':
      return RiderNextStep(
        step: 4,
        total: total,
        stepName: pickupStepNames[3],
        actionLabel: 'Drop at shop',
        icon: Icons.storefront_outlined,
        route: '/rider/job/$id/drop',
      );
    default: // ReceivedAtFacility / Completed / Cancelled …
      return RiderNextStep(
        step: total + 1,
        total: total,
        stepName: 'Handed to shop',
        icon: Icons.check_circle_outline,
      );
  }
}
