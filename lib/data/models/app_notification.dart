import 'enums.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    this.organizationId = '',
    this.companyId = '',
    required this.title,
    required this.body,
    required this.type,
    this.visitId,
    this.meetingId,
    this.followupId,
    this.clientId,
    this.navigationRoute,
    this.eventId,
    this.eventType,
    this.actorStaffId,
    this.actorStaffName,
    this.recipientId,
    this.actorId,
    this.entityType,
    this.entityId,
    this.channelId,
    this.deliveryStatus,
    this.isRead = false,
    required this.scheduledAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String organizationId;
  final String companyId;
  final String title;
  final String body;
  final AppNotificationType type;
  final String? visitId;
  final String? meetingId;
  final String? followupId;
  final String? clientId;
  final String? navigationRoute;
  final String? eventId;
  final String? eventType;
  final String? actorStaffId;
  final String? actorStaffName;
  final String? recipientId;
  final String? actorId;
  final String? entityType;
  final String? entityId;
  final String? channelId;
  final String? deliveryStatus;
  final bool isRead;
  final DateTime scheduledAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  static String? normalizeRoute(String? rawRoute) {
    final trimmed = rawRoute?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('/')) return trimmed;
    if (trimmed.startsWith('smartmeet://')) {
      final stripped = trimmed.substring('smartmeet://'.length);
      if (stripped.isEmpty || stripped == 'dashboard') return '/';
      if (stripped.startsWith('visits/') ||
          stripped.startsWith('meetings/') ||
          stripped.startsWith('clients/') ||
          stripped.startsWith('followups') ||
          stripped.startsWith('notifications')) {
        return '/$stripped';
      }
      if (stripped.contains('/')) return '/$stripped';
    }
    return null;
  }

  /// Resolves the most specific in-app GoRouter route for this notification.
  String? get resolvedRoute {
    final normalized = normalizeRoute(navigationRoute);
    if (normalized != null &&
        normalized != '/' &&
        normalized != '/notifications') {
      return normalized;
    }

    final visit = visitId?.trim() ?? '';
    if (visit.isNotEmpty) {
      if (eventType == 'visit_selfie_uploaded') {
        return '/visits/$visit?section=selfie';
      }
      if (eventType == 'visit_checked_in' ||
          eventType == 'visit_location_captured') {
        return '/visits/$visit?section=location';
      }
      return '/visits/$visit';
    }

    final meeting = meetingId?.trim() ?? '';
    if (meeting.isNotEmpty) return '/meetings/$meeting';

    final followup = followupId?.trim() ?? '';
    if (followup.isNotEmpty) return '/followups?followupId=$followup';

    final client = clientId?.trim() ?? '';
    if (client.isNotEmpty) return '/clients/$client';

    final eType = entityType?.trim().toLowerCase() ?? '';
    final eId = entityId?.trim() ?? '';
    if (eId.isNotEmpty) {
      switch (eType) {
        case 'visit':
          return '/visits/$eId';
        case 'meeting':
          return '/meetings/$eId';
        case 'followup':
          return '/followups?followupId=$eId';
        case 'client':
          return '/clients/$eId';
      }
    }

    return normalized;
  }

  AppNotification copyWith({
    String? id,
    String? userId,
    String? organizationId,
    String? companyId,
    String? title,
    String? body,
    AppNotificationType? type,
    String? visitId,
    String? meetingId,
    String? followupId,
    String? clientId,
    String? navigationRoute,
    String? eventId,
    String? eventType,
    String? actorStaffId,
    String? actorStaffName,
    String? recipientId,
    bool? isRead,
    DateTime? scheduledAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AppNotification(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      organizationId: organizationId ?? this.organizationId,
      companyId: companyId ?? this.companyId,
      title: title ?? this.title,
      body: body ?? this.body,
      type: type ?? this.type,
      visitId: visitId ?? this.visitId,
      meetingId: meetingId ?? this.meetingId,
      followupId: followupId ?? this.followupId,
      clientId: clientId ?? this.clientId,
      navigationRoute: navigationRoute ?? this.navigationRoute,
      eventId: eventId ?? this.eventId,
      eventType: eventType ?? this.eventType,
      actorStaffId: actorStaffId ?? this.actorStaffId,
      actorStaffName: actorStaffName ?? this.actorStaffName,
      recipientId: recipientId ?? this.recipientId,
      isRead: isRead ?? this.isRead,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    final compId = companyId.isNotEmpty ? companyId : organizationId;
    return {
      'id': id,
      'userId': userId,
      'organizationId': compId,
      'companyId': compId,
      'title': title,
      'body': body,
      'type': type.key,
      'visitId': visitId,
      'meetingId': meetingId,
      'followupId': followupId,
      'clientId': clientId,
      if (navigationRoute != null) 'navigationRoute': navigationRoute,
      if (eventId != null) 'eventId': eventId,
      if (eventType != null) 'eventType': eventType,
      if (actorStaffId != null) 'actorStaffId': actorStaffId,
      if (actorStaffName != null) 'actorStaffName': actorStaffName,
      if (recipientId != null) 'recipientId': recipientId,
      'isRead': isRead,
      'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory AppNotification.fromMap(Map<String, dynamic> map) {
    final orgId = map['organizationId']?.toString() ?? '';
    final compId = map['companyId']?.toString() ?? orgId;
    final rawType = map['eventType']?.toString() ?? map['type']?.toString();
    return AppNotification(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? map['recipientId']?.toString() ?? '',
      organizationId: orgId.isNotEmpty ? orgId : compId,
      companyId: compId.isNotEmpty ? compId : orgId,
      title: map['title']?.toString() ?? '',
      body: map['body']?.toString() ?? '',
      type: AppNotificationType.fromKey(rawType),
      visitId: map['visitId']?.toString(),
      meetingId: map['meetingId']?.toString(),
      followupId:
          map['followupId']?.toString() ?? map['followUpId']?.toString(),
      clientId: map['clientId']?.toString(),
      navigationRoute:
          normalizeRoute(map['navigationRoute']?.toString()) ??
          normalizeRoute(map['deepLink']?.toString()),
      eventId: map['eventId']?.toString(),
      eventType: map['eventType']?.toString(),
      actorStaffId: map['actorStaffId']?.toString(),
      actorStaffName: map['actorStaffName']?.toString(),
      recipientId: map['recipientId']?.toString(),
      actorId:
          map['actorId']?.toString() ?? map['actorStaffId']?.toString(),
      entityType: map['entityType']?.toString(),
      entityId: map['entityId']?.toString(),
      channelId: map['channelId']?.toString(),
      deliveryStatus: map['deliveryStatus']?.toString(),
      isRead: map['isRead'] == true,
      scheduledAt:
          (DateTime.tryParse(map['scheduledAt']?.toString() ?? '') ??
                  DateTime.now())
              .toLocal(),
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
                  DateTime.now())
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
                  DateTime.now())
              .toLocal(),
    );
  }
}
