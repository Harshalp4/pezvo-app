import '../../../../core/services/fcm_service.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../data/profile_repository.dart';
import '../providers/profile_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(profileProvider.notifier).loadNotifications();
    });
  }

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('d MMM').format(dt);
  }

  String _iconForType(String type) {
    switch (type.toLowerCase()) {
      case 'order_update':
      case 'order':
        return '📦';
      case 'delivery':
        return '✅';
      // "Your coins are now Pezvo Cash" (type Coins) and Pezvo Cash credits.
      case 'coins':
      case 'coin':
      case 'wallet':
      case 'cashback':
      case 'reward':
      case 'rewards':
        return '💰';
      case 'offer':
      case 'flash_offer':
        return '🎁';
      case 'referral':
        return '👥';
      default:
        return '🔔';
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(profileProvider);
    final notifications = state.notifications;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text('Notifications', style: AppTextStyles.heading2),
        actions: [
          if (const bool.fromEnvironment('ENABLE_FIREBASE'))
            IconButton(
              tooltip: 'Enable order notifications',
              icon: const Icon(Icons.notifications_active_outlined),
              onPressed: () async {
                final allowed =
                    await ref.read(fcmServiceProvider).requestPermission();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      allowed
                          ? 'Order notifications enabled.'
                          : 'Notifications are off. You can enable them in device settings.',
                    ),
                  ),
                );
              },
            ),
          TextButton(
            onPressed:
                notifications.any((n) => !n.isRead)
                    ? () => ref.read(profileProvider.notifier).markAllRead()
                    : null,
            child: Text(
              'Mark all read',
              style: AppTextStyles.bodySmall.copyWith(
                color:
                    notifications.any((n) => !n.isRead)
                        ? context.colors.primary
                        : context.colors.textHint,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (notifications.isNotEmpty)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) async {
                if (v == 'clear') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder:
                        (dctx) => AlertDialog(
                          title: const Text('Clear all notifications?'),
                          content: const Text(
                            'This permanently removes all your notifications.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dctx, false),
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dctx, true),
                              child: const Text(
                                'Clear all',
                                style: TextStyle(color: Colors.red),
                              ),
                            ),
                          ],
                        ),
                  );
                  if (ok == true) {
                    await ref
                        .read(profileProvider.notifier)
                        .clearNotifications();
                  }
                }
              },
              itemBuilder:
                  (_) => const [
                    PopupMenuItem(value: 'clear', child: Text('Clear all')),
                  ],
            ),
        ],
      ),
      body:
          state.notificationLoading
              ? const Center(
                child: AppLoader(message: 'Loading notifications…'),
              )
              : notifications.isEmpty
              ? _EmptyNotifications()
              : RefreshIndicator(
                color: context.colors.primary,
                backgroundColor: context.colors.surface,
                onRefresh:
                    () =>
                        ref.read(profileProvider.notifier).loadNotifications(),
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  itemCount: notifications.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final n = notifications[i];
                    return Dismissible(
                      key: ValueKey(n.id),
                      direction: DismissDirection.endToStart,
                      onDismissed:
                          (_) => ref
                              .read(profileProvider.notifier)
                              .deleteNotification(n.id),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        decoration: BoxDecoration(
                          color: Colors.red.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.red,
                        ),
                      ),
                      child: _NotificationTile(
                        notification: n,
                        icon: _iconForType(n.type),
                        timeLabel: _relativeTime(n.createdAt),
                        onTap: () => _handleTap(context, n),
                      ),
                    );
                  },
                ),
              ),
    );
  }

  void _handleTap(BuildContext context, NotificationModel n) {
    if (!n.isRead) {
      ref.read(profileProvider.notifier).markAsRead(n.id);
    }
    if (n.orderId != null && n.orderId!.isNotEmpty) {
      context.push('/order/${n.orderId}/detail');
      return;
    }
    // New reward notifications: referral ones open Refer & Earn, Pezvo Cash
    // ones (coins converted, credits) open Pezvo Cash. Others just show.
    switch (n.type.toLowerCase()) {
      case 'referral':
        context.push('/referral');
      case 'coins':
      case 'coin':
      case 'wallet':
      case 'cashback':
        context.push('/wallet');
    }
  }
}

class _NotificationTile extends StatelessWidget {
  final NotificationModel notification;
  final String icon;
  final String timeLabel;
  final VoidCallback onTap;

  const _NotificationTile({
    required this.notification,
    required this.icon,
    required this.timeLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color:
          notification.isRead
              ? context.colors.surface
              : context.colors.surfaceLight,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color:
                  notification.isRead
                      ? context.colors.cardBorder
                      : context.colors.primary.withOpacity(0.2),
              width: notification.isRead ? 0.8 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: context.colors.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(icon, style: const TextStyle(fontSize: 20)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: AppTextStyles.body.copyWith(
                              fontWeight:
                                  notification.isRead
                                      ? FontWeight.normal
                                      : FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          timeLabel,
                          style: AppTextStyles.caption.copyWith(
                            color: context.colors.textHint,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.body,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.textSecondary,
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!notification.isRead) ...[
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: context.colors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.notifications_none_rounded,
            color: context.colors.textSecondary,
            size: 64,
          ),
          const SizedBox(height: 16),
          Text(
            'No notifications yet',
            style: AppTextStyles.heading3.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "When you place orders or receive offers,\nthey'll show up here.",
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textHint,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
