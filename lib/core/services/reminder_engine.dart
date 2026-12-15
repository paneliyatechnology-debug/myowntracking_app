import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../data/models/activity_log.dart';
import '../../data/models/app_notification.dart';
import '../../data/models/enums.dart';
import '../../data/models/followup.dart';
import '../../data/models/meeting.dart';
import '../../data/models/user_profile.dart';
import '../../data/models/visit.dart';
import '../../data/repositories/smart_meet_repository.dart';
import '../constants/app_constants.dart';
import 'notification_service.dart';
import 'permission_service.dart';

class ReminderEngine {
  ReminderEngine({
    required this._repository,
    required this._notificationService,
    this.cloudFunctionsActive = false,
  });

  final SmartMeetRepository _repository;
  final NotificationService _notificationService;
  final bool cloudFunctionsActive;
  final PermissionService _permissions = const PermissionService();
  Timer? _timer;
  bool _evaluating = false;
  String? _activeUserId;
  final Map<String, Set<String>> _seenServerNotifIds = {};
  final Map<String, Map<String, String>> _seenVisitStates = {};
  final Map<String, Map<String, String>> _seenFollowupStates = {};
  final Map<String, Map<String, String>> _seenMeetingStates = {};

  void startMonitoring(String userId) {
    if (_activeUserId == userId && _timer != null) return;
    if (_activeUserId != userId) {
      _seenServerNotifIds.remove(userId);
      _seenVisitStates.remove(userId);
      _seenFollowupStates.remove(userId);
      _seenMeetingStates.remove(userId);
    }
    _activeUserId = userId;
    _timer?.cancel();
    evaluateDueReminders(userId);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_activeUserId != null) {
        evaluateDueReminders(_activeUserId!);
      }
    });
  }

  void stopMonitoring() {
    _timer?.cancel();
    _timer = null;
    if (_activeUserId != null) {
      _seenServerNotifIds.remove(_activeUserId);
      _seenVisitStates.remove(_activeUserId);
      _seenFollowupStates.remove(_activeUserId);
      _seenMeetingStates.remove(_activeUserId);
    }
    _activeUserId = null;
  }

  Future<void> handleIncomingServerNotifications(
    String userId,
    List<AppNotification> items,
  ) async {
    if (userId.isEmpty) return;
    final seen = _seenServerNotifIds[userId];
    if (seen == null) {
      _seenServerNotifIds[userId] = items.map((n) => n.id).toSet();
      return;
    }

    for (final n in items) {
      if (seen.contains(n.id)) continue;
      seen.add(n.id);
      if (n.isRead || n.userId != userId) continue;
      if (n.id.startsWith('local_alert_')) continue;
      if (_notificationService.wasRecentlyDisplayed(n.id)) continue;
      _notificationService.markDisplayed(n.id);

      final payload = n.visitId != null && n.visitId!.isNotEmpty
          ? 'visit:${n.visitId}'
          : (n.meetingId != null && n.meetingId!.isNotEmpty
                ? 'meeting:${n.meetingId}'
                : (n.followupId != null && n.followupId!.isNotEmpty
                      ? 'followup:${n.followupId}'
                      : 'notifications:'));

      await _notificationService.showImmediate(
        id: n.id.hashCode.abs() % 800000 + 80000,
        title: n.title,
        body: n.body,
        channelId: NotificationService.channelIdForTypeKey(n.type.key),
        payload: payload,
      );
    }
  }

  Future<void> handleIncomingStaffVisits(
    UserProfile? actor,
    List<Visit> visits, {
    Set<String> managedTeamMemberIds = const {},
  }) async {
    if (cloudFunctionsActive) return;
    if (actor == null || !actor.role.isManagerOrAbove) return;
    final uid = actor.userId;
    if (uid.isEmpty) return;

    final seen = _seenVisitStates[uid];
    if (seen == null) {
      _seenVisitStates[uid] = {
        for (final v in visits)
          v.id:
              '${v.visitStatus.key}:${v.verificationStatus.key}:${v.notes.trim()}:${v.businessName}',
      };
      return;
    }

    final now = DateTime.now();
    for (final v in visits) {
      final stateKey =
          '${v.visitStatus.key}:${v.verificationStatus.key}:${v.notes.trim()}:${v.businessName}';
      final prevState = seen[v.id];
      seen[v.id] = stateKey;

      if (prevState == stateKey) continue;
      if (v.effectiveEmployeeId == uid || v.userId == uid) continue;
      if (v.visitStatus == VisitStatus.scheduled) continue;
      if (!_permissions.canViewVisit(
        actor,
        v,
        managedTeamMemberIds: managedTeamMemberIds,
      )) {
        continue;
      }

      final isNewVisit = prevState == null;
      final justCompleted =
          prevState != null &&
          !prevState.startsWith('${VisitStatus.completed.key}:') &&
          v.visitStatus == VisitStatus.completed;
      if (v.verificationStatus == VisitVerificationStatus.approved ||
          v.verificationStatus == VisitVerificationStatus.rejected) {
        continue;
      }

      final staffName = v.employeeName.isNotEmpty ? v.employeeName : 'Staff';
      final shopName = v.businessName.isNotEmpty
          ? v.businessName
          : v.clientName;
      final actionLabel =
          justCompleted ||
              (isNewVisit && v.visitStatus == VisitStatus.completed)
          ? 'Approve Visit'
          : isNewVisit
          ? 'Visit Check-in'
          : 'Visit Edited';
      final title = '$actionLabel: $staffName · $shopName';
      final body = v.notes.trim().isNotEmpty
          ? '${v.notes.trim()} — Check photo, GPS & approve visit.'
          : 'Staff updated visit details. Tap to review.';

      await _notificationService.showImmediate(
        id: '${v.id}_$stateKey'.hashCode.abs() % 800000 + 120000,
        title: title,
        body: body,
        channelId: AppConstants.androidChannelVisitsId,
        payload: 'visit:${v.id}',
      );

      final alertId =
          'local_alert_visit_${v.id}_${stateKey.hashCode.abs()}_$uid';
      final seenNotifs = _seenServerNotifIds[uid] ??= <String>{};
      if (!seenNotifs.contains(alertId)) {
        seenNotifs.add(alertId);
        await _repository.saveNotification(
          AppNotification(
            id: alertId,
            userId: uid,
            organizationId: actor.effectiveCompanyId,
            companyId: actor.effectiveCompanyId,
            title: title,
            body: body,
            type: v.visitStatus == VisitStatus.completed
                ? AppNotificationType.visitCompleted
                : AppNotificationType.visitReminder,
            visitId: v.id,
            meetingId: v.meetingId.isNotEmpty ? v.meetingId : null,
            clientId: v.clientId.isNotEmpty ? v.clientId : null,
            scheduledAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }
  }

  Future<void> handleIncomingStaffFollowups(
    UserProfile? actor,
    List<Followup> followups, {
    Set<String> managedTeamMemberIds = const {},
  }) async {
    if (cloudFunctionsActive) return;
    if (actor == null || !actor.role.isManagerOrAbove) return;
    final uid = actor.userId;
    if (uid.isEmpty) return;

    final seen = _seenFollowupStates[uid];
    if (seen == null) {
      _seenFollowupStates[uid] = {
        for (final f in followups)
          f.id:
              '${f.status.key}:${f.followupDate.toIso8601String()}:${f.followupTime}:${f.description.trim()}',
      };
      return;
    }

    final now = DateTime.now();
    for (final f in followups) {
      final stateKey =
          '${f.status.key}:${f.followupDate.toIso8601String()}:${f.followupTime}:${f.description.trim()}';
      final prevState = seen[f.id];
      seen[f.id] = stateKey;
      if (prevState == stateKey) continue;
      if (f.userId == uid) continue;
      if (!_permissions.canViewFollowup(
        actor,
        f,
        managedTeamMemberIds: managedTeamMemberIds,
      )) {
        continue;
      }

      final clientLabel = f.businessName.isNotEmpty
          ? f.businessName
          : f.clientName;
      final isNew = prevState == null;
      final statusChanged =
          prevState != null && !prevState.startsWith('${f.status.key}:');
      final title = isNew
          ? 'Check Follow-up: $clientLabel'
          : statusChanged
          ? 'Follow-up ${f.status.label}: $clientLabel'
          : 'Follow-up Edited: $clientLabel';
      final body = f.description.trim().isNotEmpty
          ? '${f.description.trim()} (${f.status.label}) — Tap to check details.'
          : 'Staff follow-up ${f.status.label.toLowerCase()}. Tap to check details.';

      await _notificationService.showImmediate(
        id: '${f.id}_$stateKey'.hashCode.abs() % 800000 + 220000,
        title: title,
        body: body,
        channelId: AppConstants.androidChannelFollowupsId,
        payload: f.meetingId.isNotEmpty
            ? 'meeting:${f.meetingId}'
            : 'followup:${f.id}',
      );

      final alertId = 'local_alert_fup_${f.id}_${stateKey.hashCode.abs()}_$uid';
      final seenNotifs = _seenServerNotifIds[uid] ??= <String>{};
      if (!seenNotifs.contains(alertId)) {
        seenNotifs.add(alertId);
        await _repository.saveNotification(
          AppNotification(
            id: alertId,
            userId: uid,
            organizationId: actor.effectiveCompanyId,
            companyId: actor.effectiveCompanyId,
            title: title,
            body: body,
            type: AppNotificationType.followupReminder,
            followupId: f.id,
            meetingId: f.meetingId.isNotEmpty ? f.meetingId : null,
            clientId: f.clientId.isNotEmpty ? f.clientId : null,
            scheduledAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }
  }

  Future<void> handleIncomingStaffMeetings(
    UserProfile? actor,
    List<Meeting> meetings, {
    Set<String> managedTeamMemberIds = const {},
  }) async {
    if (cloudFunctionsActive) return;
    if (actor == null || !actor.role.isManagerOrAbove) return;
    final uid = actor.userId;
    if (uid.isEmpty) return;

    final seen = _seenMeetingStates[uid];
    if (seen == null) {
      _seenMeetingStates[uid] = {
        for (final m in meetings)
          m.id:
              '${m.status.key}:${m.meetingDate.toIso8601String()}:${m.startTime}:${m.purpose.trim()}:${m.meetingDescription.trim()}',
      };
      return;
    }

    final now = DateTime.now();
    for (final m in meetings) {
      final stateKey =
          '${m.status.key}:${m.meetingDate.toIso8601String()}:${m.startTime}:${m.purpose.trim()}:${m.meetingDescription.trim()}';
      final prevState = seen[m.id];
      seen[m.id] = stateKey;
      if (prevState == stateKey) continue;
      if (m.userId == uid &&
          (m.assignedToUserId.isEmpty || m.assignedToUserId == uid)) {
        continue;
      }
      if (!_permissions.canViewMeeting(
        actor,
        m,
        managedTeamMemberIds: managedTeamMemberIds,
      )) {
        continue;
      }

      final placeLabel = m.businessName.isNotEmpty
          ? m.businessName
          : m.clientName;
      final isNew = prevState == null;
      final statusChanged =
          prevState != null && !prevState.startsWith('${m.status.key}:');
      final title = isNew
          ? 'New ${m.meetingType.label}: $placeLabel'
          : statusChanged
          ? '${m.meetingType.label} ${m.status.label}: $placeLabel'
          : '${m.meetingType.label} Edited: $placeLabel';
      final body = m.statusNote.trim().isNotEmpty
          ? m.statusNote.trim()
          : (m.purpose.trim().isNotEmpty
                ? m.purpose.trim()
                : 'Tap to inspect updated details.');

      await _notificationService.showImmediate(
        id: '${m.id}_$stateKey'.hashCode.abs() % 800000 + 320000,
        title: title,
        body: body,
        channelId: m.meetingType.isVisit
            ? AppConstants.androidChannelVisitsId
            : AppConstants.androidChannelMeetingsId,
        payload: 'meeting:${m.id}',
      );

      final alertId = 'local_alert_mtg_${m.id}_${stateKey.hashCode.abs()}_$uid';
      final seenNotifs = _seenServerNotifIds[uid] ??= <String>{};
      if (!seenNotifs.contains(alertId)) {
        seenNotifs.add(alertId);
        await _repository.saveNotification(
          AppNotification(
            id: alertId,
            userId: uid,
            organizationId: actor.effectiveCompanyId,
            companyId: actor.effectiveCompanyId,
            title: title,
            body: body,
            type: m.meetingType.isVisit
                ? AppNotificationType.visitReminder
                : AppNotificationType.teamActivity,
            visitId: m.activeVisitId?.isNotEmpty == true
                ? m.activeVisitId
                : null,
            meetingId: m.id,
            clientId: m.clientId.isNotEmpty ? m.clientId : null,
            scheduledAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }
  }

  Future<void> syncMeetingSchedule(Meeting meeting) async {
    await _notificationService.scheduleMeetingReminders(meeting);
  }

  Future<void> syncFollowupSchedule(Followup followup) async {
    if (followup.notificationId != null) {
      await _notificationService.cancelNotification(followup.notificationId!);
    }
    if (!followup.status.isActive) return;

    final triggerAt = followup.reminderDateTime ?? followup.scheduledDateTime;
    if (!triggerAt.isAfter(DateTime.now())) return;

    final subtitle = followup.businessName.isNotEmpty
        ? '${followup.clientName} (${followup.businessName})'
        : followup.clientName;

    await _notificationService.scheduleReminder(
      notificationId:
          followup.notificationId ??
          (followup.id.hashCode.abs() % 900000) + 10000,
      title: 'Follow-up Reminder: $subtitle',
      body: followup.description.isNotEmpty
          ? followup.description
          : '${followup.followupType.label} scheduled at ${followup.followupTime}',
      scheduledAt: triggerAt,
      payload: 'meeting:${followup.meetingId}',
    );
  }

  Future<void> cancelMeetingSchedule(Meeting meeting) async {
    await _notificationService.cancelMeetingReminders(meeting);
  }

  Future<void> evaluateDueReminders(String userId) async {
    if (_evaluating || cloudFunctionsActive) return;
    _evaluating = true;
    try {
      final now = DateTime.now();
      final meetings = await _repository.getMeetings(userId);
      final existingNotifs = await _repository.watchNotifications(userId).first;
      final existingKeys = existingNotifs.map((n) => n.id).toSet();

      for (final meeting in meetings) {
        if (!meeting.reminderEnabled || meeting.status.isClosed) continue;

        var changed = false;
        final updatedReminders = <ReminderConfig>[];

        for (final rem in meeting.reminders) {
          if (rem.cancelled || rem.triggered) {
            updatedReminders.add(rem);
            continue;
          }

          final triggerAt = rem.effectiveTriggerTime;
          if (!triggerAt.isAfter(now)) {
            changed = true;
            final notifId = rem.repeatFrequency == RepeatFrequency.never
                ? 'due_${meeting.id}_${rem.id}'
                : 'due_${meeting.id}_${rem.id}_${triggerAt.millisecondsSinceEpoch ~/ 60000}';
            if (!existingKeys.contains(notifId)) {
              final subtitle = meeting.businessName.isNotEmpty
                  ? '${meeting.clientName} • ${meeting.businessName}'
                  : meeting.clientName;
              final type =
                  triggerAt.isBefore(now.subtract(const Duration(minutes: 5)))
                  ? AppNotificationType.overdueReminder
                  : (meeting.meetingType.isVisit
                        ? AppNotificationType.visitReminder
                        : AppNotificationType.meetingReminder);

              final title = type == AppNotificationType.overdueReminder
                  ? 'Overdue Reminder: $subtitle'
                  : '${meeting.meetingType.label} Reminder: $subtitle';
              final body = meeting.purpose.isNotEmpty
                  ? '${meeting.purpose} (${meeting.startTime})'
                  : 'Scheduled at ${meeting.startTime}';

              await _repository.saveNotification(
                AppNotification(
                  id: notifId,
                  userId: userId,
                  title: title,
                  body: body,
                  type: type,
                  meetingId: meeting.id,
                  clientId: meeting.clientId,
                  scheduledAt: triggerAt,
                  createdAt: now,
                  updatedAt: now,
                ),
              );

              await _notificationService.showImmediate(
                id: rem.notificationId,
                title: title,
                body: body,
                payload: 'meeting:${meeting.id}',
              );

              await _repository.addActivityLog(
                ActivityLog(
                  id: const Uuid().v4(),
                  userId: userId,
                  meetingId: meeting.id,
                  actionTitle: 'Reminder Sent',
                  note: 'Triggered ${rem.offsetOption.label} reminder',
                  statusKey: meeting.status.key,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
            }

            if (rem.repeatFrequency == RepeatFrequency.never) {
              updatedReminders.add(
                rem.copyWith(triggered: true, clearSnooze: true),
              );
            } else {
              final nextDate = _nextRepeatTime(triggerAt, rem);
              final nextRem = rem.copyWith(
                reminderDateTime: nextDate,
                triggered: false,
                clearSnooze: true,
              );
              updatedReminders.add(nextRem);
              await _notificationService.scheduleReminder(
                notificationId: nextRem.notificationId,
                title:
                    '${meeting.meetingType.label} Reminder: ${meeting.clientName}',
                body: meeting.purpose,
                scheduledAt: nextDate,
                payload: 'meeting:${meeting.id}',
                repeatFrequency: nextRem.repeatFrequency,
              );
            }
          } else {
            updatedReminders.add(rem);
          }
        }

        if (changed) {
          await _repository.saveMeeting(
            meeting.copyWith(reminders: updatedReminders, updatedAt: now),
          );
        }
      }

      // Also evaluate due follow-up reminders
      final followups = await _repository.getFollowups(userId);
      for (final f in followups) {
        if (!f.status.isActive || f.reminderDispatched) continue;
        final triggerAt = f.reminderDateTime ?? f.scheduledDateTime;
        if (triggerAt.isAfter(now)) continue;

        final notifId =
            'due_fup_${f.id}_${triggerAt.millisecondsSinceEpoch ~/ 60000}';
        if (!existingKeys.contains(notifId)) {
          final subtitle = f.businessName.isNotEmpty
              ? '${f.clientName} • ${f.businessName}'
              : f.clientName;
          final isOverdue = triggerAt.isBefore(
            now.subtract(const Duration(minutes: 5)),
          );
          final title = isOverdue
              ? 'Overdue Follow-up: $subtitle'
              : 'Follow-up Reminder: $subtitle';
          final body = f.description.isNotEmpty
              ? f.description
              : '${f.followupType.label} scheduled at ${f.followupTime}';

          await _repository.saveNotification(
            AppNotification(
              id: notifId,
              userId: userId,
              title: title,
              body: body,
              type: isOverdue
                  ? AppNotificationType.overdueReminder
                  : AppNotificationType.followupReminder,
              meetingId: f.meetingId.isNotEmpty ? f.meetingId : null,
              followupId: f.id,
              clientId: f.clientId,
              scheduledAt: triggerAt,
              createdAt: now,
              updatedAt: now,
            ),
          );

          await _notificationService.showImmediate(
            id: f.notificationId ?? (f.id.hashCode.abs() % 900000) + 10000,
            title: title,
            body: body,
            payload: f.meetingId.isNotEmpty ? 'meeting:${f.meetingId}' : null,
          );
        }

        await _repository.saveFollowup(
          f.copyWith(reminderDispatched: true, updatedAt: now),
        );
      }
    } finally {
      _evaluating = false;
    }
  }

  DateTime _nextRepeatTime(DateTime current, ReminderConfig rem) {
    switch (rem.repeatFrequency) {
      case RepeatFrequency.daily:
        return current.add(const Duration(days: 1));
      case RepeatFrequency.weekly:
        return current.add(const Duration(days: 7));
      case RepeatFrequency.monthly:
        return DateTime(
          current.year,
          current.month + 1,
          current.day,
          current.hour,
          current.minute,
        );
      case RepeatFrequency.custom:
        return current.add(Duration(days: rem.customRepeatDays ?? 1));
      case RepeatFrequency.never:
        return current;
    }
  }

  Future<Meeting> snoozeReminder({
    required Meeting meeting,
    required String reminderId,
    required Duration duration,
  }) async {
    final now = DateTime.now();
    final snoozedAt = now.add(duration);
    final updated = meeting.reminders.map((r) {
      if (r.id != reminderId) return r;
      return r.copyWith(
        snoozedUntil: snoozedAt,
        triggered: false,
        cancelled: false,
      );
    }).toList();

    final saved = await _repository.saveMeeting(
      meeting.copyWith(
        reminderEnabled: true,
        reminders: updated,
        updatedAt: now,
      ),
    );
    await syncMeetingSchedule(saved);
    return saved;
  }

  Future<Meeting> rescheduleReminder({
    required Meeting meeting,
    required String reminderId,
    required DateTime newDateTime,
  }) async {
    final now = DateTime.now();
    final updated = meeting.reminders.map((r) {
      if (r.id != reminderId) return r;
      return r.copyWith(
        reminderDateTime: newDateTime,
        offsetOption: ReminderOffsetOption.custom,
        triggered: false,
        clearSnooze: true,
        cancelled: false,
      );
    }).toList();

    final saved = await _repository.saveMeeting(
      meeting.copyWith(
        reminderEnabled: true,
        reminders: updated,
        updatedAt: now,
      ),
    );
    await syncMeetingSchedule(saved);

    await _repository.addActivityLog(
      ActivityLog(
        id: const Uuid().v4(),
        userId: meeting.userId,
        meetingId: meeting.id,
        actionTitle: 'Reminder Rescheduled',
        note: 'Moved reminder to ${newDateTime.toLocal()}',
        statusKey: meeting.status.key,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return saved;
  }
}
