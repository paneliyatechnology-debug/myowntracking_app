import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

class ActivityLogsScreen extends ConsumerStatefulWidget {
  const ActivityLogsScreen({super.key});

  @override
  ConsumerState<ActivityLogsScreen> createState() => _ActivityLogsScreenState();
}

class _ActivityLogsScreenState extends ConsumerState<ActivityLogsScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(companyActivityLogsProvider).asData?.value ?? const [];
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];
    final todayVisits =
        visits.where((v) => DateTimeUtils.isToday(v.checkInTime)).toList();

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Attendance & Activity Logs'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Audit Timeline')),
              ButtonSegment(value: 1, label: Text('Today Attendance')),
            ],
            selected: {_tabIndex},
            onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
          ),
          const SizedBox(height: 14),
          if (_tabIndex == 0) ...[
            if (logs.isEmpty)
              const AppEmptyState(
                icon: LucideIcons.history,
                title: 'No audit events recorded yet',
                subtitle: 'Check-ins, invitations, reviews, and updates appear here.',
              )
            else
              ...logs.take(80).map(
                    (log) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(top: 6),
                              decoration: const BoxDecoration(
                                color: AppColors.cobaltBlue,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    log.actionTitle,
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                  if (log.note.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      log.note,
                                      style: Theme.of(context).textTheme.bodyMedium,
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Text(
                                    '${log.actorName.isNotEmpty ? '${log.actorName} · ' : ''}${DateTimeUtils.formatDateTime(log.createdAt)}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ] else ...[
            if (todayVisits.isEmpty)
              const AppEmptyState(
                icon: LucideIcons.clock,
                title: 'No field attendance today',
                subtitle: 'Employee check-ins and check-outs for today appear here.',
              )
            else
              ...todayVisits.map(
                (v) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    onTap: () => context.push('/visits/${v.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                v.employeeName.isNotEmpty
                                    ? v.employeeName
                                    : v.clientName,
                                style: Theme.of(context).textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            AppStatusBadge(
                              label: v.visitStatus == VisitStatus.checkedIn
                                  ? 'Active'
                                  : 'Completed',
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${v.clientName}${v.businessName.isNotEmpty ? ' · ${v.businessName}' : ''}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'In: ${DateTimeUtils.formatDateTime(v.checkInTime)}'
                          '${v.checkOutTime != null ? '  ·  Out: ${DateTimeUtils.formatDateTime(v.checkOutTime!)}' : ''}'
                          '${v.durationSeconds > 0 ? ' (${v.formattedDuration})' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
