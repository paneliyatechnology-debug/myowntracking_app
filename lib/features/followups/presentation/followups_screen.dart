import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/services/communication_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/followup.dart';
import '../../../data/providers/app_providers.dart';

class FollowupsScreen extends ConsumerStatefulWidget {
  const FollowupsScreen({super.key, this.highlightFollowupId});

  final String? highlightFollowupId;

  @override
  ConsumerState<FollowupsScreen> createState() => _FollowupsScreenState();
}

class _FollowupsScreenState extends ConsumerState<FollowupsScreen> {
  int _filterIndex = 0; // 0: Today, 1: Upcoming, 2: Overdue
  bool _showCompleted = false;
  String? _appliedHighlightId;

  void _syncTabToHighlightedFollowup(List<Followup> all) {
    final targetId = widget.highlightFollowupId;
    if (targetId == null ||
        targetId.isEmpty ||
        _appliedHighlightId == targetId) {
      return;
    }
    final match = all.where((f) => f.id == targetId).firstOrNull;
    if (match == null) return;
    _appliedHighlightId = targetId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (match.status.isClosed) {
          _showCompleted = true;
        } else {
          _showCompleted = false;
          if (match.isOverdue) {
            _filterIndex = 2;
          } else if (match.isUpcoming) {
            _filterIndex = 1;
          } else {
            _filterIndex = 0;
          }
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final followupsAsync = ref.watch(followupsProvider);
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppHeader(
                    title: 'Follow-ups',
                    actions: [
                      AppIconButton(
                        icon: _showCompleted
                            ? LucideIcons.listChecks
                            : LucideIcons.checkCheck,
                        tooltip: _showCompleted
                            ? 'Show Active'
                            : 'Completed History',
                        backgroundColor: _showCompleted
                            ? AppColors.primarySoft
                            : null,
                        color: _showCompleted ? AppColors.primary : null,
                        onPressed: () =>
                            setState(() => _showCompleted = !_showCompleted),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'New',
                        icon: LucideIcons.plus,
                        onPressed: () => context.push(
                          '/meetings/new?type=${EntryType.followup.key}',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (!_showCompleted)
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Today')),
                        ButtonSegment(value: 1, label: Text('Upcoming')),
                        ButtonSegment(value: 2, label: Text('Overdue')),
                      ],
                      selected: {_filterIndex},
                      onSelectionChanged: (set) {
                        HapticFeedback.selectionClick();
                        setState(() => _filterIndex = set.first);
                      },
                    ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: followupsAsync.when(
                      loading: () => const AppLoadingState(),
                      error: (e, _) =>
                          Center(child: Text('Error loading follow-ups: $e')),
                      data: (all) {
                        _syncTabToHighlightedFollowup(all);
                        final List<Followup> items;
                        final String emptyTitle;
                        final String emptySub;

                        if (_showCompleted) {
                          items = all
                              .where((f) => f.status.isClosed)
                              .toList();
                          emptyTitle = 'No closed follow-ups';
                          emptySub = 'Completed and cancelled tasks appear here.';
                        } else if (_filterIndex == 0) {
                          items = all
                              .where(
                                (f) =>
                                    f.status.isActive &&
                                    f.isToday &&
                                    !f.isOverdue,
                              )
                              .toList();
                          emptyTitle = 'All clear for today';
                          emptySub = 'No follow-ups scheduled for today.';
                        } else if (_filterIndex == 1) {
                          items = all.where((f) => f.isUpcoming).toList();
                          emptyTitle = 'No upcoming follow-ups';
                          emptySub = 'Future follow-ups appear here.';
                        } else {
                          items = all.where((f) => f.isOverdue).toList();
                          emptyTitle = 'No overdue follow-ups';
                          emptySub =
                              'Missed reminders stay here until resolved.';
                        }

                        if (items.isEmpty) {
                          return Align(
                            alignment: Alignment.topCenter,
                            child: AppEmptyState(
                              icon: LucideIcons.repeat,
                              title: emptyTitle,
                              subtitle: emptySub,
                            ),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.only(bottom: 108),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final f = items[index];
                            final card = _FollowupRowCard(
                              followup: f,
                              highlighted: f.id == widget.highlightFollowupId,
                              use24h: use24h,
                              datePattern: datePattern,
                              onComplete: () => _completeWithFeedback(context, ref, f),
                              onReschedule: () => _reschedule(context, ref, f),
                              onCancel: () => _cancelFollowup(context, ref, f),
                              onOutcome: () => _recordOutcomeDialog(context, ref, f),
                              onDelete: () => _deleteFollowup(context, ref, f),
                              onNextFollowup: () => context.push(
                                '/meetings/new?type=${EntryType.followup.key}${f.clientId.isNotEmpty ? '&clientId=${f.clientId}' : ''}',
                              ),
                              onCall: () => CommunicationService.callClient(
                                context,
                                f.mobile,
                              ),
                              onTap: () {
                                if (f.meetingId.isNotEmpty) {
                                  context.push('/meetings/${f.meetingId}');
                                } else if (f.clientId.isNotEmpty) {
                                  context.push('/clients/${f.clientId}');
                                }
                              },
                            );

                            if (!f.status.isActive) return card;

                            return Dismissible(
                              key: ValueKey('fup_swipe_${f.id}'),
                              direction: DismissDirection.startToEnd,
                              background: Container(
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.only(left: 20),
                                decoration: BoxDecoration(
                                  color: AppColors.successSoft,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      LucideIcons.check,
                                      color: AppColors.success,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Complete',
                                      style: TextStyle(
                                        color: AppColors.success,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              confirmDismiss: (_) async {
                                HapticFeedback.lightImpact();
                                return _completeWithFeedback(context, ref, f);
                              },
                              child: card,
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _completeWithFeedback(
    BuildContext context,
    WidgetRef ref,
    Followup f,
  ) async {
    HapticFeedback.lightImpact();
    try {
      await ref.read(smartMeetControllerProvider).completeFollowup(f);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Follow-up marked completed')),
          );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Could not complete follow-up: $e'),
              backgroundColor: AppColors.danger,
            ),
          );
      }
      return false;
    }
  }

  Future<void> _recordOutcomeDialog(
    BuildContext context,
    WidgetRef ref,
    Followup f,
  ) async {
    final notesCtrl = TextEditingController(
      text: f.completionNotes.isNotEmpty ? f.completionNotes : f.outcome,
    );
    var markComplete = true;
    var isUnsuccessful = f.isUnsuccessful;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppFormDialog(
          title: 'Follow-up Outcome & Notes',
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
          children: [
            AppTextField(
              controller: notesCtrl,
              label: 'Interaction Notes / Outcome',
              hint: 'Enter customer response or outcome...',
              maxLines: 3,
            ),
            CheckboxListTile(
              value: isUnsuccessful,
              contentPadding: EdgeInsets.zero,
              title: const Text('Mark as unsuccessful'),
              onChanged: (v) =>
                  setDialogState(() => isUnsuccessful = v == true),
            ),
            CheckboxListTile(
              value: markComplete,
              contentPadding: EdgeInsets.zero,
              title: const Text('Mark follow-up completed'),
              onChanged: (v) =>
                  setDialogState(() => markComplete = v ?? true),
            ),
          ],
        ),
      ),
    );
    if (submitted != true || !context.mounted) {
      notesCtrl.dispose();
      return;
    }
    final text = notesCtrl.text.trim();
    notesCtrl.dispose();
    try {
      final ctrl = ref.read(smartMeetControllerProvider);
      if (markComplete) {
        await ctrl.completeFollowup(
          f,
          completionNotes: text,
          outcome: text,
          isUnsuccessful: isUnsuccessful,
        );
      } else {
        await ctrl.updateFollowupOutcomeOrNotes(
          f,
          outcome: text,
          isUnsuccessful: isUnsuccessful,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              markComplete
                  ? 'Follow-up outcome saved & completed'
                  : 'Follow-up notes saved',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update follow-up: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _cancelFollowup(
    BuildContext context,
    WidgetRef ref,
    Followup f,
  ) async {
    try {
      await ref.read(smartMeetControllerProvider).cancelFollowup(f);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Follow-up cancelled')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not cancel follow-up: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _deleteFollowup(
    BuildContext context,
    WidgetRef ref,
    Followup f,
  ) async {
    try {
      await ref.read(smartMeetControllerProvider).deleteFollowup(f);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Follow-up deleted')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not delete follow-up: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _reschedule(
    BuildContext context,
    WidgetRef ref,
    Followup f,
  ) async {
    final date = await AppDatePicker.pick(
      context,
      initialDate: f.followupDate.isBefore(DateTime.now())
          ? DateTime.now().add(const Duration(days: 1))
          : f.followupDate,
    );
    if (date == null || !context.mounted) return;
    final use24h =
        ref.read(appSettingsProvider).asData?.value.use24HourTime ?? false;
    final time = await AppTimePicker.pick(
      context,
      initialTime: DateTimeUtils.parseTimeString(f.followupTime),
      use24Hour: use24h,
    );
    if (time == null) return;
    try {
      await ref
          .read(smartMeetControllerProvider)
          .rescheduleFollowup(
            followup: f,
            newDate: date,
            newTime: DateTimeUtils.formatTimeStorage(time),
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Follow-up rescheduled')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not reschedule follow-up: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }
}

class _FollowupRowCard extends StatelessWidget {
  const _FollowupRowCard({
    required this.followup,
    this.highlighted = false,
    required this.use24h,
    required this.datePattern,
    required this.onComplete,
    required this.onReschedule,
    required this.onCancel,
    required this.onOutcome,
    required this.onDelete,
    required this.onNextFollowup,
    required this.onCall,
    required this.onTap,
  });

  final Followup followup;
  final bool highlighted;
  final bool use24h;
  final String datePattern;
  final VoidCallback onComplete;
  final VoidCallback onReschedule;
  final VoidCallback onCancel;
  final VoidCallback onOutcome;
  final VoidCallback onDelete;
  final VoidCallback onNextFollowup;
  final VoidCallback onCall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timeStr = DateTimeUtils.formatTimeStringDisplay(
      followup.followupTime,
      use24Hour: use24h,
    );
    final dateStr = DateTimeUtils.formatDate(
      followup.followupDate,
      pattern: 'dd MMM',
    );

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      borderColor: highlighted
          ? AppColors.primary
          : (followup.isOverdue
                ? AppColors.danger.withValues(alpha: 0.3)
                : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  followup.clientName,
                  style: theme.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text('$dateStr · $timeStr', style: theme.textTheme.bodySmall),
              const SizedBox(width: 8),
              AppStatusBadge.followupStatus(
                followup.status,
                isOverdue: followup.isOverdue,
                compact: true,
              ),
            ],
          ),
          if (followup.description.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              followup.description,
              style: theme.textTheme.bodyMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (followup.status.isActive) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _MiniAction(
                  icon: LucideIcons.check,
                  label: 'Complete',
                  color: AppColors.success,
                  onTap: onComplete,
                ),
                const SizedBox(width: 14),
                _MiniAction(
                  icon: LucideIcons.calendarClock,
                  label: 'Reschedule',
                  color: AppColors.primary,
                  onTap: onReschedule,
                ),
                const SizedBox(width: 14),
                _MiniAction(
                  icon: LucideIcons.phone,
                  label: 'Call',
                  color: AppColors.charcoal,
                  onTap: onCall,
                ),
                const Spacer(),
                PopupMenuButton<String>(
                  tooltip: 'More follow-up actions',
                  onSelected: (v) {
                    if (v == 'outcome') onOutcome();
                    if (v == 'next') onNextFollowup();
                    if (v == 'cancel') onCancel();
                    if (v == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'outcome',
                      child: Text('Outcome / Unsuccessful'),
                    ),
                    PopupMenuItem(
                      value: 'next',
                      child: Text('Schedule Next Follow-up'),
                    ),
                    PopupMenuItem(
                      value: 'cancel',
                      child: Text('Cancel Follow-up'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete Follow-up'),
                    ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(LucideIcons.moreHorizontal, size: 17),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveColor = isDark && color == AppColors.charcoal
        ? AppColors.textPrimaryDark
        : color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: effectiveColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
