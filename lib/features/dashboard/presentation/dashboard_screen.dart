import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/services/communication_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/meeting_card.dart';
import '../../../core/widgets/quick_create_sheet.dart';
import '../../../core/widgets/summary_card.dart';
import '../../../data/models/client.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/followup.dart';
import '../../../data/models/meeting.dart';
import '../../../data/providers/app_providers.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  ScheduleFilter _scheduleFilter = ScheduleFilter.smart;
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final meetingsAsync = ref.watch(meetingsProvider);
    final metrics = ref.watch(dashboardMetricsProvider);
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';

    final now = _now;
    final sortedSchedule = DashboardScheduleSorter.sortAndFilter(
      metrics.todaySchedule,
      now: now,
      filter: _scheduleFilter,
    );
    final sortedFollowups =
        DashboardScheduleSorter.sortFollowups(metrics.todayFollowups, now);
    final firstName = user?.name.split(' ').first ?? 'there';
    final greeting = '${DateTimeUtils.greetingForHour(now.hour)}, $firstName';
    final compactDate = DateFormat('EEEE, d MMMM').format(now);
    final headerSubtitle = user != null && user.companyCode.isNotEmpty
        ? '$compactDate · ${user.effectiveCompanyName} (${user.companyCode})'
        : compactDate;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            final uid = ref.read(currentUserIdProvider);
            if (uid != null) {
              await ref.read(reminderEngineProvider).evaluateDueReminders(uid);
            }
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 108),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Minimal Apple-style Top Header
                    AppHeader(
                      title: greeting,
                      subtitle: headerSubtitle,
                      actions: [
                        AppIconButton(
                          icon: LucideIcons.search,
                          tooltip: 'Search',
                          onPressed: () => showSearch(
                            context: context,
                            delegate: _GlobalSearchDelegate(ref),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppIconButton(
                          icon: LucideIcons.bell,
                          tooltip: 'Notifications',
                          badgeCount: metrics.unreadNotificationsCount,
                          onPressed: () => context.push('/notifications'),
                        ),
                        const SizedBox(width: 10),
                        Semantics(
                          button: true,
                          label: 'Profile',
                          child: InkWell(
                            onTap: () => context.push('/profile'),
                            borderRadius: BorderRadius.circular(20),
                            child: AppAvatar(
                              name: user?.name ?? 'SmartMeet',
                              radius: 19,
                              isPrimary: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Today's Overview: 2 Primary Sales Metrics (Visits & Follow-ups)
                    Row(
                      children: [
                        Expanded(
                          child: SummaryCard(
                            title: 'Visits',
                            count: metrics.todayVisitsCount,
                            icon: LucideIcons.mapPin,
                            accentColor: AppColors.accentTeal,
                            softBackground: AppColors.accentTealSoft,
                            onTap: () => context.go('/visits'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SummaryCard(
                            title: 'Follow-ups',
                            count: metrics.pendingFollowupsCount,
                            icon: LucideIcons.repeat,
                            accentColor: AppColors.accentAmber,
                            softBackground: AppColors.accentAmberSoft,
                            onTap: () => context.go('/followups'),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 22),

                    // Compact Overdue Follow-ups Section (only when present)
                    if (metrics.overdueFollowups.isNotEmpty) ...[
                      _OverdueStrip(
                        overdueFollowups: metrics.overdueFollowups,
                        use24h: use24h,
                        datePattern: datePattern,
                      ),
                      const SizedBox(height: 22),
                    ],

                    // Responsive Split on Large Screens
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 860;
                        final scheduleCol = _TodayScheduleList(
                          meetingsAsync: meetingsAsync,
                          rawTodaySchedule: metrics.todaySchedule,
                          filteredSchedule: sortedSchedule,
                          selectedFilter: _scheduleFilter,
                          now: now,
                          onFilterChanged: (f) =>
                              setState(() => _scheduleFilter = f),
                          use24h: use24h,
                          datePattern: datePattern,
                        );
                        final secondaryCol = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (sortedFollowups.isNotEmpty) ...[
                              _TodayFollowupsCompact(
                                followups: sortedFollowups,
                                use24h: use24h,
                                now: now,
                              ),
                              const SizedBox(height: 20),
                            ],
                            _UpcomingCompactList(
                              upcoming: metrics.upcomingMeetings,
                              use24h: use24h,
                              datePattern: datePattern,
                            ),
                          ],
                        );

                        if (!isWide) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              scheduleCol,
                              if (sortedFollowups.isNotEmpty) ...[
                                const SizedBox(height: 22),
                                _TodayFollowupsCompact(
                                  followups: sortedFollowups,
                                  use24h: use24h,
                                  now: now,
                                ),
                              ],
                              if (metrics.upcomingMeetings.isNotEmpty) ...[
                                const SizedBox(height: 22),
                                _UpcomingCompactList(
                                  upcoming: metrics.upcomingMeetings,
                                  use24h: use24h,
                                  datePattern: datePattern,
                                ),
                              ],
                            ],
                          );
                        }

                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: scheduleCol),
                            const SizedBox(width: 20),
                            Expanded(child: secondaryCol),
                          ],
                        );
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
}

class _OverdueStrip extends ConsumerWidget {
  const _OverdueStrip({
    required this.overdueFollowups,
    required this.use24h,
    required this.datePattern,
  });

  final List<Followup> overdueFollowups;
  final bool use24h;
  final String datePattern;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Overdue Follow-ups',
          count: overdueFollowups.length,
          actionLabel: 'See all',
          onAction: () => context.go('/followups'),
        ),
        const SizedBox(height: 8),
        ...overdueFollowups.take(2).map(
              (f) => AppCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                borderColor: AppColors.danger.withValues(alpha: 0.28),
                onTap: () => f.meetingId.isNotEmpty
                    ? context.push('/meetings/${f.meetingId}')
                    : context.go('/followups'),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.clientName,
                            style: theme.textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${DateTimeUtils.formatDate(f.followupDate, pattern: 'dd MMM')} • ${DateTimeUtils.formatTimeStringDisplay(f.followupTime, use24Hour: use24h)}${f.description.isNotEmpty ? ' · ${f.description}' : ''}',
                            style: theme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppIconButton(
                      icon: LucideIcons.check,
                      tooltip: 'Mark Complete',
                      size: 34,
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(smartMeetControllerProvider)
                            .completeFollowup(f);
                      },
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _TodayScheduleList extends ConsumerWidget {
  const _TodayScheduleList({
    required this.meetingsAsync,
    required this.rawTodaySchedule,
    required this.filteredSchedule,
    required this.selectedFilter,
    required this.now,
    required this.onFilterChanged,
    required this.use24h,
    required this.datePattern,
  });

  final AsyncValue<List<Meeting>> meetingsAsync;
  final List<Meeting> rawTodaySchedule;
  final List<Meeting> filteredSchedule;
  final ScheduleFilter selectedFilter;
  final DateTime now;
  final ValueChanged<ScheduleFilter> onFilterChanged;
  final bool use24h;
  final String datePattern;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nextCount = rawTodaySchedule
        .where((m) => DashboardScheduleSorter.bucketOf(m, now) == 0)
        .length;
    final missedCount = rawTodaySchedule
        .where((m) => DashboardScheduleSorter.bucketOf(m, now) == 1)
        .length;
    final pastCount = rawTodaySchedule
        .where((m) => DashboardScheduleSorter.bucketOf(m, now) == 2)
        .length;

    String chipLabel(ScheduleFilter f) {
      return switch (f) {
        ScheduleFilter.smart => f.label,
        ScheduleFilter.nextUp => 'Next Up ($nextCount)',
        ScheduleFilter.missed => 'Missed ($missedCount)',
        ScheduleFilter.past => 'Done / Past ($pastCount)',
      };
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: "Today's Schedule",
          count: filteredSchedule.length,
          actionLabel: 'Add',
          onAction: () => showQuickCreateSheet(context),
        ),
        if (rawTodaySchedule.isNotEmpty) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ScheduleFilter.values.map((f) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(chipLabel(f)),
                    selected: selectedFilter == f,
                    onSelected: (_) => onFilterChanged(f),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (meetingsAsync.isLoading)
          const AppLoadingState(itemCount: 3)
        else if (rawTodaySchedule.isEmpty)
          AppEmptyState(
            icon: LucideIcons.calendar,
            title: 'Nothing scheduled today',
            subtitle: 'Tap + to log an instant visit or schedule a follow-up.',
            actionLabel: 'New Entry',
            onAction: () => showQuickCreateSheet(context),
          )
        else if (filteredSchedule.isEmpty)
          AppEmptyState(
            icon: LucideIcons.filter,
            title: 'No items in ${selectedFilter.label}',
            subtitle: 'Switch to Priority & Time to view all today entries.',
            actionLabel: 'Show All',
            onAction: () => onFilterChanged(ScheduleFilter.smart),
          )
        else
          ...filteredSchedule.map((meeting) {
            final bucket = DashboardScheduleSorter.bucketOf(meeting, now);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Opacity(
                opacity: bucket == 2 ? 0.72 : 1.0,
                child: MeetingCard(
                  meeting: meeting,
                  use24Hour: use24h,
                  datePattern: datePattern,
                  onTap: () => context.push('/meetings/${meeting.id}'),
                  onCallTap: () =>
                      CommunicationService.callClient(context, meeting.mobile),
                  onStatusSelected: (newStatus) async {
                    final note = await showStatusNoteDialog(
                      context,
                      statusLabel: newStatus.label,
                    );
                    if (note == null) return;
                    await ref
                        .read(smartMeetControllerProvider)
                        .updateMeetingStatus(
                          meeting: meeting,
                          newStatus: newStatus,
                          note: note,
                        );
                    if (context.mounted &&
                        (newStatus == MeetingStatus.notAvailable ||
                            newStatus == MeetingStatus.completed)) {
                      final offer = await showConfirmDialog(
                        context,
                        title: newStatus == MeetingStatus.notAvailable
                            ? 'Client Not Available'
                            : 'Meeting Completed',
                        message:
                            'Schedule a follow-up reminder for this client?',
                        confirmLabel: 'Create Follow-up',
                      );
                      if (offer && context.mounted) {
                        context.push(
                          '/meetings/new?type=${EntryType.followup.key}&clientId=${meeting.clientId}',
                        );
                      }
                    }
                  },
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _TodayFollowupsCompact extends StatelessWidget {
  const _TodayFollowupsCompact({
    required this.followups,
    required this.use24h,
    required this.now,
  });

  final List<Followup> followups;
  final bool use24h;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: "Today's Follow-ups",
          count: followups.length,
          actionLabel: 'All',
          onAction: () => context.go('/followups'),
        ),
        const SizedBox(height: 8),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: List.generate(followups.length, (i) {
              final f = followups[i];
              final isPast = f.scheduledDateTime.isBefore(now);
              final timeStr = DateTimeUtils.formatTimeStringDisplay(
                f.followupTime,
                use24Hour: use24h,
              );
              return Column(
                children: [
                  InkWell(
                    onTap: () => f.meetingId.isNotEmpty
                        ? context.push('/meetings/${f.meetingId}')
                        : context.go('/followups'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Text(
                            timeStr,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: isPast
                                  ? AppColors.danger
                                  : AppColors.warning,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              f.businessName.isNotEmpty
                                  ? '${f.clientName} · ${f.businessName}'
                                  : f.clientName,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(LucideIcons.chevronRight,
                              size: 15, color: AppColors.textMutedLight),
                        ],
                      ),
                    ),
                  ),
                  if (i < followups.length - 1) const Divider(height: 1),
                ],
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _UpcomingCompactList extends StatelessWidget {
  const _UpcomingCompactList({
    required this.upcoming,
    required this.use24h,
    required this.datePattern,
  });

  final List<Meeting> upcoming;
  final bool use24h;
  final String datePattern;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          title: 'Upcoming',
          actionLabel: 'Calendar',
          onAction: () => context.go('/calendar'),
        ),
        const SizedBox(height: 8),
        if (upcoming.isEmpty)
          const AppEmptyState(
            icon: LucideIcons.calendar,
            title: 'No upcoming meetings',
            subtitle: 'Future meetings and visits appear here.',
          )
        else
          ...upcoming.take(4).map(
                (m) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MeetingCard(
                    meeting: m,
                    use24Hour: use24h,
                    datePattern: datePattern,
                    showDate: true,
                    onTap: () => context.push('/meetings/${m.id}'),
                    onCallTap: () =>
                        CommunicationService.callClient(context, m.mobile),
                  ),
                ),
              ),
      ],
    );
  }
}

class _GlobalSearchDelegate extends SearchDelegate<void> {
  _GlobalSearchDelegate(this.ref);

  final WidgetRef ref;

  @override
  String get searchFieldLabel => 'Search meetings or clients...';

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(LucideIcons.x, size: 18),
          onPressed: () => query = '',
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(LucideIcons.arrowLeft, size: 18),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildMatches(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildMatches(context);

  Widget _buildMatches(BuildContext context) {
    final q = query.trim().toLowerCase();
    final meetings =
        ref.read(meetingsProvider).asData?.value ?? const <Meeting>[];
    final clients = ref.read(clientsProvider).asData?.value ?? const <Client>[];

    final matchedClients = q.isEmpty
        ? clients.take(5).toList()
        : clients
            .where((c) =>
                c.name.toLowerCase().contains(q) ||
                c.businessName.toLowerCase().contains(q) ||
                c.mobile.toLowerCase().contains(q))
            .toList();

    final matchedMeetings = q.isEmpty
        ? meetings.take(5).toList()
        : meetings
            .where((m) =>
                m.clientName.toLowerCase().contains(q) ||
                m.businessName.toLowerCase().contains(q) ||
                m.purpose.toLowerCase().contains(q) ||
                m.mobile.toLowerCase().contains(q))
            .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (matchedClients.isNotEmpty) ...[
          Text('Clients', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          ...matchedClients.map(
            (c) => ListTile(
              leading: AppAvatar(name: c.name, radius: 17),
              title: Text(c.name),
              subtitle: Text('${c.businessName} • ${c.mobile}'),
              onTap: () {
                close(context, null);
                context.push('/clients/${c.id}');
              },
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (matchedMeetings.isNotEmpty) ...[
          Text('Meetings & Visits',
              style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          ...matchedMeetings.map(
            (m) => ListTile(
              leading: const Icon(LucideIcons.calendar, size: 18),
              title: Text('${m.clientName} (${m.meetingType.label})'),
              subtitle: Text(
                '${DateTimeUtils.formatDate(m.meetingDate)} • ${m.startTime}',
              ),
              onTap: () {
                close(context, null);
                context.push('/meetings/${m.id}');
              },
            ),
          ),
        ],
        if (matchedClients.isEmpty && matchedMeetings.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: Text('No matching clients or meetings.')),
          ),
      ],
    );
  }
}
