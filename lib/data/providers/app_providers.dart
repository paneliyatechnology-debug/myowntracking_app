import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/calendar_invitation_service.dart';
import '../../core/services/firebase_bootstrap.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/permission_service.dart';
import '../../core/services/reminder_engine.dart';
import '../../core/services/rest_api_client.dart';
import '../../core/services/visit_verification_service.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/utils/validators.dart';
import '../models/activity_log.dart';
import '../models/app_notification.dart';
import '../models/app_settings.dart';
import '../models/calendar_invitation.dart';
import '../models/client.dart';
import '../models/company.dart';
import '../models/enums.dart';
import '../models/followup.dart';
import '../models/meeting.dart';
import '../models/organization.dart';
import '../models/user_profile.dart';
import '../models/visit.dart';
import '../repositories/auth_repository.dart';
import '../repositories/firestore_smart_meet_repository.dart';
import '../repositories/local_smart_meet_repository.dart';
import '../repositories/rest_auth_repository.dart';
import '../repositories/rest_smart_meet_repository.dart';
import '../repositories/smart_meet_repository.dart';

final localStorageProvider = Provider<LocalStorageService>((ref) {
  throw UnimplementedError('localStorageProvider must be overridden');
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  throw UnimplementedError('notificationServiceProvider must be overridden');
});

final isFirebaseActiveProvider = Provider<bool>((ref) {
  return FirebaseBootstrap.isFirebaseActive;
});

final permissionServiceProvider = Provider<PermissionService>((ref) {
  return const PermissionService();
});

final restApiClientProvider = Provider<RestApiClient>((ref) {
  final storage = ref.watch(localStorageProvider);
  return RestApiClient(storage);
});

final restAuthRepositoryProvider = Provider<RestAuthRepository>((ref) {
  return RestAuthRepository(
    ref.watch(restApiClientProvider),
    ref.watch(localStorageProvider),
  );
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (ApiConfig.isRestBackendEnabled) {
    return ref.watch(restAuthRepositoryProvider);
  }
  final storage = ref.watch(localStorageProvider);
  if (ref.watch(isFirebaseActiveProvider)) {
    return FirebaseAuthRepository(
      FirebaseAuth.instance,
      FirebaseFirestore.instance,
      storage: storage,
      notificationService: ref.watch(notificationServiceProvider),
    );
  }
  return LocalAuthRepository(storage);
});

final smartMeetRepositoryProvider = Provider<SmartMeetRepository>((ref) {
  final storage = ref.watch(localStorageProvider);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  final mode = storage.readMap(AppConstants.prefAuthMode)?['mode']?.toString();
  final isDemoOrLocal =
      mode == 'demo' || (user != null && user.userId.startsWith('local_'));

  if (isDemoOrLocal) {
    return LocalSmartMeetRepository(storage);
  }
  if (ApiConfig.isRestBackendEnabled &&
      (ref.watch(restApiClientProvider).accessToken?.isNotEmpty == true ||
          user != null)) {
    return RestSmartMeetRepository(
      ref.watch(restApiClientProvider),
      storage,
      authRepository: ref.watch(restAuthRepositoryProvider),
    );
  }
  if (ref.watch(isFirebaseActiveProvider)) {
    return FirestoreSmartMeetRepository(
      FirebaseFirestore.instance,
      FirebaseStorage.instance,
    );
  }
  return LocalSmartMeetRepository(storage);
});

final visitVerificationServiceProvider = Provider<VisitVerificationService>((
  ref,
) {
  return VisitVerificationService();
});

final calendarInvitationServiceProvider = Provider<CalendarInvitationService>((
  ref,
) {
  final storage = ref.watch(localStorageProvider);
  final mode = storage.readMap(AppConstants.prefAuthMode)?['mode']?.toString();
  final useRest =
      ApiConfig.isRestBackendEnabled &&
      mode != 'demo' &&
      (ref.watch(restApiClientProvider).accessToken?.isNotEmpty == true);
  return CalendarInvitationService(
    repository: ref.watch(smartMeetRepositoryProvider),
    transport: useRest
        ? RestEmailInvitationTransport(ref.watch(restApiClientProvider))
        : null,
  );
});

final organizationProvider = StreamProvider<Organization?>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(null);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchOrganization(user.effectiveOrganizationId);
});

final currentCompanyProvider = StreamProvider<Company?>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(null);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchCompany(user.effectiveCompanyId);
});

final employeesProvider = StreamProvider<List<EmployeeRecord>>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchEmployees(user.effectiveCompanyId, actor: user);
});

final teamsProvider = StreamProvider<List<TeamRecord>>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchTeams(user.effectiveCompanyId);
});

final employeeInvitationsProvider = StreamProvider<List<EmployeeInvitation>>((
  ref,
) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null || !user.role.isAdminOrAbove) {
    return Stream.value(const []);
  }
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchEmployeeInvitations(user.effectiveCompanyId);
});

final companyActivityLogsProvider = StreamProvider<List<ActivityLog>>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchActivityLogs(user.userId, companyId: user.effectiveCompanyId);
});

final managedTeamMemberIdsProvider = Provider<Set<String>>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return const {};
  final employees = ref.watch(employeesProvider).asData?.value ?? const [];
  final teams = ref.watch(teamsProvider).asData?.value ?? const [];
  final ids = <String>{user.userId};
  for (final e in employees) {
    if (e.managerId == user.userId ||
        (user.teamId.isNotEmpty && e.teamId == user.teamId)) {
      ids.add(e.userId);
    }
  }
  for (final t in teams) {
    if (t.managerId == user.userId || t.id == user.teamId) {
      ids.addAll(t.memberIds);
    }
  }
  return ids;
});

final teamMembersProvider = StreamProvider<List<TeamMember>>((ref) {
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  if (user == null) return Stream.value(const []);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchTeamMembers(user.effectiveOrganizationId);
});

final reminderEngineProvider = Provider<ReminderEngine>((ref) {
  final repo = ref.watch(smartMeetRepositoryProvider);
  final engine = ReminderEngine(
    repository: repo,
    notificationService: ref.watch(notificationServiceProvider),
    cloudFunctionsActive: repo is FirestoreSmartMeetRepository,
  );
  ref.onDispose(engine.stopMonitoring);
  return engine;
});

final currentUserStreamProvider = StreamProvider<UserProfile?>((ref) {
  return ref.watch(authRepositoryProvider).watchCurrentUser();
});

final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(currentUserStreamProvider).asData?.value?.userId;
});

final clientsProvider = StreamProvider<List<Client>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchClients(uid, companyId: user?.effectiveCompanyId, actor: user);
});

final meetingsProvider = StreamProvider<List<Meeting>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchMeetings(uid, companyId: user?.effectiveCompanyId, actor: user);
});

final visitsProvider = StreamProvider<List<Visit>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchVisits(uid, companyId: user?.effectiveCompanyId, actor: user);
});

final followupsProvider = StreamProvider<List<Followup>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchFollowups(uid, companyId: user?.effectiveCompanyId, actor: user);
});

final notificationsProvider = StreamProvider<List<AppNotification>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  final user = ref.watch(currentUserStreamProvider).asData?.value;
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchNotifications(uid, companyId: user?.effectiveCompanyId);
});

final calendarInvitationsProvider = StreamProvider<List<CalendarInvitation>>((
  ref,
) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(smartMeetRepositoryProvider).watchCalendarInvitations(uid);
});

final emailLogsProvider = StreamProvider<List<EmailLog>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(smartMeetRepositoryProvider).watchEmailLogs(uid);
});

final meetingLogsProvider = StreamProvider.family<List<ActivityLog>, String>((
  ref,
  meetingId,
) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref
      .watch(smartMeetRepositoryProvider)
      .watchActivityLogs(uid, meetingId: meetingId);
});

final appSettingsProvider = StreamProvider<AppSettings>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    final now = DateTime.now();
    return Stream.value(AppSettings(createdAt: now, updatedAt: now));
  }
  return ref.watch(smartMeetRepositoryProvider).watchSettings(uid);
});

class DarkModeNotifier extends Notifier<bool> {
  bool _hasLocalOverride = false;

  @override
  bool build() {
    final storage = ref.read(localStorageProvider);
    final uid = ref.watch(currentUserIdProvider);

    ref.listen<AsyncValue<AppSettings>>(appSettingsProvider, (_, next) {
      final remoteDark = next.asData?.value.darkMode;
      if (remoteDark != null && !_hasLocalOverride && state != remoteDark) {
        state = remoteDark;
      }
    });

    if (uid != null && uid.isNotEmpty) {
      final perUser = storage.readMap('smartmeet_theme_$uid');
      if (perUser != null && perUser.containsKey('darkMode')) {
        return perUser['darkMode'] == true;
      }
    }
    final localMap = storage.readMap(AppConstants.prefSettings);
    if (localMap != null && localMap.containsKey('darkMode')) {
      return localMap['darkMode'] == true;
    }
    return ref.read(appSettingsProvider).asData?.value.darkMode ?? false;
  }

  void setDarkMode(bool value) {
    _hasLocalOverride = true;
    if (state != value) {
      state = value;
    }
    final storage = ref.read(localStorageProvider);
    final uid = ref.read(currentUserIdProvider);
    if (uid != null && uid.isNotEmpty) {
      unawaited(storage.writeMap('smartmeet_theme_$uid', {'darkMode': value}));
    }
  }
}

final darkModeProvider = NotifierProvider<DarkModeNotifier, bool>(
  DarkModeNotifier.new,
);

enum ScheduleFilter {
  smart('Priority & Time'),
  nextUp('Next Up'),
  missed('Missed'),
  past('Done / Past');

  const ScheduleFilter(this.label);
  final String label;
}

class DashboardScheduleSorter {
  DashboardScheduleSorter._();

  static int priorityWeight(MeetingPriority p) {
    switch (p) {
      case MeetingPriority.urgent:
        return 4;
      case MeetingPriority.high:
        return 3;
      case MeetingPriority.medium:
        return 2;
      case MeetingPriority.low:
        return 1;
    }
  }

  /// Buckets: 0 = Next Up (after/at now), 1 = Missed / Past Time, 2 = Done / Cancelled.
  static int bucketOf(Meeting m, DateTime now) {
    if (m.status.isClosed) return 2;
    if (m.status.isMissed) return 1;
    final inMotion =
        m.status == MeetingStatus.meetingStarted ||
        m.status == MeetingStatus.onTheWay ||
        m.status == MeetingStatus.reachedLocation;
    final cutoff = (m.endTime.isNotEmpty || inMotion)
        ? m.endDateTime
        : m.startDateTime;
    return cutoff.isBefore(now) ? 1 : 0;
  }

  static List<Meeting> sortAndFilter(
    List<Meeting> items, {
    required DateTime now,
    ScheduleFilter filter = ScheduleFilter.smart,
  }) {
    final filtered = items.where((m) {
      final b = bucketOf(m, now);
      switch (filter) {
        case ScheduleFilter.smart:
          return true;
        case ScheduleFilter.nextUp:
          return b == 0;
        case ScheduleFilter.missed:
          return b == 1;
        case ScheduleFilter.past:
          return b == 2;
      }
    }).toList();

    filtered.sort((a, b) {
      final ba = bucketOf(a, now);
      final bb = bucketOf(b, now);
      if (ba != bb) return ba.compareTo(bb);

      if (ba == 0) {
        // Next Up: nearest time after current time first, then higher priority.
        final timeCmp = a.startDateTime.compareTo(b.startDateTime);
        if (timeCmp != 0) return timeCmp;
        return priorityWeight(b.priority).compareTo(priorityWeight(a.priority));
      }
      if (ba == 1) {
        // Missed: higher priority first, then most recently missed.
        final prioCmp = priorityWeight(b.priority)
            .compareTo(priorityWeight(a.priority));
        if (prioCmp != 0) return prioCmp;
        return b.startDateTime.compareTo(a.startDateTime);
      }
      // Done / Past: latest first at the bottom.
      return b.startDateTime.compareTo(a.startDateTime);
    });
    return filtered;
  }

  static List<Followup> sortFollowups(List<Followup> items, DateTime now) {
    final list = List<Followup>.from(items);
    list.sort((a, b) {
      int fBucket(Followup f) {
        if (!f.status.isActive) return 2;
        return f.scheduledDateTime.isBefore(now) ? 1 : 0;
      }

      final ba = fBucket(a);
      final bb = fBucket(b);
      if (ba != bb) return ba.compareTo(bb);
      if (ba == 0) {
        return a.scheduledDateTime.compareTo(b.scheduledDateTime);
      }
      return b.scheduledDateTime.compareTo(a.scheduledDateTime);
    });
    return list;
  }
}

class DashboardMetrics {
  const DashboardMetrics({
    required this.todaySchedule,
    required this.todayMeetingsCount,
    required this.todayVisitsCount,
    required this.pendingFollowupsCount,
    required this.completedCount,
    required this.overdueCount,
    required this.upcomingMeetings,
    required this.todayFollowups,
    required this.overdueFollowups,
    required this.unreadNotificationsCount,
  });

  final List<Meeting> todaySchedule;
  final int todayMeetingsCount;
  final int todayVisitsCount;
  final int pendingFollowupsCount;
  final int completedCount;
  final int overdueCount;
  final List<Meeting> upcomingMeetings;
  final List<Followup> todayFollowups;
  final List<Followup> overdueFollowups;
  final int unreadNotificationsCount;
}

final dashboardMetricsProvider = Provider<DashboardMetrics>((ref) {
  final meetings = ref.watch(meetingsProvider).asData?.value ?? const [];
  final followups = ref.watch(followupsProvider).asData?.value ?? const [];
  final notifications =
      ref.watch(notificationsProvider).asData?.value ?? const [];

  final now = DateTime.now();
  final todaySchedule = DashboardScheduleSorter.sortAndFilter(
    meetings.where((m) => DateTimeUtils.isToday(m.meetingDate)).toList(),
    now: now,
  );

  final todayMeetingsCount = todaySchedule
      .where(
        (m) => !m.meetingType.isVisit && m.meetingType != EntryType.followup,
      )
      .length;
  final todayVisitsCount = todaySchedule
      .where((m) => m.meetingType.isVisit)
      .length;

  final todayFollowups = DashboardScheduleSorter.sortFollowups(
    followups.where((f) => f.status.isActive && f.isToday).toList(),
    now,
  );

  final overdueFollowups = followups.where((f) => f.isOverdue).toList()
    ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));

  final pendingFollowupsCount = followups
      .where((f) => f.status.isActive)
      .length;

  final completedCount = meetings.where((m) => m.status.isCompleted).length;

  final overdueMeetingsCount = meetings.where((m) => m.isOverdue).length;
  final overdueCount = overdueMeetingsCount + overdueFollowups.length;

  final upcomingMeetings =
      meetings
          .where(
            (m) =>
                !m.status.isClosed &&
                m.startDateTime.isAfter(now) &&
                !DateTimeUtils.isToday(m.meetingDate),
          )
          .toList()
        ..sort((a, b) {
          final t = a.startDateTime.compareTo(b.startDateTime);
          if (t != 0) return t;
          return DashboardScheduleSorter.priorityWeight(b.priority)
              .compareTo(DashboardScheduleSorter.priorityWeight(a.priority));
        });

  final unreadNotificationsCount = notifications.where((n) => !n.isRead).length;

  return DashboardMetrics(
    todaySchedule: todaySchedule,
    todayMeetingsCount: todayMeetingsCount,
    todayVisitsCount: todayVisitsCount,
    pendingFollowupsCount: pendingFollowupsCount,
    completedCount: completedCount,
    overdueCount: overdueCount,
    upcomingMeetings: upcomingMeetings,
    todayFollowups: todayFollowups,
    overdueFollowups: overdueFollowups,
    unreadNotificationsCount: unreadNotificationsCount,
  );
});

final smartMeetControllerProvider = Provider<SmartMeetController>((ref) {
  return SmartMeetController(ref);
});

class SmartMeetController {
  SmartMeetController(this._ref);

  final Ref _ref;
  final _uuid = const Uuid();

  SmartMeetRepository get _repo => _ref.read(smartMeetRepositoryProvider);
  ReminderEngine get _engine => _ref.read(reminderEngineProvider);
  CalendarInvitationService get _invService =>
      _ref.read(calendarInvitationServiceProvider);
  String get _userId => _ref.read(currentUserIdProvider) ?? '';
  String get _orgId =>
      _ref
          .read(currentUserStreamProvider)
          .asData
          ?.value
          ?.effectiveOrganizationId ??
      (_userId.isNotEmpty ? 'org_$_userId' : '');

  Future<Client?> findClientByMobile(String mobile) async {
    final key = Validators.phoneMatchKey(mobile);
    if (key.isEmpty) return null;
    final clients = await _repo.getClients(_userId);
    for (final c in clients) {
      if (Validators.phoneMatchKey(c.mobile) == key) {
        return c;
      }
    }
    return null;
  }

  Future<Meeting> saveMeetingWithWorkflow({
    required Meeting draft,
    required bool isEdit,
  }) async {
    final now = DateTime.now();
    var clientId = draft.clientId;

    if (clientId.isEmpty) {
      final matched = draft.mobile.trim().isNotEmpty
          ? await findClientByMobile(draft.mobile)
          : null;
      if (matched != null) {
        final updatedClient = await _repo.saveClient(
          matched.copyWith(
            name: draft.clientName,
            businessName: draft.businessName.isNotEmpty
                ? draft.businessName
                : matched.businessName,
            email: draft.email.isNotEmpty ? draft.email : matched.email,
            address: draft.address.isNotEmpty ? draft.address : matched.address,
            city: draft.city.isNotEmpty ? draft.city : matched.city,
            contactPerson: draft.contactPerson.isNotEmpty
                ? draft.contactPerson
                : matched.contactPerson,
            updatedAt: now,
          ),
        );
        clientId = updatedClient.id;
      } else {
        final newClient = await _repo.saveClient(
          Client(
            id: 'cli_${_uuid.v4().substring(0, 10)}',
            userId: _userId,
            organizationId: _orgId,
            name: draft.clientName,
            businessName: draft.businessName,
            mobile: draft.mobile,
            email: draft.email,
            address: draft.address,
            city: draft.city,
            contactPerson: draft.contactPerson,
            createdAt: now,
            updatedAt: now,
          ),
        );
        clientId = newClient.id;
      }
    }

    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final assigneeId = draft.assignedToUserId.isNotEmpty
        ? draft.assignedToUserId
        : _userId;
    final assigneeRecord = assigneeId != _userId
        ? (_ref.read(employeesProvider).asData?.value ?? const [])
              .where((e) => e.userId == assigneeId)
              .firstOrNull
        : null;
    final meeting = draft.copyWith(
      userId: _userId,
      organizationId: _orgId,
      companyId: _orgId,
      assignedToUserId: assigneeId,
      teamId: draft.teamId.isNotEmpty
          ? draft.teamId
          : (assigneeRecord?.teamId.isNotEmpty == true
                ? assigneeRecord!.teamId
                : (actor?.teamId ?? '')),
      managerId: draft.managerId.isNotEmpty
          ? draft.managerId
          : (assigneeRecord?.managerId.isNotEmpty == true
                ? assigneeRecord!.managerId
                : (actor?.managerId ?? '')),
      clientId: clientId,
      calendarEventUid: draft.calendarEventUid.isNotEmpty
          ? draft.calendarEventUid
          : '${draft.id}@smartmeet.app',
      updatedAt: now,
    );

    Meeting? previous;
    if (isEdit) {
      previous = (await _repo.getMeetings(_userId))
          .where((m) => m.id == meeting.id)
          .firstOrNull;
      if (previous != null) {
        await _engine.cancelMeetingSchedule(previous);
      }
    }

    var saved = await _repo.saveMeeting(meeting);
    await _engine.syncMeetingSchedule(saved);

    await _repo.addActivityLog(
      ActivityLog(
        id: _uuid.v4(),
        userId: _userId,
        companyId: _orgId,
        actorName: actor?.name ?? '',
        meetingId: saved.id,
        actionTitle: isEdit ? 'Meeting Updated' : 'Meeting Created',
        note: '${saved.meetingType.label} with ${saved.clientName}',
        statusKey: saved.status.key,
        createdAt: now,
        updatedAt: now,
      ),
    );

    // Send or update Calendar Invitation if requested and client email is valid
    if (saved.sendCalendarInvitation && saved.email.trim().isNotEmpty) {
      final organizer =
          _ref.read(currentUserStreamProvider).asData?.value ??
          UserProfile(
            id: _userId,
            userId: _userId,
            name: 'SmartMeet Organizer',
            email: '',
            createdAt: now,
            updatedAt: now,
          );
      final tzName =
          _ref.read(appSettingsProvider).asData?.value.timezone ??
          'Asia/Kolkata';
      final invRes = await _invService.sendOrUpdate(
        meeting: saved,
        organizer: organizer,
        timezoneName: tzName,
        isUpdate: isEdit && previous?.calendarEventUid.isNotEmpty == true,
      );
      saved = invRes.meeting;
    }

    // Automatically create linked Follow-up (when scheduled directly as a Follow-up
    // or when nextFollowupRequired is set, preventing duplicates for same date/time)
    if (!isEdit &&
        saved.meetingType == EntryType.followup &&
        !saved.nextFollowupRequired) {
      await createFollowup(
        meetingId: saved.id,
        clientId: clientId,
        clientName: saved.clientName,
        businessName: saved.businessName,
        mobile: saved.mobile,
        date: saved.meetingDate,
        time: saved.startTime,
        type: EntryType.followup,
        description: saved.purpose.isNotEmpty
            ? saved.purpose
            : (saved.meetingDescription.isNotEmpty
                  ? saved.meetingDescription
                  : 'Scheduled follow-up'),
        relatedTitle: saved.purpose,
        enableReminder: saved.reminderEnabled,
        assignedToUserId: saved.assignedToUserId,
      );
    } else if (saved.nextFollowupRequired && saved.nextFollowupDate != null) {
      final fTime = saved.nextFollowupTime.isNotEmpty
          ? saved.nextFollowupTime
          : saved.startTime;
      final fDate = saved.nextFollowupDate!;
      final existingFollowups = await _repo.getFollowups(_userId);
      final duplicateExists = existingFollowups.any(
        (f) =>
            f.meetingId == saved.id &&
            f.status.isActive &&
            DateTimeUtils.isSameDay(f.followupDate, fDate) &&
            f.followupTime == fTime,
      );

      if (!duplicateExists) {
        final fDateTime = DateTimeUtils.combineDateAndTime(
          fDate,
          DateTimeUtils.parseTimeString(fTime),
        );
        final followup = Followup(
          id: 'fup_${_uuid.v4().substring(0, 10)}',
          userId: _userId,
          organizationId: _orgId,
          companyId: _orgId,
          assignedToUserId: saved.assignedToUserId,
          teamId: saved.teamId,
          meetingId: saved.id,
          clientId: clientId,
          clientName: saved.clientName,
          businessName: saved.businessName,
          mobile: saved.mobile,
          followupDate: fDate,
          followupTime: fTime,
          followupType: saved.nextFollowupType ?? EntryType.followup,
          description: saved.followupDescription.isNotEmpty
              ? saved.followupDescription
              : 'Follow-up from ${saved.purpose}',
          reminderDateTime: fDateTime.subtract(const Duration(minutes: 15)),
          notificationId:
              (DateTime.now().millisecondsSinceEpoch % 800000) + 100000,
          status: FollowupStatus.scheduled,
          relatedMeetingTitle: saved.purpose.isNotEmpty
              ? saved.purpose
              : saved.meetingType.label,
          createdAt: now,
          updatedAt: now,
        );
        await _repo.saveFollowup(followup);
        await _engine.syncFollowupSchedule(followup);

        await _repo.addActivityLog(
          ActivityLog(
            id: _uuid.v4(),
            userId: _userId,
            companyId: _orgId,
            actorName: actor?.name ?? '',
            meetingId: saved.id,
            actionTitle: 'Follow-up Created',
            note:
                'Next follow-up scheduled for ${DateTimeUtils.formatDate(fDate)} at ${DateTimeUtils.formatTimeStringDisplay(fTime)}',
            statusKey: saved.status.key,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }

    final placeLabel = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    final isAssignedToOther =
        saved.assignedToUserId.isNotEmpty && saved.assignedToUserId != _userId;
    if (isAssignedToOther) {
      await _notifyAssignedStaffLocal(
        assigneeUserId: saved.assignedToUserId,
        notifPrefix: 'assign_mtg_${saved.id}_${now.millisecondsSinceEpoch}',
        title: saved.meetingType == EntryType.followup
            ? 'New Follow-up Assigned'
            : (saved.meetingType.isVisit
                  ? 'New Visit Assigned'
                  : 'New Meeting Assigned'),
        body:
            '${actor?.name ?? 'Admin'} assigned you a ${saved.meetingType.label.toLowerCase()} for $placeLabel.',
        type: saved.meetingType.isVisit
            ? AppNotificationType.newMeetingAssigned
            : AppNotificationType.teamActivity,
        meetingId: saved.id,
        clientId: clientId,
        navigationRoute: '/meetings/${saved.id}',
      );
    } else {
      final actionVerb = isEdit ? 'Edited' : 'Scheduled';
      await _notifySupervisors(
        actor: actor,
        notifPrefix: 'mtg_head_${saved.id}_${now.millisecondsSinceEpoch}',
        title:
            '${saved.meetingType.label} $actionVerb: ${actor?.name ?? 'Staff'} · $placeLabel',
        body: saved.purpose.trim().isNotEmpty
            ? '${saved.purpose.trim()} — ${DateTimeUtils.formatDate(saved.meetingDate)} ${DateTimeUtils.formatTimeStringDisplay(saved.startTime)}.'
            : 'Tap to review ${saved.meetingType.label.toLowerCase()} details.',
        type: saved.meetingType.isVisit
            ? AppNotificationType.visitReminder
            : AppNotificationType.teamActivity,
        meetingId: saved.id,
        clientId: clientId,
      );
    }

    return saved;
  }

  /// Admin/Manager schedules & assigns a Visit to a specific staff member without
  /// requiring on-site selfie/GPS from the Admin. The backend sends a direct
  /// `visit_assigned` push + in-app notification to the chosen staff member.
  Future<Visit> assignVisitToStaff({
    required String selectedClientId,
    required String shopOrOfficeName,
    String contactPersonName = '',
    String mobile = '',
    String notes = '',
    required DateTime scheduledDateTime,
    required EmployeeRecord assignee,
  }) async {
    final now = DateTime.now();
    final trimmedShop = shopOrOfficeName.trim();
    final trimmedPerson = contactPersonName.trim();
    final trimmedMobile = mobile.trim();
    final trimmedNotes = notes.trim();
    final displayClientName = trimmedPerson.isNotEmpty
        ? trimmedPerson
        : trimmedShop;

    var clientId = selectedClientId.trim();
    if (clientId.isEmpty) {
      final matched = trimmedMobile.isNotEmpty
          ? await findClientByMobile(trimmedMobile)
          : null;
      if (matched != null) {
        clientId = matched.id;
      } else {
        final created = await _repo.saveClient(
          Client(
            id: 'cli_${_uuid.v4().substring(0, 10)}',
            userId: _userId,
            organizationId: _orgId,
            companyId: _orgId,
            name: displayClientName,
            businessName: trimmedShop,
            mobile: trimmedMobile,
            contactPerson: trimmedPerson,
            createdAt: now,
            updatedAt: now,
          ),
        );
        clientId = created.id;
      }
    }

    final visitId = 'vis_${_uuid.v4().substring(0, 10)}';
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final savedVisit = await _repo.saveVisit(
      Visit(
        id: visitId,
        visitId: visitId,
        userId: _userId,
        organizationId: _orgId,
        companyId: _orgId,
        employeeId: assignee.userId,
        employeeName: assignee.name,
        teamId: assignee.teamId,
        managerId: assignee.managerId,
        meetingId: '',
        clientId: clientId,
        clientName: displayClientName,
        businessName: trimmedShop,
        mobile: trimmedMobile,
        selfieStoragePath: '',
        selfieCapturedAt: scheduledDateTime,
        latitude: 0,
        longitude: 0,
        accuracyMeters: 0,
        locationCapturedAt: scheduledDateTime,
        checkInTime: scheduledDateTime,
        visitStatus: VisitStatus.scheduled,
        verificationStatus: VisitVerificationStatus.pendingReview,
        verificationLocked: false,
        notes: trimmedNotes,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await _notifyAssignedStaffLocal(
      assigneeUserId: assignee.userId,
      notifPrefix: 'assign_vis_${savedVisit.id}_${now.millisecondsSinceEpoch}',
      title: 'New Visit Assigned',
      body:
          '${actor?.name ?? 'Admin'} assigned you a visit for ${trimmedShop.isNotEmpty ? trimmedShop : displayClientName}. Tap to inspect & check in.',
      type: AppNotificationType.newMeetingAssigned,
      visitId: savedVisit.id,
      clientId: clientId,
      navigationRoute: '/visits/${savedVisit.id}',
    );

    return savedVisit;
  }

  /// Checks into a pre-assigned SCHEDULED visit with live selfie + GPS.
  Future<Visit> completeScheduledVisitCheckIn({
    required Visit visit,
    required Uint8List compressedSelfieBytes,
    required DateTime selfieCapturedAt,
    required CapturedGpsData gps,
    required double acceptableAccuracyMeters,
    void Function(double progress)? onUploadProgress,
  }) async {
    final now = DateTime.now();
    final storagePath = await _repo.uploadVisitSelfie(
      userId: _userId,
      companyId: visit.effectiveCompanyId.isNotEmpty
          ? visit.effectiveCompanyId
          : _orgId,
      visitId: visit.id,
      bytes: compressedSelfieBytes,
      onProgress: onUploadProgress,
    );
    final verification = gps.accuracyMeters <= acceptableAccuracyMeters
        ? VisitVerificationStatus.verified
        : VisitVerificationStatus.poorAccuracy;
    final savedVisit = await _repo.saveVisit(
      visit.copyWith(
        selfieStoragePath: storagePath,
        selfieLocalBase64: base64Encode(compressedSelfieBytes),
        selfieCapturedAt: selfieCapturedAt,
        latitude: gps.latitude,
        longitude: gps.longitude,
        accuracyMeters: gps.accuracyMeters,
        locationCapturedAt: gps.capturedAt,
        reverseGeocodedAddress: gps.address,
        checkInTime: now,
        visitStatus: VisitStatus.checkedIn,
        verificationStatus: verification,
        verificationLocked: true,
        updatedAt: now,
      ),
    );
    return savedVisit;
  }

  /// Records an on-spot instant visit: captures shop/office name, live selfie,
  /// current GPS + timestamp automatically (no manual time selection), discussion notes,
  /// and optionally schedules a next follow-up if a re-meeting is needed.
  Future<({Meeting meeting, Visit visit})> recordInstantVisit({
    required String selectedClientId,
    required String shopOrOfficeName,
    String contactPersonName = '',
    String mobile = '',
    required String discussion,
    required Uint8List compressedSelfieBytes,
    required DateTime selfieCapturedAt,
    required CapturedGpsData gps,
    required double acceptableAccuracyMeters,
    bool scheduleNextFollowup = false,
    DateTime? nextFollowupDate,
    String nextFollowupTime = '',
    String nextFollowupNote = '',
    void Function(double progress)? onUploadProgress,
  }) async {
    final now = DateTime.now();
    final trimmedShop = shopOrOfficeName.trim();
    final trimmedPerson = contactPersonName.trim();
    final trimmedMobile = mobile.trim();
    final trimmedDiscussion = discussion.trim();
    final trimmedNextNote = nextFollowupNote.trim();
    final displayClientName = trimmedPerson.isNotEmpty
        ? trimmedPerson
        : trimmedShop;

    var clientId = selectedClientId.trim();
    if (clientId.isEmpty) {
      final matched = trimmedMobile.isNotEmpty
          ? await findClientByMobile(trimmedMobile)
          : null;
      if (matched != null) {
        final updated = await _repo.saveClient(
          matched.copyWith(
            name: trimmedPerson.isNotEmpty ? trimmedPerson : matched.name,
            businessName: trimmedShop,
            address: gps.address.isNotEmpty ? gps.address : matched.address,
            updatedAt: now,
          ),
        );
        clientId = updated.id;
      } else {
        final created = await _repo.saveClient(
          Client(
            id: 'cli_${_uuid.v4().substring(0, 10)}',
            userId: _userId,
            organizationId: _orgId,
            companyId: _orgId,
            name: displayClientName,
            businessName: trimmedShop,
            mobile: trimmedMobile,
            address: gps.address,
            contactPerson: trimmedPerson,
            createdAt: now,
            updatedAt: now,
          ),
        );
        clientId = created.id;
      }
    }

    final meetingId = 'mtg_${_uuid.v4().substring(0, 10)}';
    final visitId = 'vis_${_uuid.v4().substring(0, 10)}';
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final initialMeeting = await _repo.saveMeeting(
      Meeting(
        id: meetingId,
        userId: _userId,
        organizationId: _orgId,
        companyId: _orgId,
        teamId: actor?.teamId ?? '',
        managerId: actor?.managerId ?? '',
        clientId: clientId,
        clientName: displayClientName,
        businessName: trimmedShop,
        mobile: trimmedMobile,
        address: gps.address,
        contactPerson: trimmedPerson,
        meetingType: EntryType.shopVisit,
        meetingDate: DateTimeUtils.dateOnly(now),
        startTime: DateTimeUtils.formatDateTimeAsStorageTime(selfieCapturedAt),
        endTime: DateTimeUtils.formatDateTimeAsStorageTime(now),
        location: gps.address.isNotEmpty ? gps.address : trimmedShop,
        purpose: trimmedShop,
        meetingDescription: trimmedDiscussion,
        followupDescription: trimmedNextNote,
        nextFollowupRequired: scheduleNextFollowup,
        nextFollowupDate: scheduleNextFollowup ? nextFollowupDate : null,
        nextFollowupTime: scheduleNextFollowup ? nextFollowupTime : '',
        nextFollowupType: scheduleNextFollowup ? EntryType.followup : null,
        status: MeetingStatus.completed,
        statusNote: 'Instant visit recorded on-site',
        reminderEnabled: false,
        calendarEventUid: '$meetingId@smartmeet.app',
        activeVisitId: visitId,
        completedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final storagePath = await _repo.uploadVisitSelfie(
      userId: _userId,
      companyId: _orgId,
      visitId: visitId,
      bytes: compressedSelfieBytes,
      onProgress: onUploadProgress,
    );

    final verification = gps.accuracyMeters <= acceptableAccuracyMeters
        ? VisitVerificationStatus.verified
        : VisitVerificationStatus.poorAccuracy;

    final checkedInVisit = await _repo.saveVisit(
      Visit(
        id: visitId,
        visitId: visitId,
        userId: _userId,
        organizationId: _orgId,
        companyId: _orgId,
        employeeId: _userId,
        employeeName: actor?.name ?? 'Employee',
        teamId: actor?.teamId ?? '',
        managerId: actor?.managerId ?? '',
        meetingId: initialMeeting.id,
        clientId: clientId,
        clientName: displayClientName,
        businessName: trimmedShop,
        mobile: trimmedMobile,
        selfieStoragePath: storagePath,
        selfieLocalBase64: base64Encode(compressedSelfieBytes),
        selfieCapturedAt: selfieCapturedAt,
        latitude: gps.latitude,
        longitude: gps.longitude,
        accuracyMeters: gps.accuracyMeters,
        locationCapturedAt: gps.capturedAt,
        reverseGeocodedAddress: gps.address,
        checkInTime: selfieCapturedAt,
        visitStatus: VisitStatus.checkedIn,
        verificationStatus: verification,
        verificationLocked: true,
        notes: trimmedDiscussion,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final durationSecs = now
        .difference(selfieCapturedAt)
        .inSeconds
        .clamp(0, 86400);
    final completedVisit = await _repo.saveVisit(
      checkedInVisit.copyWith(
        checkOutTime: now,
        checkOutLatitude: gps.latitude,
        checkOutLongitude: gps.longitude,
        checkOutAccuracyMeters: gps.accuracyMeters,
        checkOutAddress: gps.address,
        durationSeconds: durationSecs,
        visitStatus: VisitStatus.completed,
        notes: trimmedDiscussion,
        updatedAt: now,
      ),
    );

    await _repo.addActivityLog(
      ActivityLog(
        id: _uuid.v4(),
        userId: _userId,
        companyId: _orgId,
        actorName: actor?.name ?? '',
        meetingId: initialMeeting.id,
        actionTitle: 'Instant Visit Recorded',
        note:
            '$trimmedShop · $trimmedDiscussion${gps.address.isNotEmpty ? ' (${gps.address})' : ''}',
        statusKey: MeetingStatus.completed.key,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await _notifySupervisors(
      actor: actor,
      notifPrefix: 'visit_head_${completedVisit.id}',
      title: 'Approve Visit: ${actor?.name ?? 'Staff'} · $trimmedShop',
      body: '$trimmedDiscussion — Check photo, GPS & approve visit details.',
      type: AppNotificationType.visitCompleted,
      visitId: completedVisit.id,
      meetingId: initialMeeting.id,
      clientId: clientId,
    );

    if (scheduleNextFollowup && nextFollowupDate != null) {
      await createFollowup(
        meetingId: initialMeeting.id,
        clientId: clientId,
        clientName: displayClientName,
        businessName: trimmedShop,
        mobile: trimmedMobile,
        date: nextFollowupDate,
        time: nextFollowupTime.isNotEmpty ? nextFollowupTime : '11:00',
        type: EntryType.followup,
        description: trimmedNextNote.isNotEmpty
            ? trimmedNextNote
            : 'Re-meeting from visit at $trimmedShop',
        relatedTitle: trimmedShop,
      );
    }

    return (meeting: initialMeeting, visit: completedVisit);
  }

  /// Completes verified visit Check-In: uploads compressed selfie to private Storage
  /// and writes Visit metadata + links Meeting status to In Progress.
  Future<Visit> completeVisitCheckIn({
    required Meeting meeting,
    required Uint8List compressedSelfieBytes,
    required DateTime selfieCapturedAt,
    required CapturedGpsData gps,
    required double acceptableAccuracyMeters,
    void Function(double progress)? onUploadProgress,
  }) async {
    final now = DateTime.now();
    final visitId = 'vis_${_uuid.v4().substring(0, 10)}';
    final actor = _ref.read(currentUserStreamProvider).asData?.value;

    final storagePath = await _repo.uploadVisitSelfie(
      userId: _userId,
      companyId: _orgId,
      visitId: visitId,
      bytes: compressedSelfieBytes,
      onProgress: onUploadProgress,
    );

    final verification = gps.accuracyMeters <= acceptableAccuracyMeters
        ? VisitVerificationStatus.verified
        : VisitVerificationStatus.poorAccuracy;

    final visit = Visit(
      id: visitId,
      visitId: visitId,
      userId: _userId,
      organizationId: _orgId,
      companyId: _orgId,
      employeeId: _userId,
      employeeName: actor?.name ?? 'Employee',
      teamId: actor?.teamId ?? '',
      managerId: actor?.managerId ?? '',
      meetingId: meeting.id,
      clientId: meeting.clientId,
      clientName: meeting.clientName,
      businessName: meeting.businessName,
      mobile: meeting.mobile,
      selfieStoragePath: storagePath,
      selfieLocalBase64: base64Encode(compressedSelfieBytes),
      selfieCapturedAt: selfieCapturedAt,
      latitude: gps.latitude,
      longitude: gps.longitude,
      accuracyMeters: gps.accuracyMeters,
      locationCapturedAt: gps.capturedAt,
      reverseGeocodedAddress: gps.address,
      checkInTime: now,
      visitStatus: VisitStatus.checkedIn,
      verificationStatus: verification,
      verificationLocked: true,
      notes: meeting.meetingDescription,
      createdAt: now,
      updatedAt: now,
    );

    final savedVisit = await _repo.saveVisit(visit);

    await _repo.saveMeeting(
      meeting.copyWith(
        status: MeetingStatus.meetingStarted,
        activeVisitId: savedVisit.id,
        updatedAt: now,
      ),
    );

    await _repo.addActivityLog(
      ActivityLog(
        id: _uuid.v4(),
        userId: _userId,
        companyId: _orgId,
        actorName: actor?.name ?? '',
        meetingId: meeting.id,
        actionTitle: 'Visit Checked In',
        note:
            'GPS (${gps.latitude.toStringAsFixed(5)}, ${gps.longitude.toStringAsFixed(5)}, ±${gps.accuracyMeters.toStringAsFixed(0)}m)${gps.address.isNotEmpty ? ' · ${gps.address}' : ''}',
        statusKey: MeetingStatus.meetingStarted.key,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await _notifySupervisors(
      actor: actor,
      notifPrefix: 'visit_in_head_${savedVisit.id}',
      title:
          'Visit Check-in: ${actor?.name ?? 'Staff'} · ${meeting.businessName.isNotEmpty ? meeting.businessName : meeting.clientName}',
      body: 'Staff checked in on-site. Tap to verify photo & GPS details.',
      type: AppNotificationType.visitReminder,
      visitId: savedVisit.id,
      meetingId: meeting.id,
      clientId: meeting.clientId,
    );

    return savedVisit;
  }

  /// Completes Visit Check-Out: captures optional/required check-out selfie + final GPS,
  /// computes duration, updates verification status honestly, and marks linked Meeting Completed.
  Future<Visit> completeVisitCheckOut({
    required Visit visit,
    Meeting? linkedMeeting,
    required CapturedGpsData checkOutGps,
    Uint8List? checkOutSelfieBytes,
    DateTime? checkOutSelfieCapturedAt,
    double? acceptableAccuracyMeters,
    String notes = '',
    void Function(double progress)? onUploadProgress,
  }) async {
    final now = DateTime.now();
    final durationSecs = now
        .difference(visit.checkInTime)
        .inSeconds
        .clamp(0, 86400 * 7);

    String? checkOutSelfiePath = visit.checkOutSelfieStoragePath;
    if (checkOutSelfieBytes != null) {
      checkOutSelfiePath = await _repo.uploadVisitCheckOutSelfie(
        userId: _userId,
        companyId: visit.effectiveCompanyId.isNotEmpty
            ? visit.effectiveCompanyId
            : _orgId,
        visitId: visit.id,
        bytes: checkOutSelfieBytes,
        onProgress: onUploadProgress,
      );
    }

    final threshold =
        acceptableAccuracyMeters ??
        _ref
            .read(currentCompanyProvider)
            .asData
            ?.value
            ?.acceptableGpsAccuracyMeters ??
        50.0;
    var nextVerification = visit.verificationStatus;
    if (nextVerification == VisitVerificationStatus.verified ||
        nextVerification == VisitVerificationStatus.pendingReview) {
      if (visit.selfieStoragePath.isEmpty ||
          (checkOutSelfieBytes == null &&
              (_ref
                      .read(currentCompanyProvider)
                      .asData
                      ?.value
                      ?.requireCheckoutSelfie ??
                  false))) {
        nextVerification = VisitVerificationStatus.selfieMissing;
      } else if (checkOutGps.accuracyMeters > threshold) {
        nextVerification = VisitVerificationStatus.poorAccuracy;
      }
    }

    final updatedVisit = await _repo.saveVisit(
      visit.copyWith(
        checkOutTime: now,
        checkOutLatitude: checkOutGps.latitude,
        checkOutLongitude: checkOutGps.longitude,
        checkOutAccuracyMeters: checkOutGps.accuracyMeters,
        checkOutAddress: checkOutGps.address,
        checkOutSelfieStoragePath: checkOutSelfiePath,
        checkOutSelfieLocalBase64: checkOutSelfieBytes != null
            ? base64Encode(checkOutSelfieBytes)
            : visit.checkOutSelfieLocalBase64,
        checkOutSelfieCapturedAt: checkOutSelfieCapturedAt,
        durationSeconds: durationSecs,
        visitStatus: VisitStatus.completed,
        verificationStatus: nextVerification,
        notes: notes.isNotEmpty ? notes : visit.notes,
        updatedAt: now,
      ),
    );

    final targetMeeting =
        linkedMeeting ??
        (await _repo.getMeetings(
          _userId,
          companyId: _orgId,
        )).where((m) => m.id == visit.meetingId).firstOrNull;
    if (targetMeeting != null) {
      await updateMeetingStatus(
        meeting: targetMeeting,
        newStatus: MeetingStatus.completed,
        note: 'Checked out after ${updatedVisit.formattedDuration}',
      );
    }

    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final shopLabel = updatedVisit.businessName.isNotEmpty
        ? updatedVisit.businessName
        : updatedVisit.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix:
          'visit_out_head_${updatedVisit.id}_${now.millisecondsSinceEpoch}',
      title: 'Approve Visit: ${actor?.name ?? 'Staff'} · $shopLabel',
      body: updatedVisit.notes.trim().isNotEmpty
          ? '${updatedVisit.notes.trim()} — Check photo, GPS & approve visit.'
          : 'Staff completed check-out (${updatedVisit.formattedDuration}). Tap to approve.',
      type: AppNotificationType.visitCompleted,
      visitId: updatedVisit.id,
      meetingId: updatedVisit.meetingId.isNotEmpty
          ? updatedVisit.meetingId
          : null,
      clientId: updatedVisit.clientId.isNotEmpty ? updatedVisit.clientId : null,
    );

    return updatedVisit;
  }

  Future<Visit> reviewVisitRecord({
    required Visit visit,
    required VisitVerificationStatus status,
    String note = '',
  }) async {
    final reviewer = _ref.read(currentUserStreamProvider).asData?.value;
    if (reviewer == null) {
      throw Exception('You must be signed in to review visits.');
    }
    return _repo.reviewVisit(
      visit: visit,
      reviewer: reviewer,
      status: status,
      note: note,
    );
  }

  Future<EmployeeInvitation> inviteEmployee({
    required String email,
    required String name,
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    if (actor == null) throw Exception('Not signed in.');
    final company =
        _ref.read(currentCompanyProvider).asData?.value ??
        Company(
          id: actor.effectiveCompanyId,
          name: actor.effectiveCompanyName,
          ownerUserId: actor.userId,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
    return _repo.createEmployeeInvitation(
      company: company,
      actor: actor,
      email: email,
      name: name,
      phone: phone,
      designation: designation,
      role: role,
      teamId: teamId,
      managerId: managerId,
    );
  }

  Future<UserProfile> acceptInvitationToken(String token) async {
    final user = _ref.read(currentUserStreamProvider).asData?.value;
    if (user == null) throw Exception('Please sign in first.');
    final updated = await _repo.acceptEmployeeInvitation(
      user: user,
      inviteToken: token,
    );
    _ref.invalidate(currentUserStreamProvider);
    _ref.invalidate(currentCompanyProvider);
    _ref.invalidate(employeesProvider);
    _ref.invalidate(teamsProvider);
    _ref.invalidate(clientsProvider);
    _ref.invalidate(meetingsProvider);
    _ref.invalidate(visitsProvider);
    _ref.invalidate(followupsProvider);
    return updated;
  }

  Future<EmployeeProvisionResult> createEmployeeAccount({
    required String email,
    required String name,
    String password = '',
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    if (actor == null) throw Exception('Not signed in.');
    final company =
        _ref.read(currentCompanyProvider).asData?.value ??
        Company(
          id: actor.effectiveCompanyId,
          companyCode: actor.companyCode,
          name: actor.effectiveCompanyName,
          ownerUserId: actor.userId,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
    return _repo.createEmployeeAccount(
      company: company,
      actor: actor,
      email: email,
      name: name,
      password: password,
      phone: phone,
      designation: designation,
      role: role,
      teamId: teamId,
      managerId: managerId,
    );
  }

  Future<EmployeeRecord> updateEmployeeRecord(EmployeeRecord updated) {
    return _repo.saveEmployee(updated.copyWith(updatedAt: DateTime.now()));
  }

  Future<TeamRecord> saveTeamRecord(TeamRecord team) {
    return _repo.saveTeam(team.copyWith(updatedAt: DateTime.now()));
  }

  Future<void> deleteTeamRecord(String teamId) {
    return _repo.deleteTeam(_orgId, teamId);
  }

  Future<Company> saveCompanySettings(Company company) {
    return _repo.saveCompany(company.copyWith(updatedAt: DateTime.now()));
  }

  Future<int> sendAnnouncement({
    required String title,
    required String body,
    List<String>? targetUserIds,
  }) {
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    if (actor == null) throw Exception('Not signed in.');
    return _repo.sendAdminAnnouncement(
      actor: actor,
      title: title,
      body: body,
      targetUserIds: targetUserIds,
    );
  }

  Future<Meeting> updateMeetingStatus({
    required Meeting meeting,
    required MeetingStatus newStatus,
    String note = '',
  }) async {
    final now = DateTime.now();
    final updated = meeting.copyWith(
      status: newStatus,
      statusNote: note.isNotEmpty ? note : meeting.statusNote,
      completedAt: newStatus == MeetingStatus.completed
          ? now
          : meeting.completedAt,
      clearCompletedAt: newStatus != MeetingStatus.completed,
      updatedAt: now,
    );

    var saved = await _repo.saveMeeting(updated);

    if (saved.status.isClosed) {
      await _engine.cancelMeetingSchedule(saved);
    }

    if (newStatus == MeetingStatus.cancelled &&
        saved.sendCalendarInvitation &&
        saved.email.trim().isNotEmpty) {
      final organizer =
          _ref.read(currentUserStreamProvider).asData?.value ??
          UserProfile(
            id: _userId,
            userId: _userId,
            name: 'SmartMeet Organizer',
            email: '',
            createdAt: now,
            updatedAt: now,
          );
      final tzName =
          _ref.read(appSettingsProvider).asData?.value.timezone ??
          'Asia/Kolkata';
      final invRes = await _invService.cancelInvitation(
        meeting: saved,
        organizer: organizer,
        timezoneName: tzName,
      );
      saved = invRes.meeting;
    }

    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    await _repo.addActivityLog(
      ActivityLog(
        id: _uuid.v4(),
        userId: _userId,
        companyId: _orgId,
        actorName: actor?.name ?? '',
        meetingId: saved.id,
        actionTitle: _timelineLabelForStatus(newStatus),
        note: note.isNotEmpty ? note : 'Status changed to ${newStatus.label}',
        statusKey: newStatus.key,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final placeLabel = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix:
          'mtg_status_${saved.id}_${newStatus.key}_${now.millisecondsSinceEpoch}',
      title:
          '${_timelineLabelForStatus(newStatus)}: ${actor?.name ?? 'Staff'} · $placeLabel',
      body: note.isNotEmpty
          ? note
          : 'Status updated to ${newStatus.label}. Tap to inspect details.',
      type: newStatus == MeetingStatus.cancelled
          ? AppNotificationType.cancelledMeeting
          : (newStatus == MeetingStatus.rescheduled
                ? AppNotificationType.rescheduledMeeting
                : (saved.meetingType.isVisit
                      ? AppNotificationType.visitReminder
                      : AppNotificationType.teamActivity)),
      visitId: saved.activeVisitId?.isNotEmpty == true
          ? saved.activeVisitId
          : null,
      meetingId: saved.id,
      clientId: saved.clientId.isNotEmpty ? saved.clientId : null,
    );

    return saved;
  }

  String _timelineLabelForStatus(MeetingStatus status) {
    switch (status) {
      case MeetingStatus.onTheWay:
        return 'On The Way';
      case MeetingStatus.reachedLocation:
        return 'Reached Location';
      case MeetingStatus.meetingStarted:
        return 'In Progress';
      case MeetingStatus.completed:
        return 'Meeting Completed';
      case MeetingStatus.rescheduled:
        return 'Meeting Rescheduled';
      case MeetingStatus.cancelled:
        return 'Meeting Cancelled';
      case MeetingStatus.notAvailable:
        return 'Client Not Available';
      default:
        return 'Status: ${status.label}';
    }
  }

  Future<Meeting> rescheduleMeeting({
    required Meeting meeting,
    required DateTime newDate,
    required String newStartTime,
    String newEndTime = '',
    String reason = '',
  }) async {
    final now = DateTime.now();
    final newStart = DateTimeUtils.combineDateAndTime(
      newDate,
      DateTimeUtils.parseTimeString(newStartTime),
    );

    final recalculatedReminders = meeting.reminders.map((r) {
      if (r.offsetOption != ReminderOffsetOption.custom) {
        return r.copyWith(
          reminderDateTime: newStart.subtract(r.offsetOption.offset),
          triggered: false,
          clearSnooze: true,
        );
      }
      return r;
    }).toList();

    final updated = meeting.copyWith(
      meetingDate: newDate,
      startTime: newStartTime,
      endTime: newEndTime.isNotEmpty ? newEndTime : meeting.endTime,
      status: MeetingStatus.rescheduled,
      statusNote: reason.isNotEmpty ? reason : meeting.statusNote,
      reminders: recalculatedReminders,
      updatedAt: now,
    );

    var saved = await _repo.saveMeeting(updated);
    await _engine.syncMeetingSchedule(saved);

    if (saved.sendCalendarInvitation && saved.email.trim().isNotEmpty) {
      final organizer =
          _ref.read(currentUserStreamProvider).asData?.value ??
          UserProfile(
            id: _userId,
            userId: _userId,
            name: 'SmartMeet Organizer',
            email: '',
            createdAt: now,
            updatedAt: now,
          );
      final tzName =
          _ref.read(appSettingsProvider).asData?.value.timezone ??
          'Asia/Kolkata';
      final invRes = await _invService.sendOrUpdate(
        meeting: saved,
        organizer: organizer,
        timezoneName: tzName,
        isUpdate: true,
      );
      saved = invRes.meeting;
    }

    if (_repo is LocalSmartMeetRepository) {
      await _repo.saveNotification(
        AppNotification(
          id: 'resched_${saved.id}_${now.millisecondsSinceEpoch}',
          userId: _userId,
          title: 'Rescheduled: ${saved.clientName}',
          body:
              'Moved to ${DateTimeUtils.formatDate(newDate)} at ${DateTimeUtils.formatTimeStringDisplay(newStartTime)}',
          type: AppNotificationType.rescheduledMeeting,
          meetingId: saved.id,
          clientId: saved.clientId,
          scheduledAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    await _repo.addActivityLog(
      ActivityLog(
        id: _uuid.v4(),
        userId: _userId,
        companyId: _orgId,
        actorName: actor?.name ?? '',
        meetingId: saved.id,
        actionTitle: 'Meeting Rescheduled',
        note: reason.isNotEmpty
            ? reason
            : 'Rescheduled to ${DateTimeUtils.formatDate(newDate)} $newStartTime',
        statusKey: MeetingStatus.rescheduled.key,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final placeLabel = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix: 'mtg_resched_head_${saved.id}_${now.millisecondsSinceEpoch}',
      title:
          '${saved.meetingType.label} Rescheduled: ${actor?.name ?? 'Staff'} · $placeLabel',
      body:
          'Moved to ${DateTimeUtils.formatDate(newDate)} at ${DateTimeUtils.formatTimeStringDisplay(newStartTime)}${reason.isNotEmpty ? ' ($reason)' : ''}.',
      type: AppNotificationType.rescheduledMeeting,
      meetingId: saved.id,
      clientId: saved.clientId.isNotEmpty ? saved.clientId : null,
    );

    return saved;
  }

  Future<void> deleteMeeting(Meeting meeting) async {
    await _engine.cancelMeetingSchedule(meeting);
    await _repo.deleteMeeting(_userId, meeting.id);
  }

  Future<Followup> createFollowup({
    required String meetingId,
    required String clientId,
    required String clientName,
    String businessName = '',
    String mobile = '',
    required DateTime date,
    required String time,
    EntryType type = EntryType.followup,
    required String description,
    String relatedTitle = '',
    bool enableReminder = true,
    String assignedToUserId = '',
  }) async {
    final now = DateTime.now();
    final existing = await _repo.getFollowups(_userId);
    final duplicate = existing
        .where(
          (f) =>
              f.meetingId == meetingId &&
              f.status.isActive &&
              DateTimeUtils.isSameDay(f.followupDate, date) &&
              f.followupTime == time,
        )
        .firstOrNull;
    if (duplicate != null) return duplicate;

    final dt = DateTimeUtils.combineDateAndTime(
      date,
      DateTimeUtils.parseTimeString(time),
    );
    final followupActor = _ref.read(currentUserStreamProvider).asData?.value;
    final resolvedAssigneeId = assignedToUserId.isNotEmpty
        ? assignedToUserId
        : _userId;
    final followup = Followup(
      id: 'fup_${_uuid.v4().substring(0, 10)}',
      userId: _userId,
      organizationId: _orgId,
      companyId: _orgId,
      assignedToUserId: resolvedAssigneeId,
      teamId: followupActor?.teamId ?? '',
      meetingId: meetingId,
      clientId: clientId,
      clientName: clientName,
      businessName: businessName,
      mobile: mobile,
      followupDate: date,
      followupTime: time,
      followupType: type,
      description: description,
      reminderDateTime: enableReminder
          ? dt.subtract(const Duration(minutes: 15))
          : null,
      notificationId: enableReminder
          ? (now.millisecondsSinceEpoch % 800000) + 100000
          : null,
      status: FollowupStatus.scheduled,
      relatedMeetingTitle: relatedTitle,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _repo.saveFollowup(followup);
    if (enableReminder) {
      await _engine.syncFollowupSchedule(saved);
    }
    if (meetingId.isNotEmpty) {
      await _repo.addActivityLog(
        ActivityLog(
          id: _uuid.v4(),
          userId: _userId,
          companyId: _orgId,
          actorName: followupActor?.name ?? '',
          meetingId: meetingId,
          actionTitle: 'Follow-up Created',
          note: description,
          statusKey: FollowupStatus.scheduled.key,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    final actor = followupActor;
    final label = businessName.isNotEmpty ? businessName : clientName;
    final isAssignedToOther =
        resolvedAssigneeId.isNotEmpty && resolvedAssigneeId != _userId;
    if (isAssignedToOther && meetingId.isEmpty) {
      await _notifyAssignedStaffLocal(
        assigneeUserId: resolvedAssigneeId,
        notifPrefix: 'assign_fup_${saved.id}_${now.millisecondsSinceEpoch}',
        title: 'New Follow-up Assigned',
        body:
            '${actor?.name ?? 'Admin'} assigned you a follow-up for $label.',
        type: AppNotificationType.teamActivity,
        followupId: saved.id,
        meetingId: null,
        clientId: clientId.isNotEmpty ? clientId : null,
        navigationRoute: '/followups?followupId=${saved.id}',
      );
    } else if (!isAssignedToOther) {
      await _notifySupervisors(
        actor: actor,
        notifPrefix: 'fup_head_${saved.id}',
        title: 'Check Follow-up: ${actor?.name ?? 'Staff'} · $label',
        body: description.trim().isNotEmpty
            ? '${description.trim()} — Scheduled ${DateTimeUtils.formatDate(date)} ${DateTimeUtils.formatTimeStringDisplay(time)}.'
            : 'Follow-up scheduled for ${DateTimeUtils.formatDate(date)} ${DateTimeUtils.formatTimeStringDisplay(time)}.',
        type: AppNotificationType.followupReminder,
        followupId: saved.id,
        meetingId: meetingId.isNotEmpty ? meetingId : null,
        clientId: clientId.isNotEmpty ? clientId : null,
      );
    }
    return saved;
  }

  Future<void> _notifyAssignedStaffLocal({
    required String assigneeUserId,
    required String notifPrefix,
    required String title,
    required String body,
    required AppNotificationType type,
    String? visitId,
    String? meetingId,
    String? followupId,
    String? clientId,
    String navigationRoute = '/notifications',
  }) async {
    if (_userId.isEmpty ||
        assigneeUserId.isEmpty ||
        assigneeUserId == _userId ||
        _repo is! LocalSmartMeetRepository) {
      return;
    }
    final now = DateTime.now();
    try {
      await _repo.saveNotification(
        AppNotification(
          id: '${notifPrefix}_$assigneeUserId',
          userId: assigneeUserId,
          recipientId: assigneeUserId,
          actorId: _userId,
          organizationId: _orgId,
          companyId: _orgId,
          title: title,
          body: body,
          type: type,
          visitId: visitId,
          meetingId: meetingId,
          followupId: followupId,
          clientId: clientId,
          navigationRoute: navigationRoute,
          scheduledAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (_) {}
  }

  Future<void> _notifySupervisors({
    UserProfile? actor,
    required String notifPrefix,
    required String title,
    required String body,
    required AppNotificationType type,
    String? visitId,
    String? meetingId,
    String? followupId,
    String? clientId,
  }) async {
    // Both Firebase mode (standalone Node 22 notification-server) and REST mode
    // (NestJS StaffActivityNotificationService) resolve the assigned active
    // Head -> Company Admin fallback authoritatively on the server.
    if (_userId.isEmpty || _repo is! LocalSmartMeetRepository) return;
    final orgId = _orgId;
    var employees = _ref.read(employeesProvider).asData?.value ?? const [];
    if (employees.isEmpty && orgId.isNotEmpty) {
      try {
        employees = await _repo
            .watchEmployees(orgId)
            .first
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    final teams = _ref.read(teamsProvider).asData?.value ?? const [];

    String? targetHeadId;
    void pickIfValid(String? id) {
      if (targetHeadId != null) return;
      final clean = id?.trim() ?? '';
      if (clean.isEmpty || clean == _userId) return;
      final rec = employees.where((e) => e.userId == clean).firstOrNull;
      if (rec != null && !rec.isActive) return;
      targetHeadId = clean;
    }

    pickIfValid(actor?.managerId);
    if (targetHeadId == null) {
      final selfRecord = employees
          .where((e) => e.userId == _userId)
          .firstOrNull;
      pickIfValid(selfRecord?.managerId);
      final teamId = (actor?.teamId.isNotEmpty == true)
          ? actor!.teamId
          : (selfRecord?.teamId ?? '');
      if (targetHeadId == null && teamId.isNotEmpty) {
        final team = teams.where((t) => t.id == teamId).firstOrNull;
        pickIfValid(team?.managerId);
      }
    }
    if (targetHeadId == null) {
      final fallbackAdmin = employees
          .where((e) => e.userId != _userId && e.isActive && e.role.isAdminOrAbove)
          .firstOrNull;
      targetHeadId = fallbackAdmin?.userId;
    }
    if (targetHeadId == null) return;

    final now = DateTime.now();
    try {
      await _repo.saveNotification(
        AppNotification(
          id: '${notifPrefix}_$targetHeadId',
          userId: targetHeadId!,
          organizationId: orgId,
          companyId: orgId,
          title: title,
          body: body,
          type: type,
          visitId: visitId,
          meetingId: meetingId,
          followupId: followupId,
          clientId: clientId,
          scheduledAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (_) {}
  }

  Future<Followup> completeFollowup(
    Followup followup, {
    String completionNotes = '',
    String outcome = '',
    bool isUnsuccessful = false,
  }) async {
    final now = DateTime.now();
    final updated = followup.copyWith(
      status: FollowupStatus.completed,
      completionNotes: completionNotes.trim().isNotEmpty
          ? completionNotes.trim()
          : followup.completionNotes,
      outcome: outcome.trim().isNotEmpty ? outcome.trim() : followup.outcome,
      isUnsuccessful: isUnsuccessful || followup.isUnsuccessful,
      updatedAt: now,
    );
    final saved = await _repo.saveFollowup(updated);
    if (followup.notificationId != null) {
      await _ref
          .read(notificationServiceProvider)
          .cancelNotification(followup.notificationId!);
    }
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final label = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix: 'fup_done_head_${saved.id}_${now.millisecondsSinceEpoch}',
      title: isUnsuccessful
          ? 'Follow-up Unsuccessful: ${actor?.name ?? 'Staff'} · $label'
          : 'Follow-up Completed: ${actor?.name ?? 'Staff'} · $label',
      body: saved.completionNotes.trim().isNotEmpty
          ? saved.completionNotes.trim()
          : (saved.description.trim().isNotEmpty
                ? saved.description.trim()
                : 'Staff marked this follow-up as completed.'),
      type: AppNotificationType.followupReminder,
      followupId: saved.id,
      meetingId: saved.meetingId.isNotEmpty ? saved.meetingId : null,
      clientId: saved.clientId.isNotEmpty ? saved.clientId : null,
    );
    return saved;
  }

  Future<Followup> cancelFollowup(Followup followup, {String reason = ''}) async {
    final now = DateTime.now();
    final updated = followup.copyWith(
      status: FollowupStatus.cancelled,
      completionNotes: reason.trim().isNotEmpty
          ? reason.trim()
          : followup.completionNotes,
      updatedAt: now,
    );
    final saved = await _repo.saveFollowup(updated);
    if (followup.notificationId != null) {
      await _ref
          .read(notificationServiceProvider)
          .cancelNotification(followup.notificationId!);
    }
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final label = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix: 'fup_cancel_head_${saved.id}_${now.millisecondsSinceEpoch}',
      title: 'Follow-up Cancelled: ${actor?.name ?? 'Staff'} · $label',
      body: reason.trim().isNotEmpty
          ? reason.trim()
          : 'Staff cancelled this follow-up.',
      type: AppNotificationType.followupReminder,
      followupId: saved.id,
      meetingId: saved.meetingId.isNotEmpty ? saved.meetingId : null,
      clientId: saved.clientId.isNotEmpty ? saved.clientId : null,
    );
    return saved;
  }

  Future<Followup> updateFollowupOutcomeOrNotes(
    Followup followup, {
    String? notes,
    String? outcome,
    bool isUnsuccessful = false,
  }) async {
    final now = DateTime.now();
    final updated = followup.copyWith(
      description: notes != null ? notes.trim() : followup.description,
      outcome: outcome != null ? outcome.trim() : followup.outcome,
      completionNotes: outcome != null && outcome.trim().isNotEmpty
          ? outcome.trim()
          : followup.completionNotes,
      isUnsuccessful: isUnsuccessful || followup.isUnsuccessful,
      updatedAt: now,
    );
    return _repo.saveFollowup(updated);
  }

  Future<void> deleteFollowup(Followup followup) async {
    if (followup.notificationId != null) {
      await _ref
          .read(notificationServiceProvider)
          .cancelNotification(followup.notificationId!);
    }
    await _repo.deleteFollowup(
      _userId,
      followup.id,
      companyId: followup.effectiveCompanyId,
    );
  }

  Future<Followup> rescheduleFollowup({
    required Followup followup,
    required DateTime newDate,
    required String newTime,
  }) async {
    final now = DateTime.now();
    final dt = DateTimeUtils.combineDateAndTime(
      newDate,
      DateTimeUtils.parseTimeString(newTime),
    );
    final updated = followup.copyWith(
      followupDate: newDate,
      followupTime: newTime,
      reminderDateTime: dt.subtract(const Duration(minutes: 15)),
      reminderDispatched: false,
      status: FollowupStatus.rescheduled,
      updatedAt: now,
    );
    final saved = await _repo.saveFollowup(updated);
    await _engine.syncFollowupSchedule(saved);
    final actor = _ref.read(currentUserStreamProvider).asData?.value;
    final label = saved.businessName.isNotEmpty
        ? saved.businessName
        : saved.clientName;
    await _notifySupervisors(
      actor: actor,
      notifPrefix:
          'fup_resched_head_${saved.id}_${now.millisecondsSinceEpoch}',
      title: 'Follow-up Rescheduled: ${actor?.name ?? 'Staff'} · $label',
      body:
          'Moved to ${DateTimeUtils.formatDate(newDate)} at ${DateTimeUtils.formatTimeStringDisplay(newTime)}.',
      type: AppNotificationType.followupReminder,
      followupId: saved.id,
      meetingId: saved.meetingId.isNotEmpty ? saved.meetingId : null,
      clientId: saved.clientId.isNotEmpty ? saved.clientId : null,
    );
    return saved;
  }
}
