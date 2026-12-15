import 'enums.dart';
import '../../core/utils/date_time_utils.dart';

class ReminderConfig {
  const ReminderConfig({
    required this.id,
    required this.notificationId,
    required this.reminderDateTime,
    this.offsetOption = ReminderOffsetOption.custom,
    this.repeatFrequency = RepeatFrequency.never,
    this.customRepeatDays,
    this.channelType = NotificationChannelType.push,
    this.triggered = false,
    this.snoozedUntil,
    this.cancelled = false,
  });

  final String id;
  final int notificationId;
  final DateTime reminderDateTime;
  final ReminderOffsetOption offsetOption;
  final RepeatFrequency repeatFrequency;
  final int? customRepeatDays;
  final NotificationChannelType channelType;
  final bool triggered;
  final DateTime? snoozedUntil;
  final bool cancelled;

  DateTime get effectiveTriggerTime => snoozedUntil ?? reminderDateTime;

  bool get isOverdue =>
      !cancelled && !triggered && effectiveTriggerTime.isBefore(DateTime.now());

  ReminderConfig copyWith({
    String? id,
    int? notificationId,
    DateTime? reminderDateTime,
    ReminderOffsetOption? offsetOption,
    RepeatFrequency? repeatFrequency,
    int? customRepeatDays,
    NotificationChannelType? channelType,
    bool? triggered,
    DateTime? snoozedUntil,
    bool clearSnooze = false,
    bool? cancelled,
  }) {
    return ReminderConfig(
      id: id ?? this.id,
      notificationId: notificationId ?? this.notificationId,
      reminderDateTime: reminderDateTime ?? this.reminderDateTime,
      offsetOption: offsetOption ?? this.offsetOption,
      repeatFrequency: repeatFrequency ?? this.repeatFrequency,
      customRepeatDays: customRepeatDays ?? this.customRepeatDays,
      channelType: channelType ?? this.channelType,
      triggered: triggered ?? this.triggered,
      snoozedUntil: clearSnooze ? null : (snoozedUntil ?? this.snoozedUntil),
      cancelled: cancelled ?? this.cancelled,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'notificationId': notificationId,
      'reminderDateTime': reminderDateTime.toUtc().toIso8601String(),
      'offsetOption': offsetOption.key,
      'repeatFrequency': repeatFrequency.key,
      'customRepeatDays': customRepeatDays,
      'channelType': channelType.key,
      'triggered': triggered,
      'snoozedUntil': snoozedUntil?.toUtc().toIso8601String(),
      'cancelled': cancelled,
    };
  }

  factory ReminderConfig.fromMap(Map<String, dynamic> map) {
    return ReminderConfig(
      id: map['id']?.toString() ?? '',
      notificationId: (map['notificationId'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch % 1000000,
      reminderDateTime:
          (DateTime.tryParse(map['reminderDateTime']?.toString() ?? '') ??
                  DateTime.now())
              .toLocal(),
      offsetOption:
          ReminderOffsetOption.fromKey(map['offsetOption']?.toString()),
      repeatFrequency:
          RepeatFrequency.fromKey(map['repeatFrequency']?.toString()),
      customRepeatDays: (map['customRepeatDays'] as num?)?.toInt(),
      channelType:
          NotificationChannelType.fromKey(map['channelType']?.toString()),
      triggered: map['triggered'] == true,
      snoozedUntil: map['snoozedUntil'] != null
          ? DateTime.tryParse(map['snoozedUntil'].toString())?.toLocal()
          : null,
      cancelled: map['cancelled'] == true,
    );
  }
}

class AttachmentItem {
  const AttachmentItem({
    required this.id,
    required this.name,
    required this.type,
    this.localPath,
    this.downloadUrl,
    this.sizeBytes = 0,
    required this.addedAt,
  });

  final String id;
  final String name;
  final String type; // image, document, voice_note
  final String? localPath;
  final String? downloadUrl;
  final int sizeBytes;
  final DateTime addedAt;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'localPath': localPath,
      'downloadUrl': downloadUrl,
      'sizeBytes': sizeBytes,
      'addedAt': addedAt.toUtc().toIso8601String(),
    };
  }

  factory AttachmentItem.fromMap(Map<String, dynamic> map) {
    return AttachmentItem(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Attachment',
      type: map['type']?.toString() ?? 'document',
      localPath: map['localPath']?.toString(),
      downloadUrl: map['downloadUrl']?.toString(),
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      addedAt: (DateTime.tryParse(map['addedAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
    );
  }
}

class Meeting {
  const Meeting({
    required this.id,
    required this.userId,
    this.organizationId = '',
    this.companyId = '',
    this.assignedToUserId = '',
    this.teamId = '',
    this.managerId = '',
    required this.clientId,
    required this.clientName,
    this.businessName = '',
    required this.mobile,
    this.email = '',
    this.address = '',
    this.city = '',
    this.contactPerson = '',
    required this.meetingType,
    required this.meetingDate,
    required this.startTime,
    this.endTime = '',
    this.location = '',
    this.purpose = '',
    this.priority = MeetingPriority.medium,
    this.reminderEnabled = true,
    this.reminders = const [],
    this.meetingDescription = '',
    this.followupDescription = '',
    this.nextFollowupRequired = false,
    this.nextFollowupDate,
    this.nextFollowupTime = '',
    this.nextFollowupType,
    this.status = MeetingStatus.scheduled,
    this.statusNote = '',
    this.attachments = const [],
    this.sendCalendarInvitation = false,
    this.calendarEventUid = '',
    this.calendarSequence = 0,
    this.invitationStatus = InvitationStatus.notSent,
    this.activeVisitId,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String organizationId;
  final String companyId;
  final String assignedToUserId;
  final String teamId;
  final String managerId;
  final String clientId;
  final String clientName;
  final String businessName;
  final String mobile;
  final String email;
  final String address;
  final String city;
  final String contactPerson;
  final EntryType meetingType;
  final DateTime meetingDate;
  final String startTime; // HH:mm
  final String endTime; // HH:mm or empty
  final String location;
  final String purpose;
  final MeetingPriority priority;
  final bool reminderEnabled;
  final List<ReminderConfig> reminders;
  final String meetingDescription;
  final String followupDescription;
  final bool nextFollowupRequired;
  final DateTime? nextFollowupDate;
  final String nextFollowupTime;
  final EntryType? nextFollowupType;
  final MeetingStatus status;
  final String statusNote;
  final List<AttachmentItem> attachments;
  final bool sendCalendarInvitation;
  final String calendarEventUid;
  final int calendarSequence;
  final InvitationStatus invitationStatus;
  final String? activeVisitId;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get effectiveCompanyId =>
      companyId.isNotEmpty ? companyId : organizationId;

  String get effectiveOwnerId =>
      assignedToUserId.isNotEmpty ? assignedToUserId : userId;

  DateTime get startDateTime => DateTimeUtils.combineDateAndTime(
        meetingDate,
        DateTimeUtils.parseTimeString(startTime),
      );

  DateTime get endDateTime {
    if (endTime.isNotEmpty) {
      final candidate = DateTimeUtils.combineDateAndTime(
        meetingDate,
        DateTimeUtils.parseTimeString(endTime),
      );
      if (candidate.isAfter(startDateTime)) return candidate;
    }
    return startDateTime.add(const Duration(minutes: 45));
  }

  bool get hasActiveReminder =>
      reminderEnabled && reminders.any((r) => !r.cancelled);

  bool get hasOverdueReminder =>
      reminderEnabled && !status.isClosed && reminders.any((r) => r.isOverdue);

  bool get isOverdue =>
      !status.isClosed &&
      status != MeetingStatus.rescheduled &&
      startDateTime.isBefore(DateTime.now());

  Meeting copyWith({
    String? id,
    String? userId,
    String? organizationId,
    String? companyId,
    String? assignedToUserId,
    String? teamId,
    String? managerId,
    String? clientId,
    String? clientName,
    String? businessName,
    String? mobile,
    String? email,
    String? address,
    String? city,
    String? contactPerson,
    EntryType? meetingType,
    DateTime? meetingDate,
    String? startTime,
    String? endTime,
    String? location,
    String? purpose,
    MeetingPriority? priority,
    bool? reminderEnabled,
    List<ReminderConfig>? reminders,
    String? meetingDescription,
    String? followupDescription,
    bool? nextFollowupRequired,
    DateTime? nextFollowupDate,
    String? nextFollowupTime,
    EntryType? nextFollowupType,
    MeetingStatus? status,
    String? statusNote,
    List<AttachmentItem>? attachments,
    bool? sendCalendarInvitation,
    String? calendarEventUid,
    int? calendarSequence,
    InvitationStatus? invitationStatus,
    String? activeVisitId,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Meeting(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      organizationId: organizationId ?? this.organizationId,
      companyId: companyId ?? this.companyId,
      assignedToUserId: assignedToUserId ?? this.assignedToUserId,
      teamId: teamId ?? this.teamId,
      managerId: managerId ?? this.managerId,
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      businessName: businessName ?? this.businessName,
      mobile: mobile ?? this.mobile,
      email: email ?? this.email,
      address: address ?? this.address,
      city: city ?? this.city,
      contactPerson: contactPerson ?? this.contactPerson,
      meetingType: meetingType ?? this.meetingType,
      meetingDate: meetingDate ?? this.meetingDate,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      location: location ?? this.location,
      purpose: purpose ?? this.purpose,
      priority: priority ?? this.priority,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminders: reminders ?? this.reminders,
      meetingDescription: meetingDescription ?? this.meetingDescription,
      followupDescription: followupDescription ?? this.followupDescription,
      nextFollowupRequired: nextFollowupRequired ?? this.nextFollowupRequired,
      nextFollowupDate: nextFollowupDate ?? this.nextFollowupDate,
      nextFollowupTime: nextFollowupTime ?? this.nextFollowupTime,
      nextFollowupType: nextFollowupType ?? this.nextFollowupType,
      status: status ?? this.status,
      statusNote: statusNote ?? this.statusNote,
      attachments: attachments ?? this.attachments,
      sendCalendarInvitation:
          sendCalendarInvitation ?? this.sendCalendarInvitation,
      calendarEventUid: calendarEventUid ?? this.calendarEventUid,
      calendarSequence: calendarSequence ?? this.calendarSequence,
      invitationStatus: invitationStatus ?? this.invitationStatus,
      activeVisitId: activeVisitId ?? this.activeVisitId,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    final compId = effectiveCompanyId;
    return {
      'id': id,
      'userId': userId,
      'organizationId': compId,
      'companyId': compId,
      'assignedToUserId':
          assignedToUserId.isNotEmpty ? assignedToUserId : userId,
      'teamId': teamId,
      'managerId': managerId,
      'clientId': clientId,
      'clientName': clientName,
      'businessName': businessName,
      'mobile': mobile,
      'email': email,
      'address': address,
      'city': city,
      'contactPerson': contactPerson,
      'meetingType': meetingType.key,
      'meetingDate': DateTimeUtils.dateOnly(meetingDate).toIso8601String(),
      'startTime': startTime,
      'endTime': endTime,
      'location': location,
      'purpose': purpose,
      'priority': priority.key,
      'reminderEnabled': reminderEnabled,
      'reminders': reminders.map((r) => r.toMap()).toList(),
      'meetingDescription': meetingDescription,
      'followupDescription': followupDescription,
      'nextFollowupRequired': nextFollowupRequired,
      'nextFollowupDate': nextFollowupDate?.toIso8601String(),
      'nextFollowupTime': nextFollowupTime,
      'nextFollowupType': nextFollowupType?.key,
      'status': status.key,
      'statusNote': statusNote,
      'attachments': attachments.map((a) => a.toMap()).toList(),
      'sendCalendarInvitation': sendCalendarInvitation,
      'calendarEventUid':
          calendarEventUid.isNotEmpty ? calendarEventUid : '$id@smartmeet.app',
      'calendarSequence': calendarSequence,
      'invitationStatus': invitationStatus.key,
      'activeVisitId': activeVisitId,
      'completedAt': completedAt?.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Meeting.fromMap(Map<String, dynamic> map) {
    final id = map['id']?.toString() ?? '';
    final orgId = map['organizationId']?.toString() ?? '';
    final compId = map['companyId']?.toString() ?? orgId;
    return Meeting(
      id: id,
      userId: map['userId']?.toString() ?? '',
      organizationId: orgId.isNotEmpty ? orgId : compId,
      companyId: compId.isNotEmpty ? compId : orgId,
      assignedToUserId: map['assignedToUserId']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? '',
      businessName: map['businessName']?.toString() ?? '',
      mobile: map['mobile']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      contactPerson: map['contactPerson']?.toString() ?? '',
      meetingType: EntryType.fromKey(map['meetingType']?.toString()),
      meetingDate: DateTime.tryParse(map['meetingDate']?.toString() ?? '') ??
          DateTimeUtils.dateOnly(DateTime.now()),
      startTime: map['startTime']?.toString() ?? '10:00',
      endTime: map['endTime']?.toString() ?? '',
      location: map['location']?.toString() ?? '',
      purpose: map['purpose']?.toString() ?? '',
      priority: MeetingPriority.fromKey(map['priority']?.toString()),
      reminderEnabled: map['reminderEnabled'] != false,
      reminders: (map['reminders'] as List?)
              ?.whereType<Map>()
              .map((e) => ReminderConfig.fromMap(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      meetingDescription: map['meetingDescription']?.toString() ?? '',
      followupDescription: map['followupDescription']?.toString() ?? '',
      nextFollowupRequired: map['nextFollowupRequired'] == true,
      nextFollowupDate: map['nextFollowupDate'] != null
          ? DateTime.tryParse(map['nextFollowupDate'].toString())
          : null,
      nextFollowupTime: map['nextFollowupTime']?.toString() ?? '',
      nextFollowupType: map['nextFollowupType'] != null
          ? EntryType.fromKey(map['nextFollowupType'].toString())
          : null,
      status: MeetingStatus.fromKey(map['status']?.toString()),
      statusNote: map['statusNote']?.toString() ?? '',
      attachments: (map['attachments'] as List?)
              ?.whereType<Map>()
              .map((e) => AttachmentItem.fromMap(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      sendCalendarInvitation: map['sendCalendarInvitation'] == true,
      calendarEventUid: map['calendarEventUid']?.toString() ??
          (id.isNotEmpty ? '$id@smartmeet.app' : ''),
      calendarSequence: (map['calendarSequence'] as num?)?.toInt() ?? 0,
      invitationStatus:
          InvitationStatus.fromKey(map['invitationStatus']?.toString()),
      activeVisitId: map['activeVisitId']?.toString(),
      completedAt: map['completedAt'] != null
          ? DateTime.tryParse(map['completedAt'].toString())?.toLocal()
          : null,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
    );
  }
}
