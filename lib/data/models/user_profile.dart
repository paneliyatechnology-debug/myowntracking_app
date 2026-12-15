import 'enums.dart';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.userId,
    required this.name,
    required this.email,
    this.phone = '',
    this.companyName = '',
    this.companyCode = '',
    this.roleTitle = 'Company Owner',
    this.photoUrl = '',
    this.companyId = '',
    this.organizationId = '',
    this.organizationName = 'Personal Workspace',
    this.role = UserRole.superAdmin,
    this.orgRole = OrgRole.owner,
    this.teamId = '',
    this.managerId = '',
    this.isActive = true,
    this.authProvider = 'email',
    this.fcmTokens = const [],
    this.joinedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String name;
  final String email;
  final String phone;
  final String companyName;
  final String companyCode;
  final String roleTitle;
  final String photoUrl;
  final String companyId;
  final String organizationId;
  final String organizationName;
  final UserRole role;
  final OrgRole orgRole;
  final String teamId;
  final String managerId;
  final bool isActive;
  final String authProvider;
  final List<String> fcmTokens;
  final DateTime? joinedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get effectiveCompanyId {
    if (companyId.isNotEmpty) return companyId;
    if (organizationId.isNotEmpty) return organizationId;
    return userId.isNotEmpty ? 'org_$userId' : '';
  }

  String get effectiveOrganizationId => effectiveCompanyId;

  String get effectiveCompanyName => companyName.isNotEmpty
      ? companyName
      : (organizationName.isNotEmpty ? organizationName : '$name Workspace');

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'SM';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? id,
    String? userId,
    String? name,
    String? email,
    String? phone,
    String? companyName,
    String? companyCode,
    String? roleTitle,
    String? photoUrl,
    String? companyId,
    String? organizationId,
    String? organizationName,
    UserRole? role,
    OrgRole? orgRole,
    String? teamId,
    String? managerId,
    bool? isActive,
    String? authProvider,
    List<String>? fcmTokens,
    DateTime? joinedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final nextRole = role ?? this.role;
    return UserProfile(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      companyName: companyName ?? this.companyName,
      companyCode: companyCode ?? this.companyCode,
      roleTitle: roleTitle ?? this.roleTitle,
      photoUrl: photoUrl ?? this.photoUrl,
      companyId: companyId ?? this.companyId,
      organizationId: organizationId ?? companyId ?? this.organizationId,
      organizationName: organizationName ?? companyName ?? this.organizationName,
      role: nextRole,
      orgRole: orgRole ?? nextRole.toOrgRole(),
      teamId: teamId ?? this.teamId,
      managerId: managerId ?? this.managerId,
      isActive: isActive ?? this.isActive,
      authProvider: authProvider ?? this.authProvider,
      fcmTokens: fcmTokens ?? this.fcmTokens,
      joinedAt: joinedAt ?? this.joinedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    final compId = effectiveCompanyId;
    return {
      'id': id,
      'userId': userId,
      'name': name,
      'email': email,
      'phone': phone,
      'companyName': companyName,
      'companyCode': companyCode,
      'roleTitle': roleTitle,
      'photoUrl': photoUrl,
      'companyId': compId,
      'organizationId': compId,
      'organizationName': effectiveCompanyName,
      'role': role.key,
      'orgRole': role.toOrgRole().key,
      'teamId': teamId,
      'managerId': managerId,
      'isActive': isActive,
      'authProvider': authProvider,
      'fcmTokens': fcmTokens,
      'joinedAt': (joinedAt ?? createdAt).toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    final uid = map['userId']?.toString() ?? map['id']?.toString() ?? '';
    final compId = map['companyId']?.toString() ??
        map['organizationId']?.toString() ??
        '';
    final resolvedCompId =
        compId.isNotEmpty ? compId : (uid.isNotEmpty ? 'org_$uid' : '');
    final rawRole = map['role']?.toString();
    final rawOrgRole = map['orgRole']?.toString();
    final resolvedRole = rawRole != null && rawRole.isNotEmpty
        ? UserRole.fromKey(rawRole)
        : (rawOrgRole != null && rawOrgRole.isNotEmpty
            ? OrgRole.fromKey(rawOrgRole).toUserRole()
            : UserRole.superAdmin);
    final now = DateTime.now();
    return UserProfile(
      id: map['id']?.toString() ?? uid,
      userId: uid,
      name: map['name']?.toString() ?? 'SmartMeet User',
      email: map['email']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      companyName: map['companyName']?.toString() ?? '',
      companyCode: map['companyCode']?.toString() ?? '',
      roleTitle: map['roleTitle']?.toString() ?? resolvedRole.label,
      photoUrl: map['photoUrl']?.toString() ?? '',
      companyId: resolvedCompId,
      organizationId: resolvedCompId,
      organizationName: map['organizationName']?.toString() ??
          (map['companyName']?.toString().isNotEmpty == true
              ? map['companyName'].toString()
              : 'Personal Workspace'),
      role: resolvedRole,
      orgRole: resolvedRole.toOrgRole(),
      teamId: map['teamId']?.toString() ?? '',
      managerId: map['managerId']?.toString() ?? '',
      isActive: map['isActive'] != false,
      authProvider: map['authProvider']?.toString() ?? 'email',
      fcmTokens:
          (map['fcmTokens'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      joinedAt: map['joinedAt'] != null
          ? DateTime.tryParse(map['joinedAt'].toString())?.toLocal()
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
