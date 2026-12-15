import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/rest_api_client.dart';
import '../../core/utils/date_time_utils.dart';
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
import 'rest_auth_repository.dart';
import 'smart_meet_repository.dart';

class RestSmartMeetRepository implements SmartMeetRepository {
  RestSmartMeetRepository(
    this._api,
    this._storage, {
    RestAuthRepository? authRepository,
  }) : _authRepo = authRepository;

  final RestApiClient _api;
  final LocalStorageService _storage;
  final RestAuthRepository? _authRepo;

  final _companyCtrl = StreamController<Company?>.broadcast();
  final _employeesCtrl = StreamController<List<EmployeeRecord>>.broadcast();
  final _teamsCtrl = StreamController<List<TeamRecord>>.broadcast();
  final _empInvitesCtrl =
      StreamController<List<EmployeeInvitation>>.broadcast();
  final _clientsCtrl = StreamController<List<Client>>.broadcast();
  final _meetingsCtrl = StreamController<List<Meeting>>.broadcast();
  final _visitsCtrl = StreamController<List<Visit>>.broadcast();
  final _followupsCtrl = StreamController<List<Followup>>.broadcast();
  final _notificationsCtrl =
      StreamController<List<AppNotification>>.broadcast();
  final _calInvitesCtrl =
      StreamController<List<CalendarInvitation>>.broadcast();
  final _emailLogsCtrl = StreamController<List<EmailLog>>.broadcast();
  final _logsCtrl = StreamController<List<ActivityLog>>.broadcast();
  final _settingsCtrl = StreamController<AppSettings>.broadcast();

  static final _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  bool _isUuid(String? id) => id != null && _uuidRegex.hasMatch(id);

  Stream<T> _polledStream<T>(
    Future<T> Function() fetch,
    Stream<T> updates, {
    Duration interval = const Duration(seconds: 20),
  }) {
    late final StreamController<T> controller;
    Timer? timer;
    StreamSubscription<T>? sub;

    Future<void> load() async {
      try {
        final data = await fetch();
        if (!controller.isClosed) controller.add(data);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    controller = StreamController<T>(
      onListen: () {
        unawaited(load());
        sub = updates.listen((d) {
          if (!controller.isClosed) controller.add(d);
        });
        timer = Timer.periodic(interval, (_) => unawaited(load()));
      },
      onCancel: () async {
        timer?.cancel();
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  List<Map<String, dynamic>> _extractList(dynamic res) {
    if (res is List) {
      return res
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (res is Map && res['items'] is List) {
      return (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  // ---- Company / RBAC ----

  Company _companyFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    return Company(
      id: map['id']?.toString() ?? '',
      companyCode: map['companyCode']?.toString() ?? '',
      name: map['name']?.toString() ?? 'My Company',
      ownerUserId: map['ownerUserId']?.toString() ?? '',
      industry: map['industry']?.toString() ?? '',
      acceptableGpsAccuracyMeters:
          (map['acceptableGpsAccuracyMeters'] as num?)?.toDouble() ??
          AppConstants.defaultAcceptableGpsAccuracyMeters,
      requireCheckoutSelfie: map['requireCheckoutSelfie'] != false,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  EmployeeRecord _employeeFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final role = UserRole.fromKey(map['role']?.toString());
    return EmployeeRecord(
      id: map['id']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      userId: map['id']?.toString() ?? map['userId']?.toString() ?? '',
      name:
          map['fullName']?.toString() ?? map['name']?.toString() ?? 'Employee',
      email: map['email']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      designation: map['jobTitle']?.toString() ?? role.label,
      photoUrl: map['avatarUrl']?.toString() ?? '',
      role: role,
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      isActive: map['isActive'] != false,
      joinedAt: (DateTime.tryParse(map['joinedAt']?.toString() ?? '') ?? now)
          .toLocal(),
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  TeamRecord _teamFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final members =
        (map['members'] as List?)
            ?.whereType<Map>()
            .map((m) => m['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList() ??
        const [];
    return TeamRecord(
      id: map['id']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Team',
      managerId: map['managerId']?.toString() ?? '',
      managerName: map['managerName']?.toString() ?? '',
      memberIds: members,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  EmployeeInvitation _empInviteFromJson(
    Map<String, dynamic> map, {
    String? inviteCode,
    String? companyCode,
    String? temporaryPassword,
  }) {
    final now = DateTime.now();
    return EmployeeInvitation(
      id: map['id']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      companyName: map['companyName']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      designation: map['designation']?.toString() ?? 'Sales Executive',
      role: UserRole.fromKey(map['role']?.toString()),
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      invitedByUserId: map['invitedByUserId']?.toString() ?? '',
      tokenHash: map['tokenHash']?.toString() ?? '',
      plainToken: inviteCode,
      companyCode: companyCode,
      temporaryPassword: temporaryPassword,
      status: map['status']?.toString() ?? 'pending',
      emailDeliveryStatus: map['emailDeliveryStatus']?.toString() ?? 'not_sent',
      acceptedByUserId: map['acceptedByUserId']?.toString(),
      expiresAt:
          (DateTime.tryParse(map['expiresAt']?.toString() ?? '') ??
                  now.add(const Duration(days: 7)))
              .toLocal(),
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  String _roleToBackend(UserRole role) {
    switch (role) {
      case UserRole.superAdmin:
        return 'SUPER_ADMIN';
      case UserRole.admin:
        return 'ADMIN';
      case UserRole.manager:
        return 'MANAGER';
      case UserRole.employee:
        return 'EMPLOYEE';
    }
  }

  // ---- Domain Mappers ----

  Client _clientFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    return Client(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: map['companyId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      assignedToUserId: map['assignedToUserId']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      businessName: map['businessName']?.toString() ?? '',
      mobile: map['mobile']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      contactPerson: map['contactPerson']?.toString() ?? '',
      notes: map['notes']?.toString() ?? '',
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  EntryType _entryTypeFromBackend(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'SHOP_VISIT':
        return EntryType.shopVisit;
      case 'OFFICE_VISIT':
        return EntryType.officeVisit;
      case 'PHONE':
        return EntryType.phoneCall;
      case 'OTHER':
        return EntryType.other;
      case 'IN_PERSON':
      default:
        return EntryType.meeting;
    }
  }

  String _entryTypeToBackend(EntryType t) {
    switch (t) {
      case EntryType.shopVisit:
        return 'SHOP_VISIT';
      case EntryType.officeVisit:
        return 'OFFICE_VISIT';
      case EntryType.phoneCall:
        return 'PHONE';
      case EntryType.other:
        return 'OTHER';
      case EntryType.meeting:
      case EntryType.clientVisit:
      case EntryType.followup:
        return 'IN_PERSON';
    }
  }

  MeetingStatus _meetingStatusFromBackend(String? raw, String? statusNote) {
    switch ((raw ?? '').toUpperCase()) {
      case 'IN_PROGRESS':
        return MeetingStatus.meetingStarted;
      case 'COMPLETED':
        return MeetingStatus.completed;
      case 'CANCELLED':
        return MeetingStatus.cancelled;
      case 'RESCHEDULED':
        return MeetingStatus.rescheduled;
      case 'MISSED':
        return MeetingStatus.notAvailable;
      case 'SCHEDULED':
      default:
        if (statusNote != null && statusNote.startsWith('[status:')) {
          final end = statusNote.indexOf(']');
          if (end > 8) {
            return MeetingStatus.fromKey(statusNote.substring(8, end));
          }
        }
        return MeetingStatus.scheduled;
    }
  }

  String _meetingStatusToBackend(MeetingStatus s) {
    switch (s) {
      case MeetingStatus.meetingStarted:
        return 'IN_PROGRESS';
      case MeetingStatus.completed:
        return 'COMPLETED';
      case MeetingStatus.cancelled:
        return 'CANCELLED';
      case MeetingStatus.rescheduled:
        return 'RESCHEDULED';
      case MeetingStatus.notAvailable:
        return 'MISSED';
      case MeetingStatus.scheduled:
      case MeetingStatus.pending:
      case MeetingStatus.confirmed:
      case MeetingStatus.onTheWay:
      case MeetingStatus.reachedLocation:
      case MeetingStatus.followupRequired:
        return 'SCHEDULED';
    }
  }

  Meeting _meetingFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final clientMap = map['client'] is Map
        ? Map<String, dynamic>.from(map['client'] as Map)
        : null;
    final startLocal =
        (DateTime.tryParse(map['startTime']?.toString() ?? '') ?? now)
            .toLocal();
    final endLocal = map['endTime'] != null
        ? DateTime.tryParse(map['endTime'].toString())?.toLocal()
        : null;
    final rawReminders = (map['reminders'] as List?) ?? const [];
    final reminders = rawReminders.whereType<Map>().map((r) {
      final rm = Map<String, dynamic>.from(r);
      final trig =
          (DateTime.tryParse(rm['remindAt']?.toString() ?? '') ?? startLocal)
              .toLocal();
      return ReminderConfig(
        id: rm['id']?.toString() ?? '',
        notificationId:
            (rm['id']?.toString().hashCode.abs() ?? startLocal.hashCode) %
            800000,
        reminderDateTime: trig,
        triggered: rm['status']?.toString().toUpperCase() == 'SENT',
        cancelled: rm['status']?.toString().toUpperCase() == 'CANCELLED',
      );
    }).toList();

    final statusNote = map['statusNote']?.toString() ?? '';
    return Meeting(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: map['companyId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      assignedToUserId: map['assignedToUserId']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      clientId:
          map['clientId']?.toString() ?? clientMap?['id']?.toString() ?? '',
      clientName:
          clientMap?['name']?.toString() ??
          map['contactPerson']?.toString() ??
          map['title']?.toString() ??
          'Client',
      businessName:
          map['businessName']?.toString() ??
          clientMap?['businessName']?.toString() ??
          '',
      mobile:
          map['mobile']?.toString() ?? clientMap?['mobile']?.toString() ?? '',
      email: map['email']?.toString() ?? clientMap?['email']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      contactPerson: map['contactPerson']?.toString() ?? '',
      meetingType: _entryTypeFromBackend(map['meetingType']?.toString()),
      meetingDate: DateTimeUtils.dateOnly(startLocal),
      startTime: DateFormat('HH:mm').format(startLocal),
      endTime: endLocal != null ? DateFormat('HH:mm').format(endLocal) : '',
      location: map['location']?.toString() ?? '',
      purpose: map['purpose']?.toString() ?? map['title']?.toString() ?? '',
      priority: MeetingPriority.fromKey(
        map['priority']?.toString().toLowerCase(),
      ),
      reminderEnabled: reminders.isNotEmpty,
      reminders: reminders,
      meetingDescription: map['meetingDescription']?.toString() ?? '',
      followupDescription: map['followupDescription']?.toString() ?? '',
      status: _meetingStatusFromBackend(map['status']?.toString(), statusNote),
      statusNote: statusNote,
      sendCalendarInvitation: map['sendCalendarInvitation'] == true,
      calendarEventUid: map['calendarEventUid']?.toString() ?? '',
      calendarSequence: (map['calendarSequence'] as num?)?.toInt() ?? 0,
      invitationStatus: InvitationStatus.fromKey(
        map['invitationStatus']?.toString().toLowerCase(),
      ),
      completedAt: map['completedAt'] != null
          ? DateTime.tryParse(map['completedAt'].toString())?.toLocal()
          : null,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  Visit _visitFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final clientMap = map['client'] is Map
        ? Map<String, dynamic>.from(map['client'] as Map)
        : null;
    final rawStatus = (map['status']?.toString() ?? '').toUpperCase();
    final visitStatus = rawStatus == 'COMPLETED'
        ? VisitStatus.completed
        : (rawStatus == 'CANCELLED'
              ? VisitStatus.cancelled
              : (rawStatus == 'SCHEDULED'
                    ? VisitStatus.scheduled
                    : VisitStatus.checkedIn));
    final checkInAt =
        (DateTime.tryParse(map['checkInAt']?.toString() ?? '') ??
                DateTime.tryParse(map['visitDate']?.toString() ?? '') ??
                now)
            .toLocal();

    return Visit(
      id: map['id']?.toString() ?? '',
      visitId: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: map['companyId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      employeeId:
          map['employeeId']?.toString() ?? map['userId']?.toString() ?? '',
      employeeName: () {
        final direct = map['employeeName']?.toString().trim() ?? '';
        if (direct.isNotEmpty) return direct;
        final u = map['user'] is Map ? map['user'] as Map : null;
        final emp = map['employee'] is Map ? map['employee'] as Map : null;
        return u?['fullName']?.toString() ??
            u?['name']?.toString() ??
            emp?['fullName']?.toString() ??
            emp?['name']?.toString() ??
            '';
      }(),
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName:
          clientMap?['name']?.toString() ??
          map['contactPerson']?.toString() ??
          map['title']?.toString() ??
          'Client',
      businessName:
          map['shopOrOfficeName']?.toString() ??
          clientMap?['businessName']?.toString() ??
          '',
      mobile:
          map['mobile']?.toString() ?? clientMap?['mobile']?.toString() ?? '',
      selfieStoragePath: map['selfieStoragePath']?.toString() ?? '',
      selfieCapturedAt:
          (DateTime.tryParse(map['selfieCapturedAt']?.toString() ?? '') ??
                  checkInAt)
              .toLocal(),
      latitude: (double.tryParse(map['latitude']?.toString() ?? '') ?? 0),
      longitude: (double.tryParse(map['longitude']?.toString() ?? '') ?? 0),
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble() ?? 0,
      locationCapturedAt:
          (DateTime.tryParse(map['locationCapturedAt']?.toString() ?? '') ??
                  checkInAt)
              .toLocal(),
      reverseGeocodedAddress: map['address']?.toString() ?? '',
      checkInTime: checkInAt,
      checkOutTime: map['checkOutAt'] != null
          ? DateTime.tryParse(map['checkOutAt'].toString())?.toLocal()
          : null,
      checkOutSelfieStoragePath: map['checkOutSelfieStoragePath']?.toString(),
      checkOutSelfieCapturedAt: map['checkOutSelfieCapturedAt'] != null
          ? DateTime.tryParse(map['checkOutSelfieCapturedAt'].toString())
                ?.toLocal()
          : null,
      checkOutLatitude: map['checkOutLatitude'] != null
          ? double.tryParse(map['checkOutLatitude'].toString())
          : null,
      checkOutLongitude: map['checkOutLongitude'] != null
          ? double.tryParse(map['checkOutLongitude'].toString())
          : null,
      checkOutAccuracyMeters: (map['checkOutAccuracyMeters'] as num?)
          ?.toDouble(),
      checkOutAddress: map['checkOutAddress']?.toString() ?? '',
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      visitStatus: visitStatus,
      verificationStatus: VisitVerificationStatus.fromKey(
        map['verificationStatus']?.toString().toLowerCase(),
      ),
      verificationLocked: map['verificationLocked'] != false,
      reviewedByUserId: map['reviewedByUserId']?.toString(),
      reviewedByName: map['reviewedByName']?.toString(),
      reviewedAt: map['reviewedAt'] != null
          ? DateTime.tryParse(map['reviewedAt'].toString())?.toLocal()
          : null,
      reviewNote: map['reviewNote']?.toString() ?? '',
      notes: map['notes']?.toString() ?? map['outcome']?.toString() ?? '',
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  Followup _followupFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final clientMap = map['client'] is Map
        ? Map<String, dynamic>.from(map['client'] as Map)
        : null;
    final meetingMap = map['meeting'] is Map
        ? Map<String, dynamic>.from(map['meeting'] as Map)
        : null;
    final dueLocal = (DateTime.tryParse(map['dueAt']?.toString() ?? '') ?? now)
        .toLocal();
    final rawStatus = (map['status']?.toString() ?? '').toUpperCase();
    final status = rawStatus == 'COMPLETED'
        ? FollowupStatus.completed
        : (rawStatus == 'CANCELLED'
              ? FollowupStatus.cancelled
              : (rawStatus == 'IN_PROGRESS'
                    ? FollowupStatus.inProgress
                    : (rawStatus == 'OVERDUE'
                          ? FollowupStatus.overdue
                          : FollowupStatus.scheduled)));
    final completionNotes = map['completionNotes']?.toString() ?? '';

    return Followup(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: map['companyId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      assignedToUserId: map['assignedToUserId']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName:
          clientMap?['name']?.toString() ?? map['title']?.toString() ?? '',
      businessName: clientMap?['businessName']?.toString() ?? '',
      mobile: clientMap?['mobile']?.toString() ?? '',
      followupDate: DateTimeUtils.dateOnly(dueLocal),
      followupTime: DateFormat('HH:mm').format(dueLocal),
      followupType: EntryType.followup,
      description:
          map['description']?.toString() ?? map['title']?.toString() ?? '',
      reminderDateTime: dueLocal.subtract(const Duration(minutes: 15)),
      notificationId: map['id']?.toString().hashCode.abs(),
      status: status,
      relatedMeetingTitle:
          map['title']?.toString() ?? meetingMap?['title']?.toString() ?? '',
      completionNotes: completionNotes,
      isUnsuccessful: completionNotes.startsWith('[UNSUCCESSFUL]'),
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  AppNotification _notificationFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final data = map['data'] is Map
        ? Map<String, dynamic>.from(map['data'] as Map)
        : const <String, dynamic>{};
    final rawType =
        data['eventType']?.toString() ??
        map['type']?.toString().toLowerCase();
    final deepLink = map['deepLink']?.toString() ?? '';
    final normalizedRoute =
        AppNotification.normalizeRoute(data['navigationRoute']?.toString()) ??
        AppNotification.normalizeRoute(map['navigationRoute']?.toString()) ??
        AppNotification.normalizeRoute(deepLink);
    String? entityIdFromRoute(String prefix) {
      if (normalizedRoute == null || !normalizedRoute.startsWith(prefix)) {
        return null;
      }
      final tail = normalizedRoute.substring(prefix.length).split('?').first;
      return tail.isNotEmpty ? tail : null;
    }

    return AppNotification(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: map['companyId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      body: map['body']?.toString() ?? '',
      type: AppNotificationType.fromKey(rawType),
      visitId:
          data['visitId']?.toString() ??
          map['visitId']?.toString() ??
          entityIdFromRoute('/visits/'),
      meetingId:
          data['meetingId']?.toString() ??
          map['meetingId']?.toString() ??
          entityIdFromRoute('/meetings/'),
      followupId:
          data['followupId']?.toString() ??
          data['followUpId']?.toString() ??
          map['followupId']?.toString(),
      clientId:
          data['clientId']?.toString() ??
          map['clientId']?.toString() ??
          entityIdFromRoute('/clients/'),
      navigationRoute: normalizedRoute,
      eventId: data['eventId']?.toString(),
      eventType: data['eventType']?.toString(),
      actorStaffId:
          data['actorId']?.toString() ?? data['staffId']?.toString(),
      actorStaffName: data['staffName']?.toString(),
      recipientId: data['recipientId']?.toString() ?? map['userId']?.toString(),
      actorId: data['actorId']?.toString() ?? data['staffId']?.toString(),
      entityType: data['entityType']?.toString(),
      entityId: data['entityId']?.toString(),
      channelId: data['channelId']?.toString(),
      deliveryStatus:
          data['deliveryStatus']?.toString() ??
          map['deliveryStatus']?.toString(),
      isRead: map['isRead'] == true,
      scheduledAt: (DateTime.tryParse(map['sentAt']?.toString() ?? '') ?? now)
          .toLocal(),
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  ActivityLog _activityLogFromJson(Map<String, dynamic> map) {
    final now = DateTime.now();
    final userMap = map['user'] is Map
        ? Map<String, dynamic>.from(map['user'] as Map)
        : null;
    return ActivityLog(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      actorName:
          map['actorName']?.toString() ??
          userMap?['fullName']?.toString() ??
          '',
      meetingId: map['meetingId']?.toString() ?? '',
      actionTitle: map['title']?.toString() ?? '',
      note: map['description']?.toString() ?? '',
      statusKey: map['action']?.toString().toLowerCase() ?? '',
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  // ---- Repository Implementation ----

  @override
  Stream<UserProfile?> watchUserProfile(String userId) {
    return Stream.fromFuture(
      _api
          .get('/users/me')
          .then((raw) {
            if (raw is Map<String, dynamic>) {
              return RestAuthRepository.profileFromBackendJson(raw);
            }
            return null;
          })
          .catchError((_) => null),
    );
  }

  @override
  Stream<Company?> watchCompany(String companyId) {
    return _polledStream(() async {
      final raw = await _api.get('/companies/me');
      return raw is Map<String, dynamic> ? _companyFromJson(raw) : null;
    }, _companyCtrl.stream, interval: const Duration(minutes: 2));
  }

  @override
  Future<Company> saveCompany(Company company) async {
    final raw = await _api.patch(
      '/companies/me',
      body: {
        'name': company.name.trim(),
        'industry': company.industry.trim(),
        'acceptableGpsAccuracyMeters': company.acceptableGpsAccuracyMeters,
        'requireCheckoutSelfie': company.requireCheckoutSelfie,
      },
    );
    final updated = _companyFromJson(Map<String, dynamic>.from(raw as Map));
    _companyCtrl.add(updated);
    return updated;
  }

  @override
  Stream<List<EmployeeRecord>> watchEmployees(
    String companyId, {
    UserProfile? actor,
  }) {
    return _polledStream(() async {
      final res = await _api.get('/companies/employees');
      return _extractList(res).map(_employeeFromJson).toList();
    }, _employeesCtrl.stream, interval: const Duration(minutes: 1));
  }

  @override
  Future<EmployeeProvisionResult> createEmployeeAccount({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String password = '',
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    final res = await _api.post(
      '/companies/employees',
      body: {
        'fullName': name.trim(),
        'email': email.trim().toLowerCase(),
        if (password.trim().length >= 6) 'password': password.trim(),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        'designation': designation.trim().isNotEmpty
            ? designation.trim()
            : role.label,
        'role': _roleToBackend(role),
        if (_isUuid(teamId)) 'teamId': teamId,
        if (_isUuid(managerId)) 'managerId': managerId,
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final emp = _employeeFromJson(
      Map<String, dynamic>.from(map['employee'] as Map),
    );
    final emailDel = map['emailDelivery'] is Map
        ? Map<String, dynamic>.from(map['emailDelivery'] as Map)
        : const <String, dynamic>{};
    final emailSent = emailDel['sent'] == true;
    final msg = emailSent
        ? 'Credentials & Company Code emailed to ${emp.email}.'
        : (emailDel['errorMessage']?.toString() ??
              'Email not sent (Resend not configured); share credentials manually.');
    unawaited(_refreshEmployees());
    return EmployeeProvisionResult(
      employee: emp,
      temporaryPassword: map['temporaryPassword']?.toString() ?? '',
      companyCode: map['companyCode']?.toString() ?? company.companyCode,
      emailSent: emailSent,
      emailStatusMessage: msg,
    );
  }

  @override
  Future<EmployeeRecord> saveEmployee(EmployeeRecord employee) async {
    final res = await _api.patch(
      '/companies/employees/${employee.userId}',
      body: {
        'role': _roleToBackend(employee.role),
        'designation': employee.designation,
        'teamId': employee.teamId,
        'managerId': employee.managerId,
        'isActive': employee.isActive,
      },
    );
    final updated = _employeeFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshEmployees());
    return updated;
  }

  Future<void> _refreshEmployees() async {
    try {
      final res = await _api.get('/companies/employees');
      _employeesCtrl.add(_extractList(res).map(_employeeFromJson).toList());
    } catch (_) {}
  }

  @override
  Stream<List<TeamRecord>> watchTeams(String companyId) {
    return _polledStream(() async {
      final res = await _api.get('/companies/teams');
      return _extractList(res).map(_teamFromJson).toList();
    }, _teamsCtrl.stream, interval: const Duration(minutes: 2));
  }

  @override
  Future<TeamRecord> saveTeam(TeamRecord team) async {
    final body = {
      'name': team.name.trim(),
      if (team.managerId.isNotEmpty) 'managerId': team.managerId,
      if (team.managerName.isNotEmpty) 'managerName': team.managerName,
      if (team.memberIds.isNotEmpty) 'memberIds': team.memberIds,
    };
    final res = _isUuid(team.id)
        ? await _api.patch('/companies/teams/${team.id}', body: body)
        : await _api.post('/companies/teams', body: body);
    final updated = _teamFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshTeams());
    unawaited(_refreshEmployees());
    return updated;
  }

  @override
  Future<void> deleteTeam(String companyId, String teamId) async {
    await _api.delete('/companies/teams/$teamId');
    unawaited(_refreshTeams());
    unawaited(_refreshEmployees());
  }

  Future<void> _refreshTeams() async {
    try {
      final res = await _api.get('/companies/teams');
      _teamsCtrl.add(_extractList(res).map(_teamFromJson).toList());
    } catch (_) {}
  }

  @override
  Stream<List<EmployeeInvitation>> watchEmployeeInvitations(String companyId) {
    return _polledStream(() async {
      final res = await _api.get('/companies/invitations');
      return _extractList(res).map((m) => _empInviteFromJson(m)).toList();
    }, _empInvitesCtrl.stream, interval: const Duration(minutes: 1));
  }

  @override
  Future<EmployeeInvitation> createEmployeeInvitation({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    final res = await _api.post(
      '/companies/invitations',
      body: {
        'email': email.trim().toLowerCase(),
        'name': name.trim(),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        'designation': designation.trim().isNotEmpty
            ? designation.trim()
            : role.label,
        'role': _roleToBackend(role),
        if (_isUuid(teamId)) 'teamId': teamId,
        if (_isUuid(managerId)) 'managerId': managerId,
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final invMap = Map<String, dynamic>.from(map['invitation'] as Map);
    final inv = _empInviteFromJson(
      invMap,
      inviteCode: map['inviteCode']?.toString(),
      companyCode: map['companyCode']?.toString(),
      temporaryPassword: map['temporaryPassword']?.toString(),
    );
    unawaited(_refreshEmployees());
    unawaited(_refreshInvites());
    return inv;
  }

  Future<void> _refreshInvites() async {
    try {
      final res = await _api.get('/companies/invitations');
      _empInvitesCtrl.add(
        _extractList(res).map((m) => _empInviteFromJson(m)).toList(),
      );
    } catch (_) {}
  }

  @override
  Future<UserProfile> acceptEmployeeInvitation({
    required UserProfile user,
    required String inviteToken,
  }) async {
    final res = await _api.post(
      '/companies/invitations/accept',
      body: {'inviteToken': inviteToken.trim()},
    );
    final data = Map<String, dynamic>.from(res as Map);
    if (data['accessToken'] != null && data['refreshToken'] != null) {
      await _api.saveTokens(
        access: data['accessToken'].toString(),
        refresh: data['refreshToken'].toString(),
      );
    }
    final profile = RestAuthRepository.profileFromBackendJson(
      Map<String, dynamic>.from(data['user'] as Map),
    );
    await _authRepo?.publishUpdatedProfile(profile);
    return profile;
  }

  @override
  Stream<Organization?> watchOrganization(String organizationId) {
    return watchCompany(organizationId).map(
      (c) => c == null
          ? null
          : Organization(
              id: c.id,
              name: c.name,
              ownerUserId: c.ownerUserId,
              createdAt: c.createdAt,
              updatedAt: c.updatedAt,
            ),
    );
  }

  @override
  Stream<List<TeamMember>> watchTeamMembers(String organizationId) {
    return watchEmployees(organizationId).map(
      (list) => list
          .map(
            (e) => TeamMember(
              id: e.id,
              organizationId: e.companyId,
              userId: e.userId,
              name: e.name,
              email: e.email,
              photoUrl: e.photoUrl,
              role: e.role.toOrgRole(),
              createdAt: e.createdAt,
              updatedAt: e.updatedAt,
            ),
          )
          .toList(),
    );
  }

  @override
  Future<void> saveTeamMember(TeamMember member) async {}

  // ---- Clients ----

  @override
  Stream<List<Client>> watchClients(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) => _polledStream(
    () => getClients(userId, companyId: companyId),
    _clientsCtrl.stream,
  );

  @override
  Future<List<Client>> getClients(String userId, {String? companyId}) async {
    final res = await _api.get('/clients', query: {'limit': '100'});
    return _extractList(res).map(_clientFromJson).toList();
  }

  @override
  Future<Client> saveClient(Client client) async {
    final body = {
      'name': client.name.trim(),
      if (client.businessName.trim().isNotEmpty)
        'businessName': client.businessName.trim(),
      if (client.mobile.trim().isNotEmpty) 'mobile': client.mobile.trim(),
      if (client.email.trim().isNotEmpty) 'email': client.email.trim(),
      if (client.address.trim().isNotEmpty) 'address': client.address.trim(),
      if (client.city.trim().isNotEmpty) 'city': client.city.trim(),
      if (client.contactPerson.trim().isNotEmpty)
        'contactPerson': client.contactPerson.trim(),
      if (client.notes.trim().isNotEmpty) 'notes': client.notes.trim(),
    };
    final res = _isUuid(client.id)
        ? await _api.patch('/clients/${client.id}', body: body)
        : await _api.post('/clients', body: body);
    final saved = _clientFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshClients());
    return saved;
  }

  @override
  Future<void> deleteClient(
    String userId,
    String clientId, {
    String? companyId,
  }) async {
    await _api.delete('/clients/$clientId');
    unawaited(_refreshClients());
  }

  @override
  Future<void> mergeClients({
    required String userId,
    String? companyId,
    required Client primaryClient,
    required Client duplicateClient,
  }) async {
    await saveClient(primaryClient);
    await deleteClient(userId, duplicateClient.id, companyId: companyId);
  }

  Future<void> _refreshClients() async {
    try {
      _clientsCtrl.add(await getClients(''));
    } catch (_) {}
  }

  // ---- Meetings ----

  @override
  Stream<List<Meeting>> watchMeetings(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) => _polledStream(
    () => getMeetings(userId, companyId: companyId),
    _meetingsCtrl.stream,
  );

  @override
  Future<List<Meeting>> getMeetings(String userId, {String? companyId}) async {
    final res = await _api.get('/meetings', query: {'limit': '100'});
    return _extractList(res).map(_meetingFromJson).toList();
  }

  @override
  Future<List<Meeting>> fetchMeetingsPage(
    String userId, {
    String? companyId,
    int limit = 15,
    DateTime? startAfterMeetingDate,
  }) async {
    final res = await _api.get('/meetings', query: {'limit': '$limit'});
    return _extractList(res).map(_meetingFromJson).toList();
  }

  @override
  Future<Meeting> saveMeeting(Meeting meeting) async {
    final startDt = meeting.startDateTime;
    final endDt = meeting.endTime.isNotEmpty
        ? DateTimeUtils.combineDateAndTime(
            meeting.meetingDate,
            DateTimeUtils.parseTimeString(meeting.endTime),
          )
        : null;
    final reminderOffsets = meeting.reminders
        .where((r) => !r.cancelled)
        .map(
          (r) => startDt
              .difference(r.effectiveTriggerTime)
              .inMinutes
              .clamp(0, 43200),
        )
        .toSet()
        .toList();

    final body = {
      if (_isUuid(meeting.clientId)) 'clientId': meeting.clientId,
      'title': meeting.purpose.trim().isNotEmpty
          ? meeting.purpose.trim()
          : '${meeting.meetingType.label} with ${meeting.clientName}',
      if (meeting.businessName.trim().isNotEmpty)
        'businessName': meeting.businessName.trim(),
      if (meeting.mobile.trim().isNotEmpty) 'mobile': meeting.mobile.trim(),
      if (meeting.email.trim().isNotEmpty) 'email': meeting.email.trim(),
      if (meeting.address.trim().isNotEmpty) 'address': meeting.address.trim(),
      if (meeting.city.trim().isNotEmpty) 'city': meeting.city.trim(),
      if (meeting.contactPerson.trim().isNotEmpty)
        'contactPerson': meeting.contactPerson.trim(),
      'meetingType': _entryTypeToBackend(meeting.meetingType),
      'meetingDate': DateFormat('yyyy-MM-dd').format(meeting.meetingDate),
      'startTime': startDt.toUtc().toIso8601String(),
      if (endDt != null) 'endTime': endDt.toUtc().toIso8601String(),
      if (meeting.location.trim().isNotEmpty)
        'location': meeting.location.trim(),
      if (meeting.purpose.trim().isNotEmpty) 'purpose': meeting.purpose.trim(),
      'priority': meeting.priority.name.toUpperCase(),
      if (meeting.meetingDescription.trim().isNotEmpty)
        'meetingDescription': meeting.meetingDescription.trim(),
      if (meeting.followupDescription.trim().isNotEmpty)
        'followupDescription': meeting.followupDescription.trim(),
      'sendCalendarInvitation': meeting.sendCalendarInvitation,
      'status': _meetingStatusToBackend(meeting.status),
      'statusNote': meeting.statusNote,
      if (_isUuid(meeting.assignedToUserId))
        'assignedToUserId': meeting.assignedToUserId,
      if (reminderOffsets.isNotEmpty) 'reminderOffsets': reminderOffsets,
    };

    final res = _isUuid(meeting.id)
        ? await _api.patch('/meetings/${meeting.id}', body: body)
        : await _api.post('/meetings', body: body);
    final saved = _meetingFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshMeetings());
    return saved;
  }

  @override
  Future<void> deleteMeeting(
    String userId,
    String meetingId, {
    String? companyId,
  }) async {
    await _api.delete('/meetings/$meetingId');
    unawaited(_refreshMeetings());
  }

  Future<void> _refreshMeetings() async {
    try {
      _meetingsCtrl.add(await getMeetings(''));
    } catch (_) {}
  }

  // ---- Visits ----

  @override
  Stream<List<Visit>> watchVisits(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) => _polledStream(
    () => getVisits(userId, companyId: companyId),
    _visitsCtrl.stream,
  );

  @override
  Future<List<Visit>> getVisits(String userId, {String? companyId}) async {
    final res = await _api.get('/visits', query: {'limit': '100'});
    return _extractList(res).map(_visitFromJson).toList();
  }

  String _verificationToBackend(VisitVerificationStatus status) {
    switch (status) {
      case VisitVerificationStatus.unverified:
        return 'UNVERIFIED';
      case VisitVerificationStatus.pendingReview:
        return 'PENDING_REVIEW';
      case VisitVerificationStatus.pendingUpload:
        return 'PENDING_UPLOAD';
      case VisitVerificationStatus.verified:
        return 'VERIFIED';
      case VisitVerificationStatus.approved:
        return 'APPROVED';
      case VisitVerificationStatus.rejected:
        return 'REJECTED';
      case VisitVerificationStatus.poorAccuracy:
        return 'POOR_ACCURACY';
      case VisitVerificationStatus.locationPermissionDenied:
        return 'LOCATION_PERMISSION_DENIED';
      case VisitVerificationStatus.selfieMissing:
        return 'SELFIE_MISSING';
      case VisitVerificationStatus.failed:
        return 'FAILED';
    }
  }

  @override
  Future<Visit> saveVisit(Visit visit) async {
    dynamic res;
    if (_isUuid(visit.id)) {
      if (visit.visitStatus == VisitStatus.completed &&
          visit.checkOutTime != null) {
        res = await _api.post(
          '/visits/${visit.id}/check-out',
          body: {
            if (visit.checkOutLatitude != null)
              'latitude': visit.checkOutLatitude,
            if (visit.checkOutLongitude != null)
              'longitude': visit.checkOutLongitude,
            if (visit.checkOutAccuracyMeters != null)
              'accuracyMeters': visit.checkOutAccuracyMeters,
            if (visit.checkOutAddress.isNotEmpty)
              'address': visit.checkOutAddress,
            if (visit.checkOutSelfieStoragePath != null &&
                visit.checkOutSelfieStoragePath!.isNotEmpty)
              'selfieStoragePath': visit.checkOutSelfieStoragePath,
            if (visit.checkOutSelfieCapturedAt != null)
              'selfieCapturedAt': visit.checkOutSelfieCapturedAt!
                  .toUtc()
                  .toIso8601String(),
            'verificationStatus': _verificationToBackend(
              visit.verificationStatus,
            ),
          if (visit.notes.isNotEmpty) 'outcome': visit.notes,
          if (visit.notes.isNotEmpty) 'notes': visit.notes,
        },
        );
      } else if (visit.visitStatus == VisitStatus.checkedIn &&
          visit.checkOutTime == null &&
          visit.selfieStoragePath.isNotEmpty) {
        res = await _api.post(
          '/visits/${visit.id}/check-in',
          body: {
            'latitude': visit.latitude,
            'longitude': visit.longitude,
            'accuracyMeters': visit.accuracyMeters,
            if (visit.reverseGeocodedAddress.isNotEmpty)
              'address': visit.reverseGeocodedAddress,
            'selfieStoragePath': visit.selfieStoragePath,
            'selfieCapturedAt': visit.selfieCapturedAt.toUtc().toIso8601String(),
            'verificationStatus': _verificationToBackend(
              visit.verificationStatus,
            ),
            if (visit.notes.isNotEmpty) 'notes': visit.notes,
          },
        );
      } else {
        res = await _api.patch(
          '/visits/${visit.id}',
          body: {
            if (visit.notes.isNotEmpty) 'notes': visit.notes,
            if (_isUuid(visit.employeeId) && visit.employeeId != visit.userId)
              'assignedToUserId': visit.employeeId,
          },
        );
      }
    } else {
      final isScheduledAssignment = visit.visitStatus == VisitStatus.scheduled;
      final assigneeId = visit.effectiveEmployeeId;
      res = await _api.post(
        '/visits',
        body: {
          if (_isUuid(visit.clientId)) 'clientId': visit.clientId,
          if (_isUuid(visit.meetingId)) 'meetingId': visit.meetingId,
          if (_isUuid(assigneeId) && assigneeId != visit.userId)
            'assignedToUserId': assigneeId,
          'visitType': 'SHOP',
          'title': 'Visit: ${visit.clientName}',
          'shopOrOfficeName': visit.businessName.isNotEmpty
              ? visit.businessName
              : visit.clientName,
          'contactPerson': visit.clientName,
          if (visit.mobile.isNotEmpty) 'mobile': visit.mobile,
          if (visit.reverseGeocodedAddress.isNotEmpty)
            'address': visit.reverseGeocodedAddress,
          if (!isScheduledAssignment) 'latitude': visit.latitude,
          if (!isScheduledAssignment) 'longitude': visit.longitude,
          if (!isScheduledAssignment) 'accuracyMeters': visit.accuracyMeters,
          if (!isScheduledAssignment && visit.selfieStoragePath.isNotEmpty)
            'selfieStoragePath': visit.selfieStoragePath,
          if (!isScheduledAssignment && visit.selfieStoragePath.isNotEmpty)
            'selfieCapturedAt': visit.selfieCapturedAt.toUtc().toIso8601String(),
          'visitDate': DateFormat('yyyy-MM-dd').format(visit.checkInTime),
          if (isScheduledAssignment)
            'scheduledAt': visit.checkInTime.toUtc().toIso8601String(),
          'status': isScheduledAssignment ? 'SCHEDULED' : 'CHECKED_IN',
          'verificationStatus': _verificationToBackend(
            visit.verificationStatus,
          ),
          if (visit.notes.isNotEmpty) 'notes': visit.notes,
        },
      );
    }

    final saved = _visitFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshVisits());
    return saved;
  }

  @override
  Future<Visit> reviewVisit({
    required Visit visit,
    required UserProfile reviewer,
    required VisitVerificationStatus status,
    String note = '',
  }) async {
    final res = await _api.post(
      '/visits/${visit.id}/review',
      body: {
        'verificationStatus': _verificationToBackend(status),
        if (note.trim().isNotEmpty) 'reviewNote': note.trim(),
      },
    );
    final updated = _visitFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshVisits());
    return updated;
  }

  Future<void> _refreshVisits() async {
    try {
      _visitsCtrl.add(await getVisits(''));
    } catch (_) {}
  }

  // ---- Follow-ups ----

  @override
  Stream<List<Followup>> watchFollowups(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) => _polledStream(
    () => getFollowups(userId, companyId: companyId),
    _followupsCtrl.stream,
  );

  @override
  Future<List<Followup>> getFollowups(
    String userId, {
    String? companyId,
  }) async {
    final res = await _api.get('/followups', query: {'limit': '100'});
    return _extractList(res).map(_followupFromJson).toList();
  }

  @override
  Future<Followup> saveFollowup(Followup followup) async {
    if (_isUuid(followup.id) && followup.status == FollowupStatus.completed) {
      final res = await _api.post(
        '/followups/${followup.id}/complete',
        body: {
          if (followup.completionNotes.trim().isNotEmpty)
            'completionNotes': followup.completionNotes.trim()
          else if (followup.description.trim().isNotEmpty)
            'completionNotes': followup.description.trim(),
          if (followup.outcome.trim().isNotEmpty)
            'outcome': followup.outcome.trim(),
          if (followup.isUnsuccessful) 'isUnsuccessful': true,
        },
      );
      final saved = _followupFromJson(Map<String, dynamic>.from(res as Map));
      unawaited(_refreshFollowups());
      return saved;
    }

    final dueAt = followup.scheduledDateTime;
    final resolvedTitle = followup.relatedMeetingTitle.trim().isNotEmpty
        ? followup.relatedMeetingTitle.trim()
        : 'Follow-up: ${followup.clientName}';
    final mappedStatus = followup.status == FollowupStatus.completed
        ? 'COMPLETED'
        : followup.status == FollowupStatus.cancelled
            ? 'CANCELLED'
            : followup.status == FollowupStatus.inProgress
                ? 'IN_PROGRESS'
                : followup.status == FollowupStatus.overdue
                    ? 'OVERDUE'
                    : 'PENDING';
    final body = {
      if (_isUuid(followup.clientId)) 'clientId': followup.clientId,
      if (_isUuid(followup.meetingId)) 'meetingId': followup.meetingId,
      if (_isUuid(followup.assignedToUserId))
        'assignedToUserId': followup.assignedToUserId,
      'title': resolvedTitle,
      if (followup.description.trim().isNotEmpty)
        'description': followup.description.trim(),
      if (followup.completionNotes.trim().isNotEmpty)
        'completionNotes': followup.completionNotes.trim(),
      if (followup.outcome.trim().isNotEmpty)
        'outcome': followup.outcome.trim(),
      if (followup.isUnsuccessful) 'isUnsuccessful': true,
      'dueAt': dueAt.toUtc().toIso8601String(),
      'status': mappedStatus,
    };
    final res = _isUuid(followup.id)
        ? await _api.patch('/followups/${followup.id}', body: body)
        : await _api.post('/followups', body: body);
    final saved = _followupFromJson(Map<String, dynamic>.from(res as Map));
    unawaited(_refreshFollowups());
    return saved;
  }

  @override
  Future<void> deleteFollowup(
    String userId,
    String followupId, {
    String? companyId,
  }) async {
    await _api.delete('/followups/$followupId');
    unawaited(_refreshFollowups());
  }

  Future<void> _refreshFollowups() async {
    try {
      _followupsCtrl.add(await getFollowups(''));
    } catch (_) {}
  }

  // ---- Notifications & Announcements ----

  String _localAlertsKey(String userId) => 'smartmeet_local_alerts_$userId';

  List<AppNotification> _readLocalAlerts(String userId) {
    if (userId.isEmpty) return const [];
    return _storage
        .readMapList(_localAlertsKey(userId))
        .map(AppNotification.fromMap)
        .where((n) => n.userId == userId)
        .toList();
  }

  Future<void> _writeLocalAlerts(
    String userId,
    List<AppNotification> list,
  ) async {
    if (userId.isEmpty) return;
    await _storage.writeMapList(
      _localAlertsKey(userId),
      list.take(50).map((n) => n.toMap()).toList(),
    );
  }

  List<AppNotification> _mergeNotifications(
    String userId,
    List<AppNotification> remote,
  ) {
    final merged = <String, AppNotification>{
      for (final n in remote) n.id: n,
    };
    for (final local in _readLocalAlerts(userId)) {
      merged.putIfAbsent(local.id, () => local);
    }
    final items = merged.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  @override
  Stream<List<AppNotification>> watchNotifications(
    String userId, {
    String? companyId,
  }) {
    return _polledStream(() async {
      final res = await _api.get('/notifications', query: {'limit': '100'});
      final remote = _extractList(res).map(_notificationFromJson).toList();
      return _mergeNotifications(userId, remote);
    }, _notificationsCtrl.stream);
  }

  @override
  Future<AppNotification> saveNotification(AppNotification notification) async {
    if (notification.id.startsWith('local_alert_')) {
      final existing = _readLocalAlerts(notification.userId)
          .where((n) => n.id != notification.id)
          .toList();
      final next = [notification, ...existing];
      await _writeLocalAlerts(notification.userId, next);
      await _refreshNotifications(userId: notification.userId);
      return notification;
    }

    try {
      await _api.post(
        '/notifications',
        body: {
          'userId': notification.userId,
          'title': notification.title,
          'body': notification.body,
          'type': notification.type.key.toUpperCase(),
          'data': {
            'type': notification.type.key,
            if (notification.visitId != null && notification.visitId!.isNotEmpty)
              'visitId': notification.visitId,
            if (notification.meetingId != null &&
                notification.meetingId!.isNotEmpty)
              'meetingId': notification.meetingId,
            if (notification.followupId != null &&
                notification.followupId!.isNotEmpty)
              'followupId': notification.followupId,
            if (notification.clientId != null &&
                notification.clientId!.isNotEmpty)
              'clientId': notification.clientId,
          },
        },
      );
      unawaited(_refreshNotifications(userId: notification.userId));
    } catch (e) {
      debugPrint('REST saveNotification skipped/failed: $e');
    }
    return notification;
  }

  @override
  Future<void> markNotificationRead(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    if (notificationId.startsWith('local_alert_')) {
      final next = _readLocalAlerts(userId)
          .map(
            (n) => n.id == notificationId
                ? n.copyWith(isRead: true, updatedAt: DateTime.now())
                : n,
          )
          .toList();
      await _writeLocalAlerts(userId, next);
      await _refreshNotifications(userId: userId);
      return;
    }
    await _api.patch('/notifications/$notificationId/read');
    unawaited(_refreshNotifications(userId: userId));
  }

  @override
  Future<void> markAllNotificationsRead(
    String userId, {
    String? companyId,
  }) async {
    final local = _readLocalAlerts(userId);
    if (local.isNotEmpty) {
      await _writeLocalAlerts(
        userId,
        local
            .map((n) => n.copyWith(isRead: true, updatedAt: DateTime.now()))
            .toList(),
      );
    }
    try {
      await _api.post('/notifications/read-all');
    } catch (_) {}
    unawaited(_refreshNotifications(userId: userId));
  }

  @override
  Future<void> deleteNotification(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    if (notificationId.startsWith('local_alert_')) {
      final next = _readLocalAlerts(userId)
          .where((n) => n.id != notificationId)
          .toList();
      await _writeLocalAlerts(userId, next);
      await _refreshNotifications(userId: userId);
      return;
    }
    await _api.delete('/notifications/$notificationId');
    unawaited(_refreshNotifications(userId: userId));
  }

  @override
  Future<void> refreshNotifications() => _refreshNotifications();

  Future<void> _refreshNotifications({String userId = ''}) async {
    try {
      final res = await _api.get('/notifications', query: {'limit': '100'});
      final remote = _extractList(res).map(_notificationFromJson).toList();
      _notificationsCtrl.add(
        userId.isNotEmpty ? _mergeNotifications(userId, remote) : remote,
      );
    } catch (_) {
      if (userId.isNotEmpty) {
        final local = _readLocalAlerts(userId);
        if (local.isNotEmpty) _notificationsCtrl.add(local);
      }
    }
  }

  @override
  Future<int> sendAdminAnnouncement({
    required UserProfile actor,
    required String title,
    required String body,
    List<String>? targetUserIds,
  }) async {
    final res = await _api.post(
      '/companies/announcements',
      body: {
        'title': title.trim(),
        'body': body.trim(),
        if (targetUserIds != null && targetUserIds.isNotEmpty)
          'targetUserIds': targetUserIds,
      },
    );
    unawaited(_refreshNotifications());
    if (res is Map) {
      return (res['recipientCount'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  // ---- Calendar Invitations & Email Logs ----

  @override
  Stream<List<CalendarInvitation>> watchCalendarInvitations(String userId) {
    return _polledStream(() async {
      final res = await _api.get('/calendar/invitations');
      return _extractList(res).map((m) {
        final now = DateTime.now();
        return CalendarInvitation(
          id: m['id']?.toString() ?? '',
          userId: m['userId']?.toString() ?? '',
          meetingId: m['meetingId']?.toString() ?? '',
          clientId: m['clientId']?.toString() ?? '',
          recipientEmail: m['recipientEmail']?.toString() ?? '',
          recipientName:
              m['recipientName']?.toString() ??
              m['recipientEmail']?.toString() ??
              'Client',
          calendarEventUid: m['eventUid']?.toString() ?? '',
          sequence: (m['sequence'] as num?)?.toInt() ?? 0,
          method: m['method']?.toString() ?? 'REQUEST',
          status: InvitationStatus.fromKey(
            m['status']?.toString().toLowerCase(),
          ),
          providerMessageId: m['providerId']?.toString(),
          errorMessage: m['lastError']?.toString(),
          icsContent: '',
          createdAt:
              (DateTime.tryParse(m['createdAt']?.toString() ?? '') ?? now)
                  .toLocal(),
          updatedAt:
              (DateTime.tryParse(m['updatedAt']?.toString() ?? '') ?? now)
                  .toLocal(),
        );
      }).toList();
    }, _calInvitesCtrl.stream, interval: const Duration(minutes: 2));
  }

  @override
  Future<CalendarInvitation> saveCalendarInvitation(
    CalendarInvitation invitation,
  ) async {
    return invitation;
  }

  @override
  Stream<List<EmailLog>> watchEmailLogs(String userId) {
    return _polledStream(() async {
      final res = await _api.get('/calendar/email-logs');
      return _extractList(res).map((m) {
        final now = DateTime.now();
        return EmailLog(
          id: m['id']?.toString() ?? '',
          userId: m['userId']?.toString() ?? '',
          meetingId: m['meetingId']?.toString() ?? '',
          invitationId: m['invitationId']?.toString() ?? '',
          recipientEmail: m['recipientEmail']?.toString() ?? '',
          subject: m['subject']?.toString() ?? '',
          provider: m['provider']?.toString() ?? 'resend',
          idempotencyKey:
              m['idempotencyKey']?.toString() ?? m['id']?.toString() ?? '',
          status: InvitationStatus.fromKey(m['status']?.toString()),
          providerMessageId: m['providerEmailId']?.toString(),
          errorMessage: m['errorMessage']?.toString(),
          attemptNumber: ((m['retryCount'] as num?)?.toInt() ?? 0) + 1,
          createdAt:
              (DateTime.tryParse(m['createdAt']?.toString() ?? '') ?? now)
                  .toLocal(),
          updatedAt:
              (DateTime.tryParse(m['createdAt']?.toString() ?? '') ?? now)
                  .toLocal(),
        );
      }).toList();
    }, _emailLogsCtrl.stream, interval: const Duration(minutes: 2));
  }

  @override
  Future<EmailLog> saveEmailLog(EmailLog log) async => log;

  // ---- Activity Logs & Settings ----

  @override
  Stream<List<ActivityLog>> watchActivityLogs(
    String userId, {
    String? companyId,
    String? meetingId,
  }) {
    return _polledStream(() async {
      final res = await _api.get('/companies/activity-logs');
      var list = _extractList(res).map(_activityLogFromJson).toList();
      if (meetingId != null && meetingId.isNotEmpty) {
        list = list.where((l) => l.meetingId == meetingId).toList();
      }
      return list;
    }, _logsCtrl.stream, interval: const Duration(minutes: 1));
  }

  @override
  Future<void> addActivityLog(ActivityLog log) async {}

  @override
  Stream<AppSettings> watchSettings(String userId) {
    return _polledStream(
      () => getSettings(userId),
      _settingsCtrl.stream,
      interval: const Duration(minutes: 2),
    );
  }

  @override
  Future<AppSettings> getSettings(String userId) async {
    final res = await _api.get('/settings');
    final map = Map<String, dynamic>.from(res as Map);
    final now = DateTime.now();
    return AppSettings(
      id: map['id']?.toString() ?? userId,
      userId: userId,
      darkMode:
          _storage.readMap('smartmeet_theme_$userId')?['darkMode'] as bool? ??
          (map['darkMode'] == true),
      timezone: map['timezone']?.toString() ?? 'Asia/Kolkata',
      dateFormat: map['dateFormat']?.toString() ?? 'dd MMM yyyy',
      use24HourTime: map['timeFormat']?.toString().contains('HH') == true,
      pushRemindersEnabled: map['enablePushNotifications'] != false,
      inAppRemindersEnabled: map['enableMeetingReminders'] != false,
      defaultReminderMinutesBefore:
          (map['defaultReminderMinutes'] as List?)?.isNotEmpty == true
          ? (map['defaultReminderMinutes'] as List).first as int
          : 15,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _storage.writeMap('smartmeet_theme_${settings.userId}', {
      'darkMode': settings.darkMode,
    });
    _settingsCtrl.add(settings);
    try {
      await _api.patch(
        '/settings',
        body: {
          'timezone': settings.timezone,
          'dateFormat': settings.dateFormat,
          'timeFormat': settings.use24HourTime ? 'HH:mm' : 'hh:mm a',
          'enablePushNotifications': settings.pushRemindersEnabled,
          'enableMeetingReminders': settings.inAppRemindersEnabled,
          'defaultReminderMinutes': [settings.defaultReminderMinutesBefore],
        },
      );
    } catch (_) {
      // Local theme and settings state remain responsive even if backend sync fails.
    }
  }

  // ---- Attachments & Visit Selfies ----

  @override
  Future<String?> uploadAttachmentBytes({
    required String userId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final res = await _api.uploadMultipart(
      '/attachments/upload',
      fileField: 'file',
      bytes: bytes,
      fileName: fileName,
      fields: {
        'entityType': _isUuid(meetingId) ? 'MEETING' : 'USER',
        if (_isUuid(meetingId)) 'meetingId': meetingId,
      },
    );
    final id = res['id']?.toString();
    return id != null ? 'attachments/$id/download' : null;
  }

  @override
  Future<String> uploadVisitSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.35);
    final res = await _api.uploadMultipart(
      '/attachments/upload',
      fileField: 'file',
      bytes: bytes,
      fileName: 'checkin_$visitId.jpg',
      mimeType: 'image/jpeg',
      fields: {'entityType': 'USER'},
    );
    onProgress?.call(1.0);
    final id = res['id']?.toString() ?? '';
    return 'attachments/$id/download';
  }

  @override
  Future<String> uploadVisitCheckOutSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.35);
    final res = await _api.uploadMultipart(
      '/attachments/upload',
      fileField: 'file',
      bytes: bytes,
      fileName: 'checkout_$visitId.jpg',
      mimeType: 'image/jpeg',
      fields: {'entityType': 'USER'},
    );
    onProgress?.call(1.0);
    final id = res['id']?.toString() ?? '';
    return 'attachments/$id/download';
  }

  @override
  Future<Uint8List?> loadPrivateStorageBytes(String storagePath) async {
    if (storagePath.isEmpty) return null;
    if (!storagePath.startsWith('attachments/')) return null;
    try {
      return await _api.getBytes('/$storagePath');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> restoreBackup({
    required String userId,
    String? companyId,
    required List<Client> clients,
    required List<Meeting> meetings,
    required List<Followup> followups,
  }) async {
    for (final c in clients) {
      await saveClient(c.copyWith(id: ''));
    }
    for (final m in meetings) {
      await saveMeeting(m.copyWith(id: '', clientId: ''));
    }
    for (final f in followups) {
      await saveFollowup(f.copyWith(id: '', clientId: '', meetingId: ''));
    }
  }
}
