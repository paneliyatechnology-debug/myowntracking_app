class ActivityLog {
  const ActivityLog({
    required this.id,
    required this.userId,
    this.companyId = '',
    this.actorName = '',
    required this.meetingId,
    required this.actionTitle,
    this.note = '',
    this.statusKey = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String companyId;
  final String actorName;
  final String meetingId;
  final String actionTitle;
  final String note;
  final String statusKey;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'companyId': companyId,
      'actorName': actorName,
      'meetingId': meetingId,
      'actionTitle': actionTitle,
      'note': note,
      'statusKey': statusKey,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory ActivityLog.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    return ActivityLog(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      actorName: map['actorName']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      actionTitle: map['actionTitle']?.toString() ?? '',
      note: map['note']?.toString() ?? '',
      statusKey: map['statusKey']?.toString() ?? '',
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}
