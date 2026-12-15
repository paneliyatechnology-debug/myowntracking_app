import 'enums.dart';

class Company {
  const Company({
    required this.id,
    this.companyCode = '',
    required this.name,
    required this.ownerUserId,
    this.industry = '',
    this.acceptableGpsAccuracyMeters = 50.0,
    this.requireCheckoutSelfie = true,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String companyCode;
  final String name;
  final String ownerUserId;
  final String industry;
  final double acceptableGpsAccuracyMeters;
  final bool requireCheckoutSelfie;
  final DateTime createdAt;
  final DateTime updatedAt;

  Company copyWith({
    String? id,
    String? companyCode,
    String? name,
    String? ownerUserId,
    String? industry,
    double? acceptableGpsAccuracyMeters,
    bool? requireCheckoutSelfie,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Company(
      id: id ?? this.id,
      companyCode: companyCode ?? this.companyCode,
      name: name ?? this.name,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      industry: industry ?? this.industry,
      acceptableGpsAccuracyMeters:
          acceptableGpsAccuracyMeters ?? this.acceptableGpsAccuracyMeters,
      requireCheckoutSelfie:
          requireCheckoutSelfie ?? this.requireCheckoutSelfie,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'companyId': id,
      'companyCode': companyCode,
      'name': name,
      'ownerUserId': ownerUserId,
      'industry': industry,
      'acceptableGpsAccuracyMeters': acceptableGpsAccuracyMeters,
      'requireCheckoutSelfie': requireCheckoutSelfie,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Company.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    return Company(
      id: map['id']?.toString() ?? map['companyId']?.toString() ?? '',
      companyCode: map['companyCode']?.toString() ?? '',
      name: map['name']?.toString() ?? 'My Company',
      ownerUserId: map['ownerUserId']?.toString() ?? '',
      industry: map['industry']?.toString() ?? '',
      acceptableGpsAccuracyMeters:
          (map['acceptableGpsAccuracyMeters'] as num?)?.toDouble() ?? 50.0,
      requireCheckoutSelfie: map['requireCheckoutSelfie'] != false,
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}

class EmployeeProvisionResult {
  const EmployeeProvisionResult({
    required this.employee,
    required this.temporaryPassword,
    required this.companyCode,
    required this.emailSent,
    required this.emailStatusMessage,
  });

  final EmployeeRecord employee;
  final String temporaryPassword;
  final String companyCode;
  final bool emailSent;
  final String emailStatusMessage;
}

class EmployeeRecord {
  const EmployeeRecord({
    required this.id,
    required this.companyId,
    required this.userId,
    required this.name,
    required this.email,
    this.phone = '',
    this.designation = 'Sales Executive',
    this.photoUrl = '',
    this.role = UserRole.employee,
    this.teamId = '',
    this.managerId = '',
    this.isActive = true,
    this.permissions = const {},
    required this.joinedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String companyId;
  final String userId;
  final String name;
  final String email;
  final String phone;
  final String designation;
  final String photoUrl;
  final UserRole role;
  final String teamId;
  final String managerId;
  final bool isActive;
  final Map<String, bool> permissions;
  final DateTime joinedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  EmployeeRecord copyWith({
    String? id,
    String? companyId,
    String? userId,
    String? name,
    String? email,
    String? phone,
    String? designation,
    String? photoUrl,
    UserRole? role,
    String? teamId,
    String? managerId,
    bool? isActive,
    Map<String, bool>? permissions,
    DateTime? joinedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return EmployeeRecord(
      id: id ?? this.id,
      companyId: companyId ?? this.companyId,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      designation: designation ?? this.designation,
      photoUrl: photoUrl ?? this.photoUrl,
      role: role ?? this.role,
      teamId: teamId ?? this.teamId,
      managerId: managerId ?? this.managerId,
      isActive: isActive ?? this.isActive,
      permissions: permissions ?? this.permissions,
      joinedAt: joinedAt ?? this.joinedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'companyId': companyId,
      'userId': userId,
      'name': name,
      'email': email,
      'phone': phone,
      'designation': designation,
      'photoUrl': photoUrl,
      'role': role.key,
      'teamId': teamId,
      'managerId': managerId,
      'isActive': isActive,
      'permissions': permissions,
      'joinedAt': joinedAt.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory EmployeeRecord.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    final rawPerms = map['permissions'];
    final perms = <String, bool>{};
    if (rawPerms is Map) {
      rawPerms.forEach((k, v) {
        if (v is bool) perms[k.toString()] = v;
      });
    }
    return EmployeeRecord(
      id: map['id']?.toString() ?? map['userId']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      userId: map['userId']?.toString() ?? map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Employee',
      email: map['email']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      designation: map['designation']?.toString() ?? 'Sales Executive',
      photoUrl: map['photoUrl']?.toString() ?? '',
      role: UserRole.fromKey(map['role']?.toString()),
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      isActive: map['isActive'] != false,
      permissions: perms,
      joinedAt: (DateTime.tryParse(map['joinedAt']?.toString() ?? '') ?? now)
          .toLocal(),
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}

class TeamRecord {
  const TeamRecord({
    required this.id,
    required this.companyId,
    required this.name,
    this.managerId = '',
    this.managerName = '',
    this.memberIds = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String companyId;
  final String name;
  final String managerId;
  final String managerName;
  final List<String> memberIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  TeamRecord copyWith({
    String? id,
    String? companyId,
    String? name,
    String? managerId,
    String? managerName,
    List<String>? memberIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TeamRecord(
      id: id ?? this.id,
      companyId: companyId ?? this.companyId,
      name: name ?? this.name,
      managerId: managerId ?? this.managerId,
      managerName: managerName ?? this.managerName,
      memberIds: memberIds ?? this.memberIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'companyId': companyId,
      'name': name,
      'managerId': managerId,
      'managerName': managerName,
      'memberIds': memberIds,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory TeamRecord.fromMap(Map<String, dynamic> map) {
    final now = DateTime.now();
    return TeamRecord(
      id: map['id']?.toString() ?? '',
      companyId: map['companyId']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Team',
      managerId: map['managerId']?.toString() ?? '',
      managerName: map['managerName']?.toString() ?? '',
      memberIds:
          (map['memberIds'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}

class EmployeeInvitation {
  const EmployeeInvitation({
    required this.id,
    required this.companyId,
    this.companyName = '',
    required this.email,
    required this.name,
    this.phone = '',
    this.designation = 'Sales Executive',
    this.role = UserRole.employee,
    this.teamId = '',
    this.managerId = '',
    required this.invitedByUserId,
    this.tokenHash = '',
    this.plainToken,
    this.companyCode,
    this.temporaryPassword,
    this.status = 'pending', // pending | accepted | expired | revoked
    this.emailDeliveryStatus = 'not_sent',
    this.acceptedByUserId,
    required this.expiresAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String companyId;
  final String companyName;
  final String email;
  final String name;
  final String phone;
  final String designation;
  final UserRole role;
  final String teamId;
  final String managerId;
  final String invitedByUserId;
  final String tokenHash;
  /// Transient only — never persisted to Firestore or local storage.
  final String? plainToken;
  final String? companyCode;
  final String? temporaryPassword;
  final String status;
  final String emailDeliveryStatus;
  final String? acceptedByUserId;
  final DateTime expiresAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isExpired =>
      status == 'expired' || DateTime.now().isAfter(expiresAt);

  EmployeeInvitation copyWith({
    String? id,
    String? companyId,
    String? companyName,
    String? email,
    String? name,
    String? phone,
    String? designation,
    UserRole? role,
    String? teamId,
    String? managerId,
    String? invitedByUserId,
    String? tokenHash,
    String? plainToken,
    String? companyCode,
    String? temporaryPassword,
    String? status,
    String? emailDeliveryStatus,
    String? acceptedByUserId,
    DateTime? expiresAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return EmployeeInvitation(
      id: id ?? this.id,
      companyId: companyId ?? this.companyId,
      companyName: companyName ?? this.companyName,
      email: email ?? this.email,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      designation: designation ?? this.designation,
      role: role ?? this.role,
      teamId: teamId ?? this.teamId,
      managerId: managerId ?? this.managerId,
      invitedByUserId: invitedByUserId ?? this.invitedByUserId,
      tokenHash: tokenHash ?? this.tokenHash,
      plainToken: plainToken ?? this.plainToken,
      companyCode: companyCode ?? this.companyCode,
      temporaryPassword: temporaryPassword ?? this.temporaryPassword,
      status: status ?? this.status,
      emailDeliveryStatus: emailDeliveryStatus ?? this.emailDeliveryStatus,
      acceptedByUserId: acceptedByUserId ?? this.acceptedByUserId,
      expiresAt: expiresAt ?? this.expiresAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'companyId': companyId,
      'companyName': companyName,
      'email': email.toLowerCase(),
      'name': name,
      'phone': phone,
      'designation': designation,
      'role': role.key,
      'teamId': teamId,
      'managerId': managerId,
      'invitedByUserId': invitedByUserId,
      'tokenHash': tokenHash,
      'status': status,
      'emailDeliveryStatus': emailDeliveryStatus,
      'acceptedByUserId': acceptedByUserId,
      'expiresAt': expiresAt.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory EmployeeInvitation.fromMap(Map<String, dynamic> map) {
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
      status: map['status']?.toString() ?? 'pending',
      emailDeliveryStatus: map['emailDeliveryStatus']?.toString() ?? 'not_sent',
      acceptedByUserId: map['acceptedByUserId']?.toString(),
      expiresAt: (DateTime.tryParse(map['expiresAt']?.toString() ?? '') ??
              now.add(const Duration(days: 7)))
          .toLocal(),
      createdAt:
          (DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? now)
              .toLocal(),
      updatedAt:
          (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? now)
              .toLocal(),
    );
  }
}
