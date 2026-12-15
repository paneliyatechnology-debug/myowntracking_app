import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/services/communication_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/meeting_card.dart';
import '../../../core/widgets/quick_create_sheet.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/followup.dart';
import '../../../data/models/meeting.dart';
import '../../../data/providers/app_providers.dart';

enum CalendarViewMode { month, week, day }

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  CalendarViewMode _mode = CalendarViewMode.month;
  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDate = DateTimeUtils.dateOnly(DateTime.now());

  void _stepPeriod(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_mode == CalendarViewMode.month) {
        _focusedMonth =
            DateTime(_focusedMonth.year, _focusedMonth.month + delta);
      } else if (_mode == CalendarViewMode.week) {
        _selectedDate = _selectedDate.add(Duration(days: delta * 7));
        _focusedMonth = DateTime(_selectedDate.year, _selectedDate.month);
      } else {
        _selectedDate = _selectedDate.add(Duration(days: delta));
        _focusedMonth = DateTime(_selectedDate.year, _selectedDate.month);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final meetings = ref.watch(meetingsProvider).asData?.value ?? const [];
    final followups = ref.watch(followupsProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final theme = Theme.of(context);

    final dayMeetings = meetings
        .where((m) => DateTimeUtils.isSameDay(m.meetingDate, _selectedDate))
        .toList()
      ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));

    final dayMeetingIds = dayMeetings.map((m) => m.id).toSet();
    final dayFollowups = followups
        .where((f) =>
            DateTimeUtils.isSameDay(f.followupDate, _selectedDate) &&
            !dayMeetingIds.contains(f.meetingId))
        .toList()
      ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 108),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppHeader(
                    title: 'Calendar',
                    subtitle: DateFormat('MMMM yyyy').format(_focusedMonth),
                    actions: [
                      TextButton(
                        onPressed: () {
                          final now = DateTimeUtils.dateOnly(DateTime.now());
                          setState(() {
                            _selectedDate = now;
                            _focusedMonth = DateTime(now.year, now.month);
                          });
                        },
                        child: const Text('Today'),
                      ),
                      const SizedBox(width: 4),
                      AppButton(
                        label: 'New',
                        icon: LucideIcons.plus,
                        onPressed: () => showQuickCreateSheet(
                          context,
                          preselectedDate: _selectedDate,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Period Navigation + Segmented Mode Selector
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconButton(
                            icon: LucideIcons.chevronLeft,
                            size: 34,
                            onPressed: () => _stepPeriod(-1),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _mode == CalendarViewMode.day
                                ? DateFormat('EEE, d MMM').format(_selectedDate)
                                : DateFormat('MMMM yyyy').format(_focusedMonth),
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(width: 10),
                          AppIconButton(
                            icon: LucideIcons.chevronRight,
                            size: 34,
                            onPressed: () => _stepPeriod(1),
                          ),
                        ],
                      ),
                      SegmentedButton<CalendarViewMode>(
                        segments: const [
                          ButtonSegment(
                            value: CalendarViewMode.month,
                            label: Text('Month'),
                          ),
                          ButtonSegment(
                            value: CalendarViewMode.week,
                            label: Text('Week'),
                          ),
                          ButtonSegment(
                            value: CalendarViewMode.day,
                            label: Text('Day'),
                          ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (set) =>
                            setState(() => _mode = set.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  if (_mode == CalendarViewMode.month)
                    _AppleMonthGrid(
                      focusedMonth: _focusedMonth,
                      selectedDate: _selectedDate,
                      meetings: meetings,
                      followups: followups,
                      onSelectDate: (d) {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedDate = d);
                      },
                    )
                  else if (_mode == CalendarViewMode.week)
                    _AppleWeekStrip(
                      selectedDate: _selectedDate,
                      meetings: meetings,
                      followups: followups,
                      onSelectDate: (d) {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedDate = d);
                      },
                    ),

                  const SizedBox(height: 20),

                  // Daily Agenda
                  AppSectionHeader(
                    title: DateFormat('EEEE, d MMM').format(_selectedDate),
                    count: dayMeetings.length + dayFollowups.length,
                    actionLabel: '+ Add',
                    onAction: () => showQuickCreateSheet(
                      context,
                      preselectedDate: _selectedDate,
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (dayMeetings.isEmpty && dayFollowups.isEmpty)
                    AppEmptyState(
                      icon: LucideIcons.calendar,
                      title: 'No events',
                      subtitle: 'Nothing scheduled for this date.',
                      actionLabel: 'Schedule Entry',
                      onAction: () => showQuickCreateSheet(
                        context,
                        preselectedDate: _selectedDate,
                      ),
                    )
                  else ...[
                    ...dayMeetings.map(
                      (m) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: MeetingCard(
                          meeting: m,
                          use24Hour: use24h,
                          datePattern: datePattern,
                          onTap: () => context.push('/meetings/${m.id}'),
                          onCallTap: () =>
                              CommunicationService.callClient(context, m.mobile),
                        ),
                      ),
                    ),
                    ...dayFollowups.map(
                      (f) => AppCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        onTap: () => f.meetingId.isNotEmpty
                            ? context.push('/meetings/${f.meetingId}')
                            : context.go('/followups'),
                        child: Row(
                          children: [
                            Text(
                              DateTimeUtils.formatTimeStringDisplay(
                                f.followupTime,
                                use24Hour: use24h,
                              ),
                              style: theme.textTheme.labelMedium
                                  ?.copyWith(color: AppColors.warning),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(f.clientName,
                                      style: theme.textTheme.titleMedium),
                                  if (f.description.isNotEmpty)
                                    Text(
                                      f.description,
                                      style: theme.textTheme.bodySmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                            AppStatusBadge.followupStatus(
                              f.status,
                              isOverdue: f.isOverdue,
                              compact: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleMonthGrid extends StatelessWidget {
  const _AppleMonthGrid({
    required this.focusedMonth,
    required this.selectedDate,
    required this.meetings,
    required this.followups,
    required this.onSelectDate,
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final List<Meeting> meetings;
  final List<Followup> followups;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final daysInMonth =
        DateTime(focusedMonth.year, focusedMonth.month + 1, 0).day;
    final leadingEmpty = (firstDay.weekday - 1) % 7;
    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
      child: Column(
        children: [
          Row(
            children: weekdays
                .map(
                  (w) => Expanded(
                    child: Center(
                      child: Text(w, style: theme.textTheme.labelSmall),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCells,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              mainAxisExtent: 52,
            ),
            itemBuilder: (context, index) {
              final dayNum = index - leadingEmpty + 1;
              if (dayNum < 1 || dayNum > daysInMonth) {
                return const SizedBox.shrink();
              }
              final date =
                  DateTime(focusedMonth.year, focusedMonth.month, dayNum);
              final isSelected = DateTimeUtils.isSameDay(date, selectedDate);
              final isToday = DateTimeUtils.isToday(date);
              final dots = _indicatorsForDate(date, meetings, followups);

              return InkWell(
                onTap: () => onSelectDate(date),
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? (isDark ? AppColors.primary : AppColors.charcoal)
                            : isToday
                                ? AppColors.primarySoft
                                : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '$dayNum',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected || isToday
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isSelected
                                ? Colors.white
                                : isToday
                                    ? AppColors.primary
                                    : theme.textTheme.bodyLarge?.color,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 5,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: dots
                            .take(3)
                            .map(
                              (c) => Container(
                                width: 4.5,
                                height: 4.5,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 1.5),
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AppleWeekStrip extends StatelessWidget {
  const _AppleWeekStrip({
    required this.selectedDate,
    required this.meetings,
    required this.followups,
    required this.onSelectDate,
  });

  final DateTime selectedDate;
  final List<Meeting> meetings;
  final List<Followup> followups;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final startOfWeek =
        selectedDate.subtract(Duration(days: selectedDate.weekday - 1));
    final days = List.generate(7, (i) => startOfWeek.add(Duration(days: i)));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: days.map((date) {
          final isSelected = DateTimeUtils.isSameDay(date, selectedDate);
          final isToday = DateTimeUtils.isToday(date);
          final dots = _indicatorsForDate(date, meetings, followups);
          return Expanded(
            child: InkWell(
              onTap: () => onSelectDate(date),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected
                      ? (isDark ? AppColors.primary : AppColors.charcoal)
                      : isToday
                          ? AppColors.primarySoft
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      DateFormat('E').format(date),
                      style: TextStyle(
                        fontSize: 11,
                        color: isSelected
                            ? Colors.white70
                            : theme.textTheme.bodySmall?.color,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${date.day}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : theme.textTheme.bodyLarge?.color,
                      ),
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 5,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: dots
                            .take(3)
                            .map(
                              (c) => Container(
                                width: 4.5,
                                height: 4.5,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 1),
                                decoration: BoxDecoration(
                                  color: isSelected ? Colors.white : c,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

List<Color> _indicatorsForDate(
  DateTime date,
  List<Meeting> meetings,
  List<Followup> followups,
) {
  final colors = <Color>[];
  final dayMeetings =
      meetings.where((m) => DateTimeUtils.isSameDay(m.meetingDate, date));
  final dayFollowups =
      followups.where((f) => DateTimeUtils.isSameDay(f.followupDate, date));

  if (dayMeetings.any((m) => m.isOverdue) ||
      dayFollowups.any((f) => f.isOverdue)) {
    colors.add(AppColors.charcoal);
  }
  if (dayMeetings.any((m) => !m.status.isCompleted)) {
    colors.add(AppColors.charcoal.withValues(alpha: 0.7));
  }
  if (dayFollowups.any((f) => f.status.isActive)) {
    colors.add(AppColors.charcoal.withValues(alpha: 0.45));
  }
  if (dayMeetings.any((m) => m.status.isCompleted)) {
    colors.add(AppColors.charcoal.withValues(alpha: 0.25));
  }
  return colors;
}
