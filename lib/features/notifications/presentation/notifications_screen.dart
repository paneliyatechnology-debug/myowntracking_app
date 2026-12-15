import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../data/models/app_notification.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(smartMeetRepositoryProvider).refreshNotifications(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notificationsAsync = ref.watch(notificationsProvider);
    final uid = ref.watch(currentUserIdProvider) ?? '';
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification Center'),
        actions: [
          TextButton(
            onPressed: () => ref
                .read(smartMeetRepositoryProvider)
                .markAllNotificationsRead(uid),
            child: const Text('Mark all read'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: notificationsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: AppLoadingState(),
          ),
          error: (e, _) =>
              Center(child: Text('Error loading notifications: $e')),
          data: (all) {
            final items = _unreadOnly
                ? all.where((n) => !n.isRead).toList()
                : all;

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<bool>(
                          segments: [
                            ButtonSegment(
                              value: false,
                              label: Text('All (${all.length})'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text(
                                'Unread (${all.where((n) => !n.isRead).length})',
                              ),
                            ),
                          ],
                          selected: {_unreadOnly},
                          onSelectionChanged: (set) =>
                              setState(() => _unreadOnly = set.first),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => ref
                        .read(smartMeetRepositoryProvider)
                        .refreshNotifications(),
                    child: items.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            children: [
                              AppEmptyState(
                                icon: LucideIcons.bellOff,
                                title: _unreadOnly
                                    ? 'No unread notifications'
                                    : 'No notifications yet',
                                subtitle:
                                    'Staff activity alerts, reminders, and announcements appear here.',
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final n = items[index];
                            return Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 820,
                                ),
                                child: _NotificationCard(
                                  notification: n,
                                  datePattern: datePattern,
                                  use24h: use24h,
                                  theme: theme,
                                  onOpen: () {
                                    if (!n.isRead) {
                                      unawaited(
                                        ref
                                            .read(smartMeetRepositoryProvider)
                                            .markNotificationRead(uid, n.id)
                                            .catchError((_) {}),
                                      );
                                    }
                                    final route = n.resolvedRoute;
                                    if (route != null &&
                                        route.startsWith('/') &&
                                        route != '/' &&
                                        route != '/notifications') {
                                      if (route.startsWith('/followups')) {
                                        context.go(route);
                                      } else {
                                        context.push(route);
                                      }
                                      return;
                                    }
                                    unawaited(
                                      showDialog<void>(
                                        context: context,
                                        builder: (dialogCtx) => AlertDialog(
                                          title: Text(n.title),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(n.body),
                                              const SizedBox(height: 12),
                                              Text(
                                                DateTimeUtils.formatDateTime(
                                                  n.scheduledAt,
                                                  datePattern: datePattern,
                                                  use24Hour: use24h,
                                                ),
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(dialogCtx).pop(),
                                              child: const Text('Close'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                  onMarkRead: () => ref
                                      .read(smartMeetRepositoryProvider)
                                      .markNotificationRead(uid, n.id),
                                  onDelete: () => ref
                                      .read(smartMeetRepositoryProvider)
                                      .deleteNotification(uid, n.id),
                                ),
                              ),
                            );
                          },
                        ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.datePattern,
    required this.use24h,
    required this.theme,
    required this.onOpen,
    required this.onMarkRead,
    required this.onDelete,
  });

  final AppNotification notification;
  final String datePattern;
  final bool use24h;
  final ThemeData theme;
  final VoidCallback onOpen;
  final VoidCallback onMarkRead;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final icon = switch (notification.type) {
      AppNotificationType.overdueReminder => LucideIcons.alertTriangle,
      AppNotificationType.visitReminder ||
      AppNotificationType.visitCompleted ||
      AppNotificationType.employeeCheckIn ||
      AppNotificationType.employeeCheckOut => LucideIcons.mapPin,
      AppNotificationType.visitApproved => LucideIcons.checkCheck,
      AppNotificationType.visitRejected => LucideIcons.xCircle,
      AppNotificationType.followupReminder => LucideIcons.repeat,
      _ => LucideIcons.bell,
    };

    final isDark = theme.brightness == Brightness.dark;
    final iconColor = isDark ? AppColors.white : AppColors.charcoal;

    return AppCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(14),
      borderColor: notification.isRead
          ? null
          : iconColor.withValues(alpha: 0.35),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: iconColor),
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
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (!notification.isRead)
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(notification.body, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  DateTimeUtils.formatDateTime(
                    notification.scheduledAt,
                    datePattern: datePattern,
                    use24Hour: use24h,
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'read') onMarkRead();
              if (v == 'delete') onDelete();
              if (v == 'open') onOpen();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'open', child: Text('Open')),
              if (!notification.isRead)
                const PopupMenuItem(value: 'read', child: Text('Mark as Read')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(LucideIcons.moreHorizontal, size: 17),
            ),
          ),
        ],
      ),
    );
  }
}
