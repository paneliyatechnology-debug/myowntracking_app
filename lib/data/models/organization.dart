import 'enums.dart';

class Organization {
  const Organization({
    required this.id,
    required this.name,
    required this.ownerUserId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String ownerUserId;
  final DateTime createdAt;
  final DateTime updatedAt;

  Organization copyWith({
    String? id,
    String? name,
    String? ownerUserId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Organization(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'ownerUserId': ownerUserId,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Organization.fromMap(Map<String, dynamic> map) {
    return Organization(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'My Workspace',
      ownerUserId: map['ownerUserId']?.toString() ?? '',
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
    );
  }
}

class TeamMember {
  const TeamMember({
    required this.id,
    required this.organizationId,
    required this.userId,
    required this.name,
    required this.email,
    this.photoUrl = '',
    this.role = OrgRole.member,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String organizationId;
  final String userId;
  final String name;
  final String email;
  final String photoUrl;
  final OrgRole role;
  final DateTime createdAt;
  final DateTime updatedAt;

  TeamMember copyWith({
    String? id,
    String? organizationId,
    String? userId,
    String? name,
    String? email,
    String? photoUrl,
    OrgRole? role,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TeamMember(
      id: id ?? this.id,
      organizationId: organizationId ?? this.organizationId,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'organizationId': organizationId,
      'userId': userId,
      'name': name,
      'email': email,
      'photoUrl': photoUrl,
      'role': role.key,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory TeamMember.fromMap(Map<String, dynamic> map) {
    return TeamMember(
      id: map['id']?.toString() ?? map['userId']?.toString() ?? '',
      organizationId: map['organizationId']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      photoUrl: map['photoUrl']?.toString() ?? '',
      role: OrgRole.fromKey(map['role']?.toString()),
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
    );
  }
}
