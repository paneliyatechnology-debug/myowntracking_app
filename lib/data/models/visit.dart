import 'enums.dart';

class Visit {
  const Visit({
    required this.id,
    required this.visitId,
    required this.userId,
    this.organizationId = '',
    this.companyId = '',
    this.employeeId = '',
    this.employeeName = '',
    this.teamId = '',
    this.managerId = '',
    required this.meetingId,
    required this.clientId,
    required this.clientName,
    this.businessName = '',
    this.mobile = '',
    required this.selfieStoragePath,
    this.selfieLocalBase64,
    required this.selfieCapturedAt,
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.locationCapturedAt,
    this.reverseGeocodedAddress = '',
    required this.checkInTime,
    this.checkOutTime,
    this.checkOutSelfieStoragePath,
    this.checkOutSelfieLocalBase64,
    this.checkOutSelfieCapturedAt,
    this.checkOutLatitude,
    this.checkOutLongitude,
    this.checkOutAccuracyMeters,
    this.checkOutAddress = '',
    this.durationSeconds = 0,
    this.visitStatus = VisitStatus.checkedIn,
    this.verificationStatus = VisitVerificationStatus.pendingReview,
    this.verificationLocked = true,
    this.reviewedByUserId,
    this.reviewedByName,
    this.reviewedAt,
    this.reviewNote = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String visitId;
  final String userId;
  final String organizationId;
  final String companyId;
  final String employeeId;
  final String employeeName;
  final String teamId;
  final String managerId;
  final String meetingId;
  final String clientId;
  final String clientName;
  final String businessName;
  final String mobile;
  final String selfieStoragePath;
  final String? selfieLocalBase64;
  final DateTime selfieCapturedAt;
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime locationCapturedAt;
  final String reverseGeocodedAddress;
  final DateTime checkInTime;
  final DateTime? checkOutTime;
  final String? checkOutSelfieStoragePath;
  final String? checkOutSelfieLocalBase64;
  final DateTime? checkOutSelfieCapturedAt;
  final double? checkOutLatitude;
  final double? checkOutLongitude;
  final double? checkOutAccuracyMeters;
  final String checkOutAddress;
  final int durationSeconds;
  final VisitStatus visitStatus;
  final VisitVerificationStatus verificationStatus;
  final bool verificationLocked;
  final String? reviewedByUserId;
  final String? reviewedByName;
  final DateTime? reviewedAt;
  final String reviewNote;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get effectiveCompanyId =>
      companyId.isNotEmpty ? companyId : organizationId;
  String get effectiveEmployeeId => employeeId.isNotEmpty ? employeeId : userId;

  bool get isCheckedOut =>
      visitStatus == VisitStatus.completed && checkOutTime != null;

  String get formattedDuration {
    if (durationSeconds <= 0) {
      final elapsed = (checkOutTime ?? DateTime.now()).difference(checkInTime);
      final mins = elapsed.inMinutes;
      if (mins < 60) return '${mins}m';
      return '${elapsed.inHours}h ${mins % 60}m';
    }
    final mins = durationSeconds ~/ 60;
    if (mins < 60) return '${mins}m';
    return '${mins ~/ 60}h ${mins % 60}m';
  }

  Visit copyWith({
    String? id,
    String? visitId,
    String? userId,
    String? organizationId,
    String? companyId,
    String? employeeId,
    String? employeeName,
    String? teamId,
    String? managerId,
    String? meetingId,
    String? clientId,
    String? clientName,
    String? businessName,
    String? mobile,
    String? selfieStoragePath,
    String? selfieLocalBase64,
    DateTime? selfieCapturedAt,
    double? latitude,
    double? longitude,
    double? accuracyMeters,
    DateTime? locationCapturedAt,
    String? reverseGeocodedAddress,
    DateTime? checkInTime,
    DateTime? checkOutTime,
    String? checkOutSelfieStoragePath,
    String? checkOutSelfieLocalBase64,
    DateTime? checkOutSelfieCapturedAt,
    double? checkOutLatitude,
    double? checkOutLongitude,
    double? checkOutAccuracyMeters,
    String? checkOutAddress,
    int? durationSeconds,
    VisitStatus? visitStatus,
    VisitVerificationStatus? verificationStatus,
    bool? verificationLocked,
    String? reviewedByUserId,
    String? reviewedByName,
    DateTime? reviewedAt,
    String? reviewNote,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final compId = companyId ?? organizationId ?? this.companyId;
    return Visit(
      id: id ?? this.id,
      visitId: visitId ?? this.visitId,
      userId: userId ?? this.userId,
      organizationId: organizationId ?? compId,
      companyId: compId,
      employeeId: employeeId ?? this.employeeId,
      employeeName: employeeName ?? this.employeeName,
      teamId: teamId ?? this.teamId,
      managerId: managerId ?? this.managerId,
      meetingId: meetingId ?? this.meetingId,
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      businessName: businessName ?? this.businessName,
      mobile: mobile ?? this.mobile,
      selfieStoragePath: selfieStoragePath ?? this.selfieStoragePath,
      selfieLocalBase64: selfieLocalBase64 ?? this.selfieLocalBase64,
      selfieCapturedAt: selfieCapturedAt ?? this.selfieCapturedAt,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracyMeters: accuracyMeters ?? this.accuracyMeters,
      locationCapturedAt: locationCapturedAt ?? this.locationCapturedAt,
      reverseGeocodedAddress:
          reverseGeocodedAddress ?? this.reverseGeocodedAddress,
      checkInTime: checkInTime ?? this.checkInTime,
      checkOutTime: checkOutTime ?? this.checkOutTime,
      checkOutSelfieStoragePath:
          checkOutSelfieStoragePath ?? this.checkOutSelfieStoragePath,
      checkOutSelfieLocalBase64:
          checkOutSelfieLocalBase64 ?? this.checkOutSelfieLocalBase64,
      checkOutSelfieCapturedAt:
          checkOutSelfieCapturedAt ?? this.checkOutSelfieCapturedAt,
      checkOutLatitude: checkOutLatitude ?? this.checkOutLatitude,
      checkOutLongitude: checkOutLongitude ?? this.checkOutLongitude,
      checkOutAccuracyMeters:
          checkOutAccuracyMeters ?? this.checkOutAccuracyMeters,
      checkOutAddress: checkOutAddress ?? this.checkOutAddress,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      visitStatus: visitStatus ?? this.visitStatus,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verificationLocked: verificationLocked ?? this.verificationLocked,
      reviewedByUserId: reviewedByUserId ?? this.reviewedByUserId,
      reviewedByName: reviewedByName ?? this.reviewedByName,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewNote: reviewNote ?? this.reviewNote,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap({bool includeLocalBase64 = false}) {
    final compId = effectiveCompanyId;
    return {
      'id': id,
      'visitId': visitId,
      'userId': userId,
      'organizationId': compId,
      'companyId': compId,
      'employeeId': effectiveEmployeeId,
      'employeeName': employeeName,
      'teamId': teamId,
      'managerId': managerId,
      'meetingId': meetingId,
      'clientId': clientId,
      'clientName': clientName,
      'businessName': businessName,
      'mobile': mobile,
      'selfieStoragePath': selfieStoragePath,
      if (includeLocalBase64 && selfieLocalBase64 != null)
        'selfieLocalBase64': selfieLocalBase64,
      'selfieCapturedAt': selfieCapturedAt.toUtc().toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'accuracyMeters': accuracyMeters,
      'locationCapturedAt': locationCapturedAt.toUtc().toIso8601String(),
      'reverseGeocodedAddress': reverseGeocodedAddress,
      'checkInTime': checkInTime.toUtc().toIso8601String(),
      'checkOutTime': checkOutTime?.toUtc().toIso8601String(),
      'checkOutSelfieStoragePath': checkOutSelfieStoragePath,
      if (includeLocalBase64 && checkOutSelfieLocalBase64 != null)
        'checkOutSelfieLocalBase64': checkOutSelfieLocalBase64,
      'checkOutSelfieCapturedAt':
          checkOutSelfieCapturedAt?.toUtc().toIso8601String(),
      'checkOutLatitude': checkOutLatitude,
      'checkOutLongitude': checkOutLongitude,
      'checkOutAccuracyMeters': checkOutAccuracyMeters,
      'checkOutAddress': checkOutAddress,
      'durationSeconds': durationSeconds,
      'visitStatus': visitStatus.key,
      'verificationStatus': verificationStatus.key,
      'verificationLocked': verificationLocked,
      'reviewedByUserId': reviewedByUserId,
      'reviewedByName': reviewedByName,
      'reviewedAt': reviewedAt?.toUtc().toIso8601String(),
      'reviewNote': reviewNote,
      'notes': notes,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Visit.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    final compId = map['companyId']?.toString() ??
        map['organizationId']?.toString() ??
        '';
    final uid = map['userId']?.toString() ?? '';
    return Visit(
      id: map['id']?.toString() ?? map['visitId']?.toString() ?? '',
      visitId: map['visitId']?.toString() ?? map['id']?.toString() ?? '',
      userId: uid,
      organizationId: compId,
      companyId: compId,
      employeeId: map['employeeId']?.toString() ?? uid,
      employeeName: map['employeeName']?.toString() ?? '',
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      meetingId: map['meetingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? '',
      businessName: map['businessName']?.toString() ?? '',
      mobile: map['mobile']?.toString() ?? '',
      selfieStoragePath: map['selfieStoragePath']?.toString() ?? '',
      selfieLocalBase64: map['selfieLocalBase64']?.toString(),
      selfieCapturedAt:
          (DateTime.tryParse(map['selfieCapturedAt']?.toString() ?? '') ?? now)
              .toLocal(),
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble() ?? 0.0,
      locationCapturedAt:
          (DateTime.tryParse(map['locationCapturedAt']?.toString() ?? '') ??
                  now)
              .toLocal(),
      reverseGeocodedAddress: map['reverseGeocodedAddress']?.toString() ?? '',
      checkInTime:
          (DateTime.tryParse(map['checkInTime']?.toString() ?? '') ?? now)
              .toLocal(),
      checkOutTime: map['checkOutTime'] != null
          ? DateTime.tryParse(map['checkOutTime'].toString())?.toLocal()
          : null,
      checkOutSelfieStoragePath: map['checkOutSelfieStoragePath']?.toString(),
      checkOutSelfieLocalBase64: map['checkOutSelfieLocalBase64']?.toString(),
      checkOutSelfieCapturedAt: map['checkOutSelfieCapturedAt'] != null
          ? DateTime.tryParse(map['checkOutSelfieCapturedAt'].toString())
              ?.toLocal()
          : null,
      checkOutLatitude: (map['checkOutLatitude'] as num?)?.toDouble(),
      checkOutLongitude: (map['checkOutLongitude'] as num?)?.toDouble(),
      checkOutAccuracyMeters:
          (map['checkOutAccuracyMeters'] as num?)?.toDouble(),
      checkOutAddress: map['checkOutAddress']?.toString() ?? '',
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      visitStatus: VisitStatus.fromKey(map['visitStatus']?.toString()),
      verificationStatus: VisitVerificationStatus.fromKey(
          map['verificationStatus']?.toString()),
      verificationLocked: map['verificationLocked'] != false,
      reviewedByUserId: map['reviewedByUserId']?.toString(),
      reviewedByName: map['reviewedByName']?.toString(),
      reviewedAt: map['reviewedAt'] != null
          ? DateTime.tryParse(map['reviewedAt'].toString())?.toLocal()
          : null,
      reviewNote: map['reviewNote']?.toString() ?? '',
      notes: map['notes']?.toString() ?? '',
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}
