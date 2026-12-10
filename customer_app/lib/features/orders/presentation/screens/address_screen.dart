import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pezvo_app/core/services/reverse_geocode.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/domain/models/address_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';

// No fallback addresses — users must add their own
const _fallbackAddresses = <AddressModel>[];

// Fetch addresses: API first → auto-create defaults if empty
final _addressesApiProvider = FutureProvider<List<AddressModel>>((ref) async {
  // Guests have no saved addresses yet; they type one for this booking.
  if (!ref.watch(authProvider.select((a) => a.isAuthenticated))) return [];
  final dio = ref.watch(dioProvider);
  try {
    final response = await dio.get(ApiConstants.addresses);
    final data = response.data as Map<String, dynamic>;
    final rawList =
        data['data'] as List<dynamic>? ??
        data['addresses'] as List<dynamic>? ??
        [];
    final addresses =
        rawList
            .whereType<Map<String, dynamic>>()
            .map(AddressModel.fromJson)
            .toList();
    return addresses;
  } on DioException {
    // API failed
  }

  // Fallback (offline only)
  return _fallbackAddresses;
});

class AddressScreen extends ConsumerStatefulWidget {
  /// Opened from the Order Summary to change the address: "Use Selected"
  /// goes back to that summary instead of opening a second one.
  final bool returnToSummary;
  const AddressScreen({super.key, this.returnToSummary = false});

  @override
  ConsumerState<AddressScreen> createState() => _AddressScreenState();
}

class _AddressScreenState extends ConsumerState<AddressScreen> {
  bool _isFetchingLocation = false;
  String? _locationText;
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    // Show the map straight away when location is already allowed. The
    // permission prompt itself still only comes from "Use my location".
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoLocate());
  }

  Future<void> _autoLocate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final p = await Geolocator.checkPermission();
      if (p == LocationPermission.always ||
          p == LocationPermission.whileInUse) {
        if (mounted && _lat == null && !_isFetchingLocation) _useMyLocation();
      }
    } catch (_) {}
  }

  Future<void> _useMyLocation() async {
    setState(() => _isFetchingLocation = true);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) _showSnack('Location services are disabled. Enable GPS.');
        setState(() => _isFetchingLocation = false);
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted) _showSnack('Location permission denied.');
          setState(() => _isFetchingLocation = false);
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          _showSnack(
            'Location permission permanently denied. Enable in Settings.',
          );
        }
        setState(() => _isFetchingLocation = false);
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      _lat = position.latitude;
      _lng = position.longitude;

      try {
        final a = await pointAddress(position.latitude, position.longitude);
        if (mounted) {
          setState(() {
            _locationText =
                a?.summary ??
                '${_lat!.toStringAsFixed(4)}, ${_lng!.toStringAsFixed(4)}';
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _locationText =
                '${_lat!.toStringAsFixed(4)}, ${_lng!.toStringAsFixed(4)}';
          });
        }
      }
    } catch (e) {
      if (mounted) _showSnack('Could not get location.');
    }

    if (mounted) setState(() => _isFetchingLocation = false);
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final addressesAsync = ref.watch(_addressesApiProvider);
    final flowState = ref.watch(createOrderFlowProvider);
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final selectedAddress = flowState.selectedAddress;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: context.colors.textPrimary,
            size: 20,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'Pickup Address',
          style: AppTextStyles.heading3.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        titleSpacing: 0,
      ),
      body: Column(
        children: [
          // Map / Location preview area
          Container(
            margin: const EdgeInsets.all(16),
            height: 160,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: context.colors.surfaceLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.colors.border, width: 0.5),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // OpenStreetMap preview — free, no API key / billing.
                if (_lat != null && _lng != null)
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: LatLng(_lat!, _lng!),
                      initialZoom: 16,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.none,
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: ref.watch(appConfigProvider).mapTiles.url,
                        subdomains:
                            ref.watch(appConfigProvider).mapTiles.subdomains,
                        retinaMode:
                            ref
                                .watch(appConfigProvider)
                                .mapTiles
                                .supportsRetina &&
                            RetinaMode.isHighDensity(context),
                        userAgentPackageName: 'com.pezvo.customer',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: LatLng(_lat!, _lng!),
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.location_pin,
                              color: context.colors.primary,
                              size: 44,
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                else
                  GestureDetector(
                    onTap: _isFetchingLocation ? null : _useMyLocation,
                    child: Center(
                      child:
                          _isFetchingLocation
                              ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const AppLoader(size: 24),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Detecting your location…',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ],
                              )
                              : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.map_outlined,
                                    color: context.colors.textSecondary,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Tap to detect your location',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                    ),
                  ),

                // Bottom address text + locate button overlay
                if (_lat != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withOpacity(0.65),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              _locationText ?? '',
                              style: AppTextStyles.body.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _isFetchingLocation ? null : _useMyLocation,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: context.colors.brandBlue,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isFetchingLocation
                                        ? Icons.hourglass_top_rounded
                                        : Icons.my_location_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _isFetchingLocation
                                        ? 'Locating'
                                        : 'Refresh',
                                    style: AppTextStyles.caption.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Positioned(
                    bottom: 10,
                    right: 10,
                    child: GestureDetector(
                      onTap: _isFetchingLocation ? null : _useMyLocation,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: context.colors.brandBlue,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isFetchingLocation
                                  ? Icons.hourglass_top_rounded
                                  : Icons.my_location_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _isFetchingLocation
                                  ? 'Locating...'
                                  : 'Use my location',
                              style: AppTextStyles.caption.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text(
                  'SAVED ADDRESSES',
                  style: AppTextStyles.caption.copyWith(
                    color: context.colors.textSecondary,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // Address list
          Expanded(
            child: addressesAsync.when(
              loading:
                  () => const Center(
                    child: AppLoader(message: 'Loading addresses…'),
                  ),
              error:
                  (e, _) => Center(
                    child: Text(
                      'Failed to load addresses',
                      style: AppTextStyles.body.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
              data: (saved) {
                final guestAddress =
                    selectedAddress != null &&
                            selectedAddress.id.startsWith(
                              PendingCheckout.guestAddressPrefix,
                            )
                        ? selectedAddress
                        : null;
                final addresses = [
                  ...saved,
                  if (guestAddress != null) guestAddress,
                ];
                return ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  children: [
                    if (addresses.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'No saved addresses',
                            style: AppTextStyles.body.copyWith(
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ...addresses.map(
                      (address) => _AddressCard(
                        address: address,
                        isSelected: selectedAddress?.id == address.id,
                        onTap: () => notifier.setAddress(address),
                      ),
                    ),
                    // Add new address — navigates to add address screen
                    GestureDetector(
                      onTap: () async {
                        final result = await context.push(
                          '/profile/add-address',
                        );
                        if (result == true) {
                          // Refresh addresses after adding
                          ref.invalidate(_addressesApiProvider);
                        }
                      },
                      child: Container(
                        margin: const EdgeInsets.only(top: 8, bottom: 16),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: context.colors.surfaceLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: context.colors.border,
                            width: 0.5,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_rounded,
                              color: context.colors.brandBlue,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Add new address',
                              style: AppTextStyles.body.copyWith(
                                color: context.colors.brandBlue,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Use selected button
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(
                top: BorderSide(color: context.colors.border, width: 0.5),
              ),
            ),
            child: PezvoButton(
              label: 'Use Selected',
              trailingIcon: Icons.arrow_forward_rounded,
              onPressed:
                  selectedAddress != null
                      ? () =>
                          widget.returnToSummary
                              ? context.pop()
                              : context.push('/order/summary')
                      : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  final AddressModel address;
  final bool isSelected;
  final VoidCallback onTap;

  const _AddressCard({
    required this.address,
    required this.isSelected,
    required this.onTap,
  });

  IconData get _icon {
    switch (address.type.toLowerCase()) {
      case 'work':
      case 'office':
        return Icons.business_rounded;
      case 'other':
        return Icons.location_on_rounded;
      default:
        return Icons.home_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.brandBlue : context.colors.border,
            width: isSelected ? 1.5 : 0.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Icon
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color:
                    isSelected
                        ? context.colors.primary.withOpacity(0.15)
                        : context.colors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _icon,
                color:
                    isSelected
                        ? context.colors.primary
                        : context.colors.textSecondary,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            // Address info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        address.label,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (address.isDefault) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.green.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Default',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    address.line1Full,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: context.colors.textSecondary,
                    ),
                    maxLines: 2,
                  ),
                  if (address.addressLine2 != null &&
                      address.addressLine2!.isNotEmpty)
                    Text(
                      address.addressLine2!,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  Text(
                    address.city,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            // Checkmark
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: context.colors.brandBlue,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
