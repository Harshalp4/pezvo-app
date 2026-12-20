// Rider dashboard — redesigned to match Pezvo_Mobile_Wireframes.html
// (Screens 1, 2: Online toggle + Jobs list with stats + tabs).
//
// All data flow (riderProvider, SignalR, auto-refresh, acceptJob) is
// preserved from the previous implementation; only the visual layer has
// been rebuilt on top of the shared Pezvo UI kit.

import 'dart:async';
import 'package:pezvo_operations/core/widgets/daily_alarm_check_card.dart';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/services/battery_exemption.dart';
import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/core/widgets/care_level_tag.dart';
import 'package:pezvo_operations/core/widgets/ops_filter_bar.dart';
import 'package:pezvo_operations/features/rider/domain/rider_job_tags.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/core/services/signalr_service.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/incoming_alert_screen.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/rider_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/providers/jobs_provider.dart';
import 'package:pezvo_operations/features/rider/domain/rider_next_step.dart';
import 'package:pezvo_operations/features/rider/presentation/widgets/next_step_widgets.dart';

class RiderDashboardScreen extends ConsumerStatefulWidget {
  const RiderDashboardScreen({super.key});

  @override
  ConsumerState<RiderDashboardScreen> createState() =>
      _RiderDashboardScreenState();
}

class _RiderDashboardScreenState extends ConsumerState<RiderDashboardScreen>
    with WidgetsBindingObserver {
  // 0 = All, 1 = Pickup, 2 = To Drop, 3 = At Facility, 4 = Delivery
  int _tabIndex = 0;
  SignalRService? _signalRService;

  // Debounced search — user types, we wait 350ms, then hit the API. Keeps
  // filtering server-side per user direction ("everything should happen on
  // api end") while avoiding a request on every keystroke.
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectSignalR();
    // The 15s poll is owned solely by RiderNotifier (gated on online + fore-
    // grounded). hydrate() also seeds the online toggle from the backend.
    Future.microtask(() async {
      await ref.read(riderProvider.notifier).hydrate();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) BatteryExemption.askIfNeeded(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pause polling when backgrounded, resume (if online) on foreground.
    ref
        .read(riderProvider.notifier)
        .setForegrounded(state == AppLifecycleState.resumed);
  }

  Future<void> _connectSignalR() async {
    final token = await AuthTokenStorage.read();
    if (token == null || token.isEmpty || !mounted) return;

    final signalR = ref.read(signalRServiceProvider);
    _signalRService = signalR;
    await signalR.connect(token);
    if (!mounted) return;
    signalR.onNotification(_onSignalRNotification);
  }

  void _onSignalRNotification(Map<String, dynamic> notification) {
    if (!mounted) return;
    // Refresh jobs on any push, including OrderUpdated (cancel / reschedule /
    // delivery transitions).
    ref.read(riderProvider.notifier).loadJobs();
    ref.invalidate(riderTodaySummaryProvider);
    // OrderUpdated is a silent refresh signal — no toast for it.
    if (notification['_event'] == 'OrderUpdated') return;

    // A new pickup landed while the app is open. SignalR has no OS notification
    // of its own, so raise a real heads-up/full-screen alert (+ sound) via the
    // local-notifications layer — the same alert FCM would show if the app were
    // closed. This is what makes the bell/alert actually reach the rider.
    if (notification['_event'] == 'NewJobAvailable') {
      final urgent = notification['urgent'] == true ||
          notification['urgent'] == 'true';
      final area = notification['area'] as String?;
      final orderNumber = notification['orderNumber'] as String?;
      final orderId = notification['orderId'] as String?;
      // Always post the OS notification — covers a backgrounded app + leaves a
      // trace in the notification shade.
      LocalNotificationsService.instance.showJobAlert(
        isUrgent: urgent,
        title: LocalNotificationsService.jobAlertTitle(
          urgent: urgent,
          careKind: notification['careKind']?.toString(),
        ),
        body: urgent
            ? '${area ?? 'A customer'} needs a pickup now — accept before someone else does.'
            : 'Order ${orderNumber ?? ''} is ready to pick up.',
        orderId: orderId,
        orderNumber: orderNumber,
        area: area,
        careKind: notification['careKind']?.toString(),
      );
      // Urgent: take over the screen with the incoming-call alert (it owns the
      // looping siren + can only be cleared by a button). For a normal pickup
      // the heads-up notification above is enough — no full-screen takeover.
      if (urgent && mounted) {
        context.push('/alert',
            extra: IncomingAlertArgs(
                orderId: orderId,
                orderNumber: orderNumber,
                area: area,
                address: notification['address'] as String?,
                itemCount: (notification['itemCount'] as num?)?.toInt(),
                careKind: notification['careKind']?.toString(),
                urgent: true));
      }
      return;
    }

    final title =
        notification['title'] as String? ??
        notification['Title'] as String? ??
        'New notification';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(title),
        backgroundColor: PezvoTokens.primary,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _signalRService?.removeListener(_onSignalRNotification);
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      ref.read(riderProvider.notifier).setSearchQuery(value);
    });
  }

  String _initials(String? name) {
    if (name == null || name.trim().isEmpty) return 'R';
    final parts = name.trim().split(' ');
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(riderProvider);
    final jobs = state.jobs;
    // All three lists are pre-partitioned by the server (see
    // RiderService.GetRiderJobsAsync). The client does no status filtering —
    // tabs are a direct render of the API response so totals always match.
    final pickupJobs = jobs?.pickupJobs ?? const <AssignmentModel>[];
    final toDropRaw = jobs?.toDropJobs ?? const <AssignmentModel>[];
    final atFacilityRaw = jobs?.atFacilityJobs ?? const <AssignmentModel>[];
    final deliveryJobs = jobs?.deliveryJobs ?? const <AssignmentModel>[];

    final pickupTagged = pickupJobs
        .map((j) => _TaggedJob(j, 'pickup'))
        .toList();
    final toDropTagged = toDropRaw.map((j) => _TaggedJob(j, 'pickup')).toList();
    final atFacilityTagged = atFacilityRaw
        .map((j) => _TaggedJob(j, 'atFacility'))
        .toList();
    final deliveryTagged = deliveryJobs
        .map((j) => _TaggedJob(j, 'delivery'))
        .toList();

    // "All" tab shows every active/in-flight assignment across all buckets.
    final all = <_TaggedJob>[
      ...pickupTagged,
      ...toDropTagged,
      ...atFacilityTagged,
      ...deliveryTagged,
    ];

    late final List<_TaggedJob> activeList;
    switch (_tabIndex) {
      case 1:
        activeList = pickupTagged;
        break;
      case 2:
        activeList = toDropTagged;
        break;
      case 3:
        activeList = atFacilityTagged;
        break;
      case 4:
        activeList = deliveryTagged;
        break;
      default:
        activeList = all;
    }

    // Express first, then Premium, then by pickup slot; then urgent first,
    // then newest first (order number PZV-YYYYMMDD-NNNN sorts
    // chronologically, so a descending compare = most recent on top).
    final now = DateTime.now();
    final filter = ref.watch(riderJobFilterProvider);
    final filterOptions = buildOpsFilterOptions(
      activeList,
      _tagsOf,
      filter,
      now,
      premiumChip: CareFilter.premiumOrExpress,
    );
    final shownList = sortOps(
      applyOpsFilter(activeList, _tagsOf, filter, now),
      _tagsOf,
      now,
      then: (a, b) {
        final ua = a.job.order?.isUrgent == true ? 1 : 0;
        final ub = b.job.order?.isUrgent == true ? 1 : 0;
        if (ua != ub) return ub - ua;
        return (b.job.order?.orderNumber ?? '')
            .compareTo(a.job.order?.orderNumber ?? '');
      },
    );

    final cols = PezvoBreakpoints.cardColumns(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _appBar(state),
      body: PhoneColumn(
        child: RefreshIndicator(
          color: PezvoTokens.primary,
          onRefresh: () {
            ref.invalidate(riderTodaySummaryProvider);
            return ref.read(riderProvider.notifier).loadJobs();
          },
          child: ListView(
            padding: const EdgeInsets.only(top: 14, bottom: 80),
            children: [
              const DailyAlarmCheckCard(accountRoute: '/rider/account'),
              _todaySummary(jobs),
              _searchBar(),
              PezvoTabRow(
                labels: [
                  'All · ${all.length}',
                  'Pickup${pickupTagged.isEmpty ? '' : ' · ${pickupTagged.length}'}',
                  'To Drop${toDropTagged.isEmpty ? '' : ' · ${toDropTagged.length}'}',
                  'Facility${atFacilityTagged.isEmpty ? '' : ' · ${atFacilityTagged.length}'}',
                  'Delivery${deliveryTagged.isEmpty ? '' : ' · ${deliveryTagged.length}'}',
                ],
                activeIndex: _tabIndex,
                onTap: (i) => setState(() => _tabIndex = i),
              ),
              if (activeList.isNotEmpty || filter.isActive)
                RiderFilterBar(
                  options: filterOptions,
                  filter: filter,
                  onChanged: (f) =>
                      ref.read(riderJobFilterProvider.notifier).state = f,
                ),
              if (state.isLoading && state.jobs == null)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: PezvoTokens.primary,
                    ),
                  ),
                )
              else if (state.error != null && state.jobs == null)
                _error(state.error!)
              else if (activeList.isEmpty &&
                  !state.isOnline &&
                  (state.searchQuery ?? '').isEmpty)
                _offline()
              else if (activeList.isEmpty)
                _empty(_emptyKind(_tabIndex, state.searchQuery))
              else if (shownList.isEmpty)
                _noFilterMatch()
              else
                for (final g in groupBySlot(shownList, _tagsOf, now)) ...[
                  _slotHeading(g),
                  _jobList(g.items, cols),
                ],
            ],
          ),
        ),
      ),
    );
  }

  static OpsTags _tagsOf(_TaggedJob t) => riderJobTags(t.job, t.type);

  /// "2–4 PM · NOW · 4 JOBS" heading above each slot group.
  Widget _slotHeading(SlotGroup<_TaggedJob> g) {
    final color = switch (g.kind) {
      SlotGroupKind.now => PezvoTokens.primary,
      SlotGroupKind.late => PezvoTokens.red,
      _ => AppColors.textSecondary,
    };
    return Padding(
      key: ValueKey('slot-group-${g.kind.name}-${g.slot?.key ?? ''}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Text(
        g.title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
    );
  }

  Widget _noFilterMatch() => Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
        child: Column(
          children: [
            Icon(Icons.filter_alt_off_outlined,
                size: 40, color: AppColors.textHint),
            const SizedBox(height: 10),
            Text(
              'No jobs match these filters',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: () => ref.read(riderJobFilterProvider.notifier).state =
                    const OpsListFilter(),
                child: const Text('Clear filters'),
              ),
            ),
          ],
        ),
      );

  /// Renders the job cards either as a vertical list (phone, 1 col) or a
  /// responsive grid (tablet, 2-3 cols).
  Widget _jobList(List<_TaggedJob> list, int cols) {
    if (cols == 1) {
      return Column(
        children: list.map((t) => _jobCard(t.job, t.type)).toList(),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: LayoutBuilder(
        builder: (context, c) {
          const gap = 12.0;
          final cardWidth = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final t in list)
                SizedBox(
                  width: cardWidth,
                  child: _jobCard(t.job, t.type, grid: true),
                ),
            ],
          );
        },
      ),
    );
  }

  // ── App bar (wireframe Screen 2) ──────────────────────────────────────────
  // Avatar + Name + "Available" dot + Switch + Bell. Wrapped in PhoneColumn
  // so it aligns with the body on tablets.
  PreferredSizeWidget _appBar(RiderState state) {
    final name = ref.watch(authProvider).userName ?? 'Rider';
    return PreferredSize(
      preferredSize: const Size.fromHeight(72),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
        ),
        child: SafeArea(
          bottom: false,
          child: PhoneColumn(
            background: AppColors.surface,
            child: SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    // Avatar with initials
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: PezvoTokens.primary.withValues(alpha: .12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _initials(name),
                        style: const TextStyle(
                          color: PezvoTokens.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Name + status
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: state.isOnline
                                      ? PezvoTokens.green
                                      : PezvoTokens.textHint,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                state.isOnline ? 'Available' : 'Offline',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: state.isOnline
                                      ? PezvoTokens.green
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Availability switch
                    Transform.scale(
                      scale: 0.9,
                      child: Switch(
                        value: state.isOnline,
                        onChanged: (_) => ref
                            .read(riderProvider.notifier)
                            .toggleAvailability(),
                        activeColor: Colors.white,
                        activeTrackColor: PezvoTokens.green,
                        inactiveThumbColor: Colors.white,
                        inactiveTrackColor: const Color(0xFFC3D2D0),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('open-lookup'),
                      icon: const Icon(
                        Icons.manage_search,
                        color: PezvoTokens.primary,
                        size: 26,
                      ),
                      tooltip: 'Scan lookup',
                      onPressed: () => context.push('/lookup'),
                    ),
                    // Bell (notifications placeholder — long press to logout)
                    IconButton(
                      icon: const Icon(
                        Icons.notifications_none,
                        color: PezvoTokens.amber,
                        size: 24,
                      ),
                      tooltip: 'Notifications',
                      onPressed: () {},
                      onLongPress: null,
                    ),
                    // Logout (kept accessible as a small trailing icon)
                    IconButton(
                      icon: Icon(
                        Icons.logout,
                        color: AppColors.textHint,
                        size: 18,
                      ),
                      tooltip: 'Log out',
                      onPressed: () async {
                        await ref.read(authProvider.notifier).logout();
                        if (context.mounted) context.go('/login');
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Job card (wireframe Screen 2) ─────────────────────────────────────────
  // Layout:
  //   Row1: "PR-xxxx · Pickup"        NEW / READY / SCHEDULED chip
  //   Row2: "Customer · City"
  //   Row3: "Slot HH:MM – HH:MM"  (or "Express · by HH:MM")
  //   Row4: "📦 N garments · X.X km"                 ₹amount
  Widget _riderInfoRow(IconData icon, String text, {VoidCallback? onTap, bool highlight = false}) {
    final row = Padding(
      padding: EdgeInsets.only(top: 6, bottom: onTap != null ? 6 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: highlight ? AppColors.primary : AppColors.textHint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: highlight ? AppColors.primary : AppColors.textSecondary,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Text('Call',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary)),
            const SizedBox(width: 4),
            Icon(Icons.call, size: 16, color: AppColors.primary),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    // ≥44px tall tap target for the call row.
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(alignment: Alignment.centerLeft, child: row),
      ),
    );
  }

  Future<void> _callPhone(String phone) async {
    final uri = Uri.parse('tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
    try {
      if (await canLaunchUrl(uri)) await launchUrl(uri);
    } catch (_) {}
  }

  Widget _jobCard(AssignmentModel job, String type, {bool grid = false}) {
    // Server sends 'Offered' for new offers. Keep 'Available' as a legacy
    // alias so older payloads still light up the NEW chip.
    final isAvailable = job.status == 'Offered' || job.status == 'Available';
    final isAtFacility = type == 'atFacility';
    final isPickup = type == 'pickup' || isAtFacility;
    final isInTransit = job.status == 'InTransitToFacility';

    final orderNumber = job.order?.orderNumber ?? '--';
    final typeLabel = isAtFacility
        ? 'At Facility'
        : (isPickup ? 'Pickup' : 'Delivery');
    final customer = job.customer?.name ?? 'Customer';
    final city = riderJobTags(job, type).area ??
        job.address?.city ??
        job.address?.addressLine1 ??
        '';
    final subtitle = city.isEmpty ? customer : '$customer · $city';

    String slotLine;
    if (isPickup && job.order?.isUrgent == true) {
      slotLine = '\u{26A1} Urgent · ASAP pickup';
    } else if (isAtFacility) {
      slotLine = 'Processing at facility';
    } else if (!isPickup && job.order?.deliverySlot != null) {
      // Delivery time agreed with the customer.
      slotLine = deliverSlotLine(job.order!.deliverySlot!, DateTime.now());
    } else if (job.order?.isExpressDelivery == true) {
      slotLine = 'Express · priority';
    } else if (isPickup &&
        job.order?.pickupSlotDisplay != null &&
        job.order!.pickupSlotDisplay!.isNotEmpty) {
      slotLine = 'Slot ${job.order!.pickupSlotDisplay}';
    } else if (isPickup) {
      slotLine = 'Pickup scheduled';
    } else {
      // Delivery: distinguish a fresh offer from an in-flight run. Showing
      // "Out for delivery" on an Offered card made it look like the job had
      // already started when the rider hadn't even accepted it.
      slotLine = isAvailable
          ? 'New delivery · tap to accept'
          : 'Out for delivery';
    }

    final count = job.order?.garmentCount ?? 0;
    final payout = isAtFacility ? null : job.payoutAmount;

    // "Scheduled" pickups are the rider's primary work — they've already
    // accepted the offer and need to physically go and collect. Treat that
    // state as the headline action: bigger primary chip + accent border on
    // the card so it pops out of the list at a glance.
    final isReady = job.order?.status == 'ReadyForDelivery';
    final isScheduled =
        isPickup && !isAvailable && !isInTransit && !isAtFacility;

    final statusChipLabel = isAtFacility
        ? 'IN PROCESS'
        : isAvailable
        ? 'NEW'
        : isInTransit
        ? 'TO DROP'
        : isScheduled
        ? 'SCHEDULED'
        : (isReady ? 'READY' : 'OUT FOR DELIVERY');
    // Color code (top-to-bottom = lifecycle):
    //   NEW         amber  – needs immediate decision
    //   SCHEDULED   teal   – primary, the rider's next pickup
    //   TO DROP     blue   – in transit back to facility
    //   IN PROCESS  grey   – passive, waiting on facility
    //   READY       green  – delivery is ready to go out
    //   OUT         purple – delivery in flight
    final statusChipColor = isAtFacility
        ? PezvoChipColor.grey
        : isAvailable
        ? PezvoChipColor.amber
        : isInTransit
        ? PezvoChipColor.blue
        : isScheduled
        ? PezvoChipColor.teal
        : (isReady ? PezvoChipColor.green : PezvoChipColor.purple);

    final tags = riderJobTags(job, type);
    final care = tags.care;
    // Premium gold / Express orange win over the "scheduled" teal border.
    final cardBorder = CareKindColors.border(care) ??
        (isScheduled
            ? const BorderSide(color: PezvoTokens.primary, width: 2)
            : null);

    // One clear next action + where the rider is in the job.
    final next = riderNextStep(job);

    return PezvoCard(
      margin: grid ? EdgeInsets.zero : const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.all(16),
      border: cardBorder,
      background: CareKindColors.tint(care),
      onTap: () {
        // The rider is acting on a job — silence the urgent siren.
        UrgentAlarmService.instance.stop();
        // At Facility cards are read-only — there's nothing for the rider to
        // act on until a delivery assignment comes in. Tapping is a no-op.
        if (isAtFacility) return;
        if (isAvailable) {
          // Offered assignment: take the rider into the full-screen Job
          // Offer takeover (with countdown + accept/decline). The offer
          // screen is no longer auto-pushed from the dashboard — we only
          // show the timer when the rider explicitly taps a scheduled
          // offer, so unaccepted jobs sit quietly in the list instead of
          // hijacking the UI.
          context.push('/rider/offer', extra: job);
        } else if (isInTransit) {
          context.push('/rider/job/${job.id}/drop');
        } else if (isPickup) {
          context.push('/rider/job/${job.id}');
        } else {
          context.push('/rider/delivery/${job.id}');
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: order number · type + status chip
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '#$orderNumber',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: '  ·  $typeLabel',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isPickup && job.order?.isUrgent == true) ...[
                const PezvoChip(
                  label: 'URGENT',
                  color: PezvoChipColor.red,
                  icon: Icons.bolt,
                ),
                const SizedBox(width: 6),
              ],
              PezvoChip(label: statusChipLabel, color: statusChipColor),
            ],
          ),
          if (care != CareKind.regular) ...[
            const SizedBox(height: 8),
            CareKindChip(kind: care),
          ],
          const SizedBox(height: 10),

          // Row 2: subtitle — customer · city
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),

          // Row 3: slot line
          Text(
            slotLine,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          CareKindLines(
            kind: care,
            cueFor: riderCueFor(type),
            premiumCount: tags.premiumCount,
            totalCount: tags.totalCount,
          ),
          // Full pickup address + tap-to-call phone (useful for the leg).
          if ((job.address?.addressLine1 ?? '').isNotEmpty)
            _riderInfoRow(Icons.location_on_outlined,
                [job.address?.addressLine1, job.address?.city].where((p) => (p ?? '').isNotEmpty).join(', ')),
          if (((job.customer?.phone ?? job.customer?.maskedPhone) ?? '').isNotEmpty)
            _riderInfoRow(Icons.phone_outlined, (job.customer?.phone ?? job.customer?.maskedPhone)!,
                onTap: () => _callPhone((job.customer?.phone ?? job.customer?.maskedPhone)!), highlight: true),
          const SizedBox(height: 14),

          // Row 4: garments · distance           ₹amount
          Row(
            children: [
              const Text('📦 ', style: TextStyle(fontSize: 13)),
              Text(
                '$count garments',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (payout != null)
                Text(
                  '₹${payout.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: PezvoTokens.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          RiderStepProgress(step: next, dense: true),
          if (next.hasAction) ...[
            const SizedBox(height: 12),
            RiderNextStepButton(step: next),
          ] else if (isAtFacility) ...[
            const SizedBox(height: 8),
            Text(
              'Nothing to do now. The shop is cleaning this order.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  // ── Today summary (pickups / deliveries / cash) ──────────────────────────
  Widget _todaySummary(RiderJobsResponse? jobs) {
    final async = ref.watch(riderTodaySummaryProvider);
    final s = async.valueOrNull;
    String money(double v) => '₹${v.toStringAsFixed(0)}';
    final tiles = <(String, String, Color)>[
      ('Pickups done', s == null ? '–' : '${s.pickupsDone}', PezvoTokens.primary),
      ('Deliveries done', s == null ? '–' : '${s.deliveriesDone}', PezvoTokens.green),
      ('Cash collected', s == null ? '–' : money(s.cashCollected), PezvoTokens.amber),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Today',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            tiles[i].$2,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: tiles[i].$3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tiles[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (s != null && s.upiCollected > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Plus ${money(s.upiCollected)} by UPI',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
          if (async.hasError && s == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                // Older API without the summary endpoint: fall back to the
                // completed count the jobs feed already carries.
                'Jobs finished today: ${jobs?.completedToday ?? 0}',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  // ── Empty / error states ──────────────────────────────────────────────────
  // Maps the current tab + active search into a key used by `_empty`.
  // Search overrides tab-specific messaging so the rider understands an empty
  // list is because of their query, not because there's no work.
  String _emptyKind(int tabIndex, String? search) {
    if (search != null && search.isNotEmpty) return 'search';
    switch (tabIndex) {
      case 1:
        return 'pickup';
      case 2:
        return 'drop';
      case 3:
        return 'facility';
      case 4:
        return 'delivery';
      default:
        return 'pickup';
    }
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: TextField(
          controller: _searchController,
          onChanged: _onSearchChanged,
          style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search by order number',
            hintStyle: TextStyle(fontSize: 13, color: AppColors.textHint),
            prefixIcon: Icon(
              Icons.search,
              size: 20,
              color: AppColors.textSecondary,
            ),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      _searchDebounce?.cancel();
                      ref.read(riderProvider.notifier).setSearchQuery(null);
                    },
                  ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 12,
            ),
          ),
        ),
      ),
    );
  }

  // Riders added from the admin Staff page start offline, and offline riders
  // get no new pickup offers. Say so plainly instead of "No jobs".
  Widget _offline() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_outlined,
              size: 56, color: PezvoTokens.textHint.withValues(alpha: .8)),
          const SizedBox(height: 14),
          const Text(
            "You're offline",
            style: TextStyle(
              fontSize: 17,
              color: PezvoTokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Go online to start getting pickup and delivery jobs.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: PezvoTokens.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () =>
                  ref.read(riderProvider.notifier).toggleAvailability(),
              icon: const Icon(Icons.power_settings_new),
              label: const Text('Go online'),
              style: ElevatedButton.styleFrom(
                backgroundColor: PezvoTokens.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _empty(String type) => Padding(
    padding: const EdgeInsets.only(top: 60),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _emptyIcon(type),
            size: 60,
            color: PezvoTokens.textHint.withValues(alpha: .6),
          ),
          const SizedBox(height: 14),
          Text(
            _emptyMessage(type),
            style: const TextStyle(
              fontSize: 15,
              color: PezvoTokens.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pull down to refresh',
            style: TextStyle(fontSize: 13, color: PezvoTokens.textHint),
          ),
        ],
      ),
    ),
  );

  IconData _emptyIcon(String type) {
    switch (type) {
      case 'pickup':
        return Icons.upload_file_outlined;
      case 'drop':
        return Icons.inventory_2_outlined;
      case 'facility':
        return Icons.store_mall_directory_outlined;
      case 'delivery':
        return Icons.local_shipping_outlined;
      case 'search':
        return Icons.search_off;
      default:
        return Icons.inbox_outlined;
    }
  }

  String _emptyMessage(String type) {
    switch (type) {
      case 'pickup':
        return 'No pickup jobs right now';
      case 'drop':
        return 'Nothing to drop at the shop';
      case 'facility':
        return 'No orders being cleaned right now';
      case 'delivery':
        return 'No delivery jobs right now';
      case 'search':
        return 'No orders match your search';
      default:
        return 'Nothing here yet';
    }
  }

  Widget _error(String message) => Padding(
    padding: const EdgeInsets.only(top: 60),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: PezvoTokens.red, size: 44),
          const SizedBox(height: 10),
          Text(
            message,
            style: const TextStyle(
              color: PezvoTokens.textSecondary,
              fontSize: 12,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          BtnPrimary(
            label: 'Retry',
            onPressed: () => ref.read(riderProvider.notifier).loadJobs(),
          ),
        ],
      ),
    ),
  );
}

/// Internal helper: pairs an assignment with its resolved type so the "All"
/// tab can mix pickups and deliveries while each card still knows where to
/// navigate on tap.
class _TaggedJob {
  final AssignmentModel job;
  final String type; // 'pickup' | 'delivery'
  const _TaggedJob(this.job, this.type);
}
