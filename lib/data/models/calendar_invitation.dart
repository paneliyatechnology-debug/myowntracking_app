import 'enums.dart';

class CalendarInvitation {
  const CalendarInvitation({
    required this.id,
    required this.userId,
    required this.meetingId,
    required this.clientId,
    required this.recipientEmail,
    required this.recipientName,
    required this.calendarEventUid,
    this.sequence = 0,
    this.method = 'REQUEST',
    this.status = InvitationStatus.notSent,
    this.icsContent = '',
    this.providerMessageId,
    this.errorMessage,
    this.lastAttemptAt,
    this.deliveredAt,
    this.respondedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String meetingId;
  final String clientId;
  final String recipientEmail;
  final String recipientName;
  final String calendarEventUid;
  final int sequence;
  final String method; // REQUEST | CANCEL
  final InvitationStatus status;
  final String icsContent;
  final String? providerMessageId;
  final String? errorMessage;
  final DateTime? lastAttemptAt;
  final DateTime? deliveredAt;
  final DateTime? respondedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  CalendarInvitation copyWith({
    String? id,
    String? userId,
    String? meetingId,
    String? clientId,
    String? recipientEmail,
    String? recipientName,
    String? calendarEventUid,
    int? sequence,
    String? method,
    InvitationStatus? status,
    String? icsContent,
    String? providerMessageId,
    String? errorMessage,
    DateTime? lastAttemptAt,
    DateTime? deliveredAt,
    DateTime? respondedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CalendarInvitation(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      meetingId: meetingId ?? this.meetingId,
      clientId: clientId ?? this.clientId,
      recipientEmail: recipientEmail ?? this.recipientEmail,
      recipientName: recipientName ?? this.recipientName,
      calendarEventUid: calendarEventUid ?? this.calendarEventUid,
      sequence: sequence ?? this.sequence,
      method: method ?? this.method,
      status: status ?? this.status,
      icsContent: icsContent ?? this.icsContent,
      providerMessageId: providerMessageId ?? this.providerMessageId,
      errorMessage: errorMessage ?? this.errorMessage,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      respondedAt: respondedAt ?? this.respondedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'meetingId': meetingId,
      'clientId': clientId,
      'recipientEmail': recipientEmail,
      'recipientName': recipientName,
      'calendarEventUid': calendarEventUid,
      'sequence': sequence,
      'method': method,
      'status': status.key,
      'icsContent': icsContent,
      'providerMessageId': providerMessageId,
      'errorMessage': errorMessage,
      'lastAttemptAt': lastAttemptAt?.toUtc().toIso8601String(),
      'deliveredAt': deliveredAt?.toUtc().toIso8601String(),
      'respondedAt': respondedAt?.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory CalendarInvitation.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    return CalendarInvitation(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      recipientEmail: map['recipientEmail']?.toString() ?? '',
      recipientName: map['recipientName']?.toString() ?? '',
      calendarEventUid: map['calendarEventUid']?.toString() ?? '',
      sequence: (map['sequence'] as num?)?.toInt() ?? 0,
      method: map['method']?.toString() ?? 'REQUEST',
      status: InvitationStatus.fromKey(map['status']?.toString()),
      icsContent: map['icsContent']?.toString() ?? '',
      providerMessageId: map['providerMessageId']?.toString(),
      errorMessage: map['errorMessage']?.toString(),
      lastAttemptAt: map['lastAttemptAt'] != null
          ? DateTime.tryParse(map['lastAttemptAt'].toString())?.toLocal()
          : null,
      deliveredAt: map['deliveredAt'] != null
          ? DateTime.tryParse(map['deliveredAt'].toString())?.toLocal()
          : null,
      respondedAt: map['respondedAt'] != null
          ? DateTime.tryParse(map['respondedAt'].toString())?.toLocal()
          : null,
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}

class EmailLog {
  const EmailLog({
    required this.id,
    required this.userId,
    required this.invitationId,
    required this.meetingId,
    required this.recipientEmail,
    required this.subject,
    required this.provider,
    required this.idempotencyKey,
    required this.status,
    this.providerMessageId,
    this.errorMessage,
    this.attemptNumber = 1,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String invitationId;
  final String meetingId;
  final String recipientEmail;
  final String subject;
  final String provider;
  final String idempotencyKey;
  final InvitationStatus status;
  final String? providerMessageId;
  final String? errorMessage;
  final int attemptNumber;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'invitationId': invitationId,
      'meetingId': meetingId,
      'recipientEmail': recipientEmail,
      'subject': subject,
      'provider': provider,
      'idempotencyKey': idempotencyKey,
      'status': status.key,
      'providerMessageId': providerMessageId,
      'errorMessage': errorMessage,
      'attemptNumber': attemptNumber,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory EmailLog.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    return EmailLog(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      invitationId: map['invitationId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      recipientEmail: map['recipientEmail']?.toString() ?? '',
      subject: map['subject']?.toString() ?? '',
      provider: map['provider']?.toString() ?? 'unconfigured',
      idempotencyKey: map['idempotencyKey']?.toString() ?? '',
      status: InvitationStatus.fromKey(map['status']?.toString()),
      providerMessageId: map['providerMessageId']?.toString(),
      errorMessage: map['errorMessage']?.toString(),
      attemptNumber: (map['attemptNumber'] as num?)?.toInt() ?? 1,
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}

