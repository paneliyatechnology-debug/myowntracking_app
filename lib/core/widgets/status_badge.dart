import 'package:material_ui/material_ui.dart';

import '../../data/models/enums.dart';
import '../theme/app_colors.dart';

typedef StatusBadge = AppStatusBadge;

/// Calm Apple-inspired badge tinted using the 3 accent colors:
/// Cobalt Blue (scheduled/active), Sage Emerald (completed/confirmed), Warm Amber (follow-up/overdue).
class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge({
    super.key,
    required this.label,
    this.foreground,
    this.background,
    this.emphasized = false,
    this.icon,
    this.showDot = false,
    this.compact = false,
  });

  final String label;
  final Color? foreground;
  final Color? background;
  final bool emphasized;
  final IconData? icon;
  final bool showDot;
  final bool compact;

  factory AppStatusBadge.meetingStatus(
    MeetingStatus status, {
    bool compact = false,
  }) {
    final (fg, bg, em) = switch (status) {
      MeetingStatus.completed || MeetingStatus.confirmed => (
        AppColors.sageEmerald,
        AppColors.sageEmeraldSoft,
        false,
      ),
      MeetingStatus.scheduled ||
      MeetingStatus.onTheWay ||
      MeetingStatus.reachedLocation ||
      MeetingStatus.meetingStarted => (
        AppColors.cobaltBlue,
        AppColors.cobaltBlueSoft,
        status == MeetingStatus.meetingStarted,
      ),
      MeetingStatus.notAvailable ||
      MeetingStatus.followupRequired ||
      MeetingStatus.pending ||
      MeetingStatus.rescheduled => (
        AppColors.warmAmber,
        AppColors.warmAmberSoft,
        status == MeetingStatus.notAvailable ||
            status == MeetingStatus.followupRequired,
      ),
      MeetingStatus.cancelled => (
        AppColors.mutedSlate,
        AppColors.lightGray,
        false,
      ),
    };
    return AppStatusBadge(
      label: status.label,
      foreground: fg,
      background: bg,
      emphasized: em,
      showDot: status != MeetingStatus.cancelled,
      compact: compact,
    );
  }

  factory AppStatusBadge.followupStatus(
    FollowupStatus status, {
    bool isOverdue = false,
    bool compact = false,
  }) {
    if (isOverdue) {
      return AppStatusBadge(
        label: 'Overdue',
        foreground: AppColors.white,
        background: AppColors.warmAmber,
        emphasized: true,
        showDot: true,
        compact: compact,
      );
    }
    final isDone = status == FollowupStatus.completed;
    final isCancelled = status == FollowupStatus.cancelled;
    final isInProgress = status == FollowupStatus.inProgress;
    return AppStatusBadge(
      label: status.label,
      foreground: isDone
          ? AppColors.sageEmerald
          : isCancelled
          ? AppColors.danger
          : isInProgress
          ? AppColors.warmAmber
          : AppColors.cobaltBlue,
      background: isDone
          ? AppColors.sageEmeraldSoft
          : isCancelled
          ? AppColors.dangerSoft
          : isInProgress
          ? AppColors.warmAmberSoft
          : AppColors.cobaltBlueSoft,
      showDot: true,
      compact: compact,
    );
  }

  factory AppStatusBadge.priority(
    MeetingPriority priority, {
    bool compact = true,
  }) {
    final isUrgent =
        priority == MeetingPriority.urgent || priority == MeetingPriority.high;
    return AppStatusBadge(
      label: priority.label,
      foreground: isUrgent ? AppColors.warmAmber : AppColors.cobaltBlue,
      background: isUrgent ? AppColors.warmAmberSoft : AppColors.cobaltBlueSoft,
      emphasized: priority == MeetingPriority.urgent,
      compact: compact,
    );
  }

  factory AppStatusBadge.entryType(EntryType type, {bool compact = true}) {
    final (fg, bg) = type.isVisit
        ? (AppColors.sageEmerald, AppColors.sageEmeraldSoft)
        : type == EntryType.followup || type == EntryType.phoneCall
        ? (AppColors.warmAmber, AppColors.warmAmberSoft)
        : (AppColors.cobaltBlue, AppColors.cobaltBlueSoft);
    return AppStatusBadge(
      label: type.label,
      foreground: fg,
      background: bg,
      compact: compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        background ??
        (emphasized
            ? AppColors.cobaltBlue
            : (isDark
                  ? AppColors.surfaceSubtleDark
                  : AppColors.cobaltBlueSoft));
    final fg =
        foreground ??
        (emphasized
            ? AppColors.white
            : (isDark ? AppColors.white : AppColors.cobaltBlue));
    final border = fg.withValues(alpha: isDark ? 0.25 : 0.16);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 11,
        vertical: compact ? 3.5 : 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: emphasized && background == null
            ? null
            : Border.all(color: border, width: 0.7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 11 : 12, color: fg),
            const SizedBox(width: 4),
          ] else if (showDot) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: fg.withValues(alpha: emphasized ? 0.95 : 0.85),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}
