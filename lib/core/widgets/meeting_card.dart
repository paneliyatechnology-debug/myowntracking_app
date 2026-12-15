import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/enums.dart';
import '../../data/models/meeting.dart';
import '../theme/app_colors.dart';
import '../utils/date_time_utils.dart';
import 'app_card.dart';
import 'status_badge.dart';

class MeetingCard extends StatelessWidget {
  const MeetingCard({
    super.key,
    required this.meeting,
    this.use24Hour = false,
    this.datePattern = 'dd MMM yyyy',
    this.showDate = false,
    required this.onTap,
    this.onStatusSelected,
    this.onCallTap,
    this.compact = false,
  });

  final Meeting meeting;
  final bool use24Hour;
  final String datePattern;
  final bool showDate;
  final VoidCallback onTap;
  final ValueChanged<MeetingStatus>? onStatusSelected;
  final VoidCallback? onCallTap;
  final bool compact;

  IconData _iconForType(EntryType type) {
    switch (type) {
      case EntryType.shopVisit:
      case EntryType.officeVisit:
      case EntryType.clientVisit:
        return LucideIcons.mapPin;
      case EntryType.phoneCall:
        return LucideIcons.phone;
      case EntryType.followup:
        return LucideIcons.repeat;
      case EntryType.meeting:
      case EntryType.other:
        return LucideIcons.calendar;
    }
  }

  Color _accentForType(EntryType type) {
    if (type.isVisit) return AppColors.accentTeal;
    if (type == EntryType.followup || type == EntryType.phoneCall) {
      return AppColors.accentAmber;
    }
    return AppColors.accentBlue;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? AppColors.white : AppColors.charcoal;
    final typeColor = _accentForType(meeting.meetingType);
    final timeDisplay = DateTimeUtils.formatTimeStringDisplay(
      meeting.startTime,
      use24Hour: use24Hour,
    );

    return AppCard(
      onTap: onTap,
      backgroundColor: isDark ? null : const Color(0xFFFFFFFF),
      borderColor: isDark ? null : AppColors.graphite.withValues(alpha: 0.13),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: showDate ? 74 : 62,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeDisplay,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? fg : AppColors.textPrimaryLight,
                  ),
                ),
                if (showDate) ...[
                  const SizedBox(height: 2),
                  Text(
                    DateTimeUtils.formatDate(
                      meeting.meetingDate,
                      pattern: 'dd MMM',
                    ),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ],
            ),
          ),
          Container(
            width: 3,
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: typeColor.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      _iconForType(meeting.meetingType),
                      size: 14,
                      color: typeColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        meeting.clientName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (meeting.businessName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meeting.businessName,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.textSecondaryLight,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onStatusSelected != null)
            PopupMenuButton<MeetingStatus>(
              tooltip: 'Update Status',
              onSelected: onStatusSelected,
              itemBuilder: (context) => MeetingStatus.values
                  .map(
                    (s) => PopupMenuItem(
                      value: s,
                      child: Row(
                        children: [
                          if (s == meeting.status)
                            Icon(LucideIcons.check, size: 15, color: fg)
                          else
                            const SizedBox(width: 15),
                          const SizedBox(width: 8),
                          Text(s.label),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              child: AppStatusBadge.meetingStatus(
                meeting.status,
                compact: true,
              ),
            )
          else
            AppStatusBadge.meetingStatus(meeting.status, compact: true),
        ],
      ),
    );
  }
}
