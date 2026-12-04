import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';

/// A free, non-interactive OpenStreetMap map (no API key) centered on the
/// job destination, with a pin. Mirrors the consumer app's flutter_map setup.
/// Wrap in a ClipRRect for rounded corners at the call site.
Widget buildRiderMap(double lat, double lng) {
  final point = LatLng(lat, lng);
  return FlutterMap(
    options: MapOptions(
      initialCenter: point,
      initialZoom: 16,
      interactionOptions:
          const InteractionOptions(flags: InteractiveFlag.none),
    ),
    children: [
      TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'in.pezvo.pezvo_operations',
      ),
      MarkerLayer(
        markers: [
          Marker(
            point: point,
            width: 44,
            height: 44,
            child: const Icon(Icons.location_pin,
                color: AppColors.primary, size: 44),
          ),
        ],
      ),
    ],
  );
}
