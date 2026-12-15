class Client {
  const Client({
    required this.id,
    required this.userId,
    this.organizationId = '',
    this.companyId = '',
    this.assignedToUserId = '',
    this.teamId = '',
    required this.name,
    this.businessName = '',
    required this.mobile,
    this.email = '',
    this.address = '',
    this.city = '',
    this.contactPerson = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String organizationId;
  final String companyId;
  final String assignedToUserId;
  final String teamId;
  final String name;
  final String businessName;
  final String mobile;
  final String email;
  final String address;
  final String city;
  final String contactPerson;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get effectiveCompanyId =>
      companyId.isNotEmpty ? companyId : organizationId;

  String get displaySubtitle =>
      businessName.isNotEmpty ? businessName : (city.isNotEmpty ? city : mobile);

  Client copyWith({
    String? id,
    String? userId,
    String? organizationId,
    String? companyId,
    String? assignedToUserId,
    String? teamId,
    String? name,
    String? businessName,
    String? mobile,
    String? email,
    String? address,
    String? city,
    String? contactPerson,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Client(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      organizationId: organizationId ?? this.organizationId,
      companyId: companyId ?? this.companyId,
      assignedToUserId: assignedToUserId ?? this.assignedToUserId,
      teamId: teamId ?? this.teamId,
      name: name ?? this.name,
      businessName: businessName ?? this.businessName,
      mobile: mobile ?? this.mobile,
      email: email ?? this.email,
      address: address ?? this.address,
      city: city ?? this.city,
      contactPerson: contactPerson ?? this.contactPerson,
      notes: notes ?? this.notes,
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
      'name': name,
      'businessName': businessName,
      'mobile': mobile,
      'email': email,
      'address': address,
      'city': city,
      'contactPerson': contactPerson,
      'notes': notes,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory Client.fromMap(Map<String, dynamic> map) {
    final orgId = map['organizationId']?.toString() ?? '';
    final compId = map['companyId']?.toString() ?? orgId;
    return Client(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      organizationId: orgId.isNotEmpty ? orgId : compId,
      companyId: compId.isNotEmpty ? compId : orgId,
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
      createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(map['updatedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}
