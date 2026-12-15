import 'enums.dart';
import '../../core/utils/date_time_utils.dart';

class Followup {
  const Followup({
    required this.id,
    required this.userId,
    this.organizationId = '',
    this.companyId = '',
    this.assignedToUserId = '',
    this.teamId = '',
    required this.meetingId,
    required this.clientId,
    required this.clientName,
    this.businessName = '',
    this.mobile = '',
    required this.followupDate,
    required this.followupTime,
    this.followupType = EntryType.followup,
    this.description = '',
    this.reminderDateTime,
    this.notificationId,
    this.status = FollowupStatus.scheduled,
    this.relatedMeetingTitle = '',
    this.completionNotes = '',
    this.outcome = '',
    this.isUnsuccessful = false,
    this.reminderDispatched = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String organizationId;
  final String companyId;
  final String assignedToUserId;
  final String teamId;
  final String meetingId;
  final String clientId;
  final String clientName;
  final String businessName;
  final String mobile;
  final DateTime followupDate;
  final String followupTime; // HH:mm
  final EntryType followupType;
  final String description;
  final DateTime? reminderDateTime;
  final int? notificationId;
  final FollowupStatus status;
  final String relatedMeetingTitle;
  final String completionNotes;
  final String outcome;
  final bool isUnsuccessful;
  final bool reminderDispatched;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get effectiveCompanyId =>
      companyId.isNotEmpty ? companyId : organizationId;

  String get effectiveOwnerId =>
      assignedToUserId.isNotEmpty ? assignedToUserId : userId;

  DateTime get scheduledDateTime => DateTimeUtils.combineDateAndTime(
        followupDate,
        DateTimeUtils.parseTimeString(followupTime),
      );

  bool get isOverdue =>
      status == FollowupStatus.overdue ||
      (status.isActive && scheduledDateTime.isBefore(DateTime.now()));

  bool get isToday => DateTimeUtils.isToday(followupDate);

  bool get isUpcoming =>
      status.isActive &&
      !isOverdue &&
      !isToday &&
      scheduledDateTime.isAfter(DateTime.now());

  Followup copyWith({
    String? id,
    String? userId,
    String? organizationId,
    String? companyId,
    String? assignedToUserId,
    String? teamId,
    String? meetingId,
    String? clientId,
    String? clientName,
    String? businessName,
    String? mobile,
    DateTime? followupDate,
    String? followupTime,
    EntryType? followupType,
    String? description,
    DateTime? reminderDateTime,
    int? notificationId,
    FollowupStatus? status,
    String? relatedMeetingTitle,
    String? completionNotes,
    String? outcome,
    bool? isUnsuccessful,
    bool? reminderDispatched,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Followup(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      organizationId: organizationId ?? this.organizationId,
      companyId: companyId ?? this.companyId,
      assignedToUserId: assignedToUserId ?? this.assignedToUserId,
      teamId: teamId ?? this.teamId,
      meetingId: meetingId ?? this.meetingId,
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      businessName: businessName ?? this.businessName,
      mobile: mobile ?? this.mobile,
      followupDate: followupDate ?? this.followupDate,
      followupTime: followupTime ?? this.followupTime,
      followupType: followupType ?? this.followupType,
      description: description ?? this.description,
      reminderDateTime: reminderDateTime ?? this.reminderDateTime,
      notificationId: notificationId ?? this.notificationId,
      status: status ?? this.status,
      relatedMeetingTitle: relatedMeetingTitle ?? this.relatedMeetingTitle,
      completionNotes: completionNotes ?? this.completionNotes,
      outcome: outcome ?? this.outcome,
      isUnsuccessful: isUnsuccessful ?? this.isUnsuccessful,
      reminderDispatched: reminderDispatched ?? this.reminderDispatched,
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
      'meetingId': meetingId,
      'clientId': clientId,
      'clientName': clientName,
      'businessName': businessName,
      'mobile': mobile,
      'followupDate': DateTimeUtils.dateOnly(followupDate).toIso8601String(),
      'followupTime': followupTime,
      'followupType': followupType.key,
      'description': description,
      'reminderDateTime': reminderDateTime?.toUtc().toIso8601String(),
      'notificationId': notificationId,
      'status': status.key,
      'relatedMeetingTitle': relatedMeetingTitle,
      if (completionNotes.isNotEmpty) 'completionNotes': completionNotes,
      if (outcome.isNotEmpty) 'outcome': outcome,
      if (isUnsuccessful) 'isUnsuccessful': isUnsuccessful,
      'reminderDispatched': reminderDispatched,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Followup.fromMap(Map<String, dynamic> map) {
    final orgId = map['organizationId']?.toString() ?? '';
    final compId = map['companyId']?.toString() ?? orgId;
    return Followup(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: orgId.isNotEmpty ? orgId : compId,
      companyId: compId.isNotEmpty ? compId : orgId,
      assignedToUserId: map['assignedToUserId']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? '',
      businessName: map['businessName']?.toString() ?? '',
      mobile: map['mobile']?.toString() ?? '',
      followupDate: DateTime.tryParse(map['followupDate']?.toString() ?? '') ??
          DateTimeUtils.dateOnly(DateTime.now()),
      followupTime: map['followupTime']?.toString() ?? '10:00',
      followupType: EntryType.fromKey(map['followupType']?.toString()),
      description: map['description']?.toString() ?? '',
      reminderDateTime: map['reminderDateTime'] != null
          ? DateTime.tryParse(map['reminderDateTime'].toString())?.toLocal()
          : null,
      notificationId: (map['notificationId'] as num?)?.toInt(),
      status: FollowupStatus.fromKey(map['status']?.toString()),
      relatedMeetingTitle: map['relatedMeetingTitle']?.toString() ?? '',
      completionNotes: map['completionNotes']?.toString() ?? '',
      outcome: map['outcome']?.toString() ?? '',
      isUnsuccessful: map['isUnsuccessful'] == true ||
          (map['completionNotes']?.toString().startsWith('[UNSUCCESSFUL]') ?? false),
      reminderDispatched: map['reminderDispatched'] == true,
      createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}
