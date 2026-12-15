import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../core/constants/app_constants.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/permission_service.dart';
import '../models/activity_log.dart';
import '../models/app_notification.dart';
import '../models/app_settings.dart';
import '../models/calendar_invitation.dart';
import '../models/client.dart';
import '../models/company.dart';
import '../models/enums.dart';
import '../models/followup.dart';
import '../models/meeting.dart';
import '../models/organization.dart';
import '../models/user_profile.dart';
import '../models/visit.dart';
import 'smart_meet_repository.dart';

class LocalSmartMeetRepository implements SmartMeetRepository {
  LocalSmartMeetRepository(this._storage);

  final LocalStorageService _storage;
  final PermissionService _permissions = const PermissionService();

  final _clientsCtrl = StreamController<List<Client>>.broadcast();
  final _meetingsCtrl = StreamController<List<Meeting>>.broadcast();
  final _visitsCtrl = StreamController<List<Visit>>.broadcast();
  final _followupsCtrl = StreamController<List<Followup>>.broadcast();
  final _notificationsCtrl =
      StreamController<List<AppNotification>>.broadcast();
  final _invitationsCtrl =
      StreamController<List<CalendarInvitation>>.broadcast();
  final _emailLogsCtrl = StreamController<List<EmailLog>>.broadcast();
  final _teamCtrl = StreamController<List<TeamMember>>.broadcast();
  final _companyCtrl = StreamController<Company?>.broadcast();
  final _employeesCtrl = StreamController<List<EmployeeRecord>>.broadcast();
  final _teamsCtrl = StreamController<List<TeamRecord>>.broadcast();
  final _empInvitesCtrl =
      StreamController<List<EmployeeInvitation>>.broadcast();
  final _logsCtrl = StreamController<List<ActivityLog>>.broadcast();
  final _settingsCtrl = StreamController<AppSettings>.broadcast();

  final Map<String, Uint8List> _localSelfieCache = {};

  static String hashInviteToken(String rawToken) {
    final normalized = rawToken.trim().toUpperCase();
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final unit in normalized.codeUnits) {
      h1 ^= unit;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (unit + 31);
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    return 'lth_${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  UserProfile? _currentStoredUser() {
    final map = _storage.readMap(AppConstants.prefUser);
    return map != null ? UserProfile.fromMap(map) : null;
  }

  bool _matchesUserOrCompany({
    required String itemUserId,
    required String itemCompanyId,
    required String userId,
    String? companyId,
  }) {
    if (companyId != null && companyId.isNotEmpty) {
      if (itemCompanyId.isNotEmpty) {
        return itemCompanyId == companyId;
      }
      return itemUserId == userId || itemUserId.isEmpty;
    }
    return itemUserId == userId || itemUserId.isEmpty;
  }

  Set<String> _managedMemberIdsFor(UserProfile actor) {
    if (actor.role != UserRole.manager) return const {};
    final compId = actor.effectiveCompanyId;
    final employees = _readEmployees(compId);
    final teams = _readTeams(compId);
    final ids = <String>{actor.userId};
    for (final emp in employees) {
      if (emp.managerId == actor.userId ||
          (actor.teamId.isNotEmpty && emp.teamId == actor.teamId)) {
        ids.add(emp.userId);
      }
    }
    for (final t in teams) {
      if (t.managerId == actor.userId || t.id == actor.teamId) {
        ids.addAll(t.memberIds);
      }
    }
    return ids;
  }

  List<Client> _readClients(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final effComp = companyId ?? actor?.effectiveCompanyId;
    var list = _storage
        .readMapList(AppConstants.prefClients)
        .map(Client.fromMap)
        .where(
          (c) => _matchesUserOrCompany(
            itemUserId: c.userId,
            itemCompanyId: c.effectiveCompanyId,
            userId: userId,
            companyId: effComp,
          ),
        )
        .toList();

    if (actor != null && actor.role == UserRole.employee) {
      list = list
          .where(
            (c) =>
                c.userId == actor.userId ||
                c.assignedToUserId == actor.userId ||
                c.assignedToUserId.isEmpty,
          )
          .toList();
    } else if (actor != null && actor.role == UserRole.manager) {
      final memberIds = _managedMemberIdsFor(actor);
      list = list
          .where(
            (c) =>
                memberIds.contains(c.userId) ||
                memberIds.contains(c.assignedToUserId) ||
                (actor.teamId.isNotEmpty && c.teamId == actor.teamId),
          )
          .toList();
    }

    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  List<Meeting> _readMeetings(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final effComp = companyId ?? actor?.effectiveCompanyId;
    var list = _storage
        .readMapList(AppConstants.prefMeetings)
        .map(Meeting.fromMap)
        .where(
          (m) => _matchesUserOrCompany(
            itemUserId: m.userId,
            itemCompanyId: m.effectiveCompanyId,
            userId: userId,
            companyId: effComp,
          ),
        )
        .toList();

    if (actor != null) {
      final managed = _managedMemberIdsFor(actor);
      list = list
          .where(
            (m) => _permissions.canViewMeeting(
              actor,
              m,
              managedTeamMemberIds: managed,
            ),
          )
          .toList();
    }

    list.sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
    return list;
  }

  List<Visit> _readVisits(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final effComp = companyId ?? actor?.effectiveCompanyId;
    var list = _storage
        .readMapList(AppConstants.prefVisits)
        .map(Visit.fromMap)
        .where(
          (v) => _matchesUserOrCompany(
            itemUserId: v.userId,
            itemCompanyId: v.effectiveCompanyId,
            userId: userId,
            companyId: effComp,
          ),
        )
        .toList();

    if (actor != null) {
      final managed = _managedMemberIdsFor(actor);
      list = list
          .where(
            (v) => _permissions.canViewVisit(
              actor,
              v,
              managedTeamMemberIds: managed,
            ),
          )
          .toList();
    }

    list.sort((a, b) => b.checkInTime.compareTo(a.checkInTime));
    return list;
  }

  List<Followup> _readFollowups(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final effComp = companyId ?? actor?.effectiveCompanyId;
    var list = _storage
        .readMapList(AppConstants.prefFollowups)
        .map(Followup.fromMap)
        .where(
          (f) => _matchesUserOrCompany(
            itemUserId: f.userId,
            itemCompanyId: f.effectiveCompanyId,
            userId: userId,
            companyId: effComp,
          ),
        )
        .toList();

    if (actor != null && actor.role == UserRole.employee) {
      list = list
          .where(
            (f) =>
                f.userId == actor.userId ||
                f.assignedToUserId == actor.userId ||
                f.assignedToUserId.isEmpty,
          )
          .toList();
    } else if (actor != null && actor.role == UserRole.manager) {
      final memberIds = _managedMemberIdsFor(actor);
      list = list
          .where(
            (f) =>
                memberIds.contains(f.userId) ||
                memberIds.contains(f.assignedToUserId) ||
                (actor.teamId.isNotEmpty && f.teamId == actor.teamId),
          )
          .toList();
    }

    list.sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));
    return list;
  }

  List<AppNotification> _readNotifications(String userId, {String? companyId}) {
    return _storage
        .readMapList(AppConstants.prefNotifications)
        .map(AppNotification.fromMap)
        .where((n) {
          final sameCompany = companyId == null ||
              companyId.isEmpty ||
              n.companyId.isEmpty ||
              n.companyId == companyId;
          return sameCompany && (n.userId == userId || n.userId.isEmpty);
        })
        .toList()
      ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
  }

  List<CalendarInvitation> _readInvitations(String userId) {
    return _storage
        .readMapList(AppConstants.prefInvitations)
        .map(CalendarInvitation.fromMap)
        .where((i) => i.userId == userId || i.userId.isEmpty)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  List<EmailLog> _readEmailLogs(String userId) {
    return _storage
        .readMapList(AppConstants.prefEmailLogs)
        .map(EmailLog.fromMap)
        .where((l) => l.userId == userId || l.userId.isEmpty)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<ActivityLog> _readLogs(String userId, {String? companyId}) {
    return _storage
        .readMapList(AppConstants.prefActivityLogs)
        .map(ActivityLog.fromMap)
        .where((l) {
          if (companyId != null && companyId.isNotEmpty) {
            return l.companyId == companyId ||
                (l.companyId.isEmpty && (l.userId == userId || l.userId.isEmpty));
          }
          return l.userId == userId || l.userId.isEmpty;
        })
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  AppSettings _readSettings(String userId) {
    final map = _storage.readMap(AppConstants.prefSettings);
    if (map != null) return AppSettings.fromMap(map);
    final now = DateTime.now();
    return AppSettings(userId: userId, createdAt: now, updatedAt: now);
  }

  Company? _readCompany(String companyId) {
    if (companyId.isEmpty) return null;
    final list = _storage
        .readMapList(AppConstants.prefCompanies)
        .map(Company.fromMap)
        .where((c) => c.id == companyId)
        .toList();
    if (list.isNotEmpty) return list.first;

    final user = _currentStoredUser();
    if (user != null && user.effectiveCompanyId == companyId) {
      return Company(
        id: companyId,
        name: user.effectiveCompanyName,
        ownerUserId: user.userId,
        createdAt: user.createdAt,
        updatedAt: user.updatedAt,
      );
    }
    return null;
  }

  List<EmployeeRecord> _readEmployees(String companyId, {UserProfile? actor}) {
    if (companyId.isEmpty) return const [];
    var saved = _storage
        .readMapList(AppConstants.prefEmployees)
        .map(EmployeeRecord.fromMap)
        .where((e) => e.companyId == companyId)
        .toList();

    if (saved.isEmpty) {
      final u = _currentStoredUser();
      if (u != null && u.effectiveCompanyId == companyId) {
        saved = [
          EmployeeRecord(
            id: u.userId,
            companyId: companyId,
            userId: u.userId,
            name: u.name,
            email: u.email,
            phone: u.phone,
            designation: u.roleTitle,
            photoUrl: u.photoUrl,
            role: u.role,
            teamId: u.teamId,
            managerId: u.managerId,
            isActive: u.isActive,
            joinedAt: u.joinedAt ?? u.createdAt,
            createdAt: u.createdAt,
            updatedAt: u.updatedAt,
          ),
        ];
      }
    }

    if (actor != null) {
      if (actor.role == UserRole.employee) {
        saved = saved.where((e) => e.userId == actor.userId).toList();
      } else if (actor.role == UserRole.manager) {
        saved = saved
            .where(
              (e) =>
                  e.userId == actor.userId ||
                  e.managerId == actor.userId ||
                  (actor.teamId.isNotEmpty && e.teamId == actor.teamId),
            )
            .toList();
      }
    }
    saved.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return saved;
  }

  List<TeamRecord> _readTeams(String companyId) {
    if (companyId.isEmpty) return const [];
    return _storage
        .readMapList(AppConstants.prefTeams)
        .map(TeamRecord.fromMap)
        .where((t) => t.companyId == companyId)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  List<EmployeeInvitation> _readEmployeeInvitations(String companyId) {
    if (companyId.isEmpty) return const [];
    return _storage
        .readMapList(AppConstants.prefCompanyInvitations)
        .map(EmployeeInvitation.fromMap)
        .where((i) => i.companyId == companyId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Stream<UserProfile?> watchUserProfile(String userId) async* {
    yield _currentStoredUser();
  }

  @override
  Stream<Company?> watchCompany(String companyId) async* {
    yield _readCompany(companyId);
    yield* _companyCtrl.stream.map((_) => _readCompany(companyId));
  }

  @override
  Future<Company> saveCompany(Company company) async {
    final all = _storage
        .readMapList(AppConstants.prefCompanies)
        .map(Company.fromMap)
        .toList();
    final idx = all.indexWhere((c) => c.id == company.id);
    if (idx >= 0) {
      all[idx] = company;
    } else {
      all.add(company);
    }
    await _storage.writeMapList(
      AppConstants.prefCompanies,
      all.map((c) => c.toMap()).toList(),
    );
    _companyCtrl.add(company);
    return company;
  }

  @override
  Stream<List<EmployeeRecord>> watchEmployees(
    String companyId, {
    UserProfile? actor,
  }) async* {
    yield _readEmployees(companyId, actor: actor);
    yield* _employeesCtrl.stream
        .map((_) => _readEmployees(companyId, actor: actor));
  }

  @override
  Future<EmployeeRecord> saveEmployee(EmployeeRecord employee) async {
    final all = _storage
        .readMapList(AppConstants.prefEmployees)
        .map(EmployeeRecord.fromMap)
        .toList();
    final idx = all.indexWhere(
      (e) => e.companyId == employee.companyId && e.userId == employee.userId,
    );
    if (idx >= 0) {
      all[idx] = employee;
    } else {
      all.add(employee);
    }
    await _storage.writeMapList(
      AppConstants.prefEmployees,
      all.map((e) => e.toMap()).toList(),
    );
    _employeesCtrl.add(all);
    return employee;
  }

  @override
  Stream<List<TeamRecord>> watchTeams(String companyId) async* {
    yield _readTeams(companyId);
    yield* _teamsCtrl.stream.map((_) => _readTeams(companyId));
  }

  @override
  Future<TeamRecord> saveTeam(TeamRecord team) async {
    final all = _storage
        .readMapList(AppConstants.prefTeams)
        .map(TeamRecord.fromMap)
        .toList();
    final idx = all.indexWhere((t) => t.id == team.id);
    if (idx >= 0) {
      all[idx] = team;
    } else {
      all.add(team);
    }
    await _storage.writeMapList(
      AppConstants.prefTeams,
      all.map((t) => t.toMap()).toList(),
    );
    _teamsCtrl.add(all);
    return team;
  }

  @override
  Future<void> deleteTeam(String companyId, String teamId) async {
    final all = _storage
        .readMapList(AppConstants.prefTeams)
        .map(TeamRecord.fromMap)
        .where((t) => !(t.companyId == companyId && t.id == teamId))
        .toList();
    await _storage.writeMapList(
      AppConstants.prefTeams,
      all.map((t) => t.toMap()).toList(),
    );
    _teamsCtrl.add(all);
  }

  @override
  Stream<List<EmployeeInvitation>> watchEmployeeInvitations(
      String companyId) async* {
    yield _readEmployeeInvitations(companyId);
    yield* _empInvitesCtrl.stream
        .map((_) => _readEmployeeInvitations(companyId));
  }

  @override
  Future<EmployeeProvisionResult> createEmployeeAccount({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String password = '',
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    if (!_permissions.canAssignRole(actor, role)) {
      throw Exception(
        'Access denied: ${actor.role.label} cannot create role ${role.label}.',
      );
    }
    final normalizedEmail = email.trim().toLowerCase();
    final existing = _readEmployees(company.id);
    if (existing.any((e) => e.email.toLowerCase() == normalizedEmail)) {
      throw Exception('An employee with $normalizedEmail already exists.');
    }
    final now = DateTime.now();
    final uid = 'emp_${now.millisecondsSinceEpoch}';
    final tempPassword = password.trim().length >= 6
        ? password.trim()
        : 'Sm@${(now.millisecondsSinceEpoch % 900000) + 100000}';
    final emp = EmployeeRecord(
      id: uid,
      companyId: company.id,
      userId: uid,
      name: name.trim(),
      email: normalizedEmail,
      phone: phone.trim(),
      designation: designation.trim().isNotEmpty
          ? designation.trim()
          : role.label,
      role: role,
      teamId: teamId,
      managerId: managerId,
      isActive: true,
      joinedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await saveEmployee(emp);
    return EmployeeProvisionResult(
      employee: emp,
      temporaryPassword: tempPassword,
      companyCode: company.companyCode.isNotEmpty ? company.companyCode : 'LOCAL-DEMO',
      emailSent: false,
      emailStatusMessage: 'Local Demo Mode: share Company Code & password manually.',
    );
  }

  @override
  Future<EmployeeInvitation> createEmployeeInvitation({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  }) async {
    if (!_permissions.canAssignRole(actor, role)) {
      throw Exception(
        'Access denied: ${actor.role.label} cannot invite role ${role.label}.',
      );
    }
    final normalizedEmail = email.trim().toLowerCase();
    final existing = _storage
        .readMapList(AppConstants.prefCompanyInvitations)
        .map(EmployeeInvitation.fromMap)
        .toList();

    final dup = existing.where((inv) =>
        inv.companyId == company.id &&
        inv.email.toLowerCase() == normalizedEmail &&
        inv.status == 'pending' &&
        !inv.isExpired);
    if (dup.isNotEmpty) {
      throw Exception(
        'A pending invitation already exists for $normalizedEmail.',
      );
    }

    final existingMembers = _readEmployees(company.id);
    if (existingMembers.any((e) => e.email.toLowerCase() == normalizedEmail)) {
      throw Exception('$normalizedEmail is already an active company member.');
    }

    final now = DateTime.now();
    final rawToken =
        'SM-${now.millisecondsSinceEpoch.toRadixString(36).toUpperCase()}-${normalizedEmail.hashCode.abs().toRadixString(36).toUpperCase()}';
    final inv = EmployeeInvitation(
      id: 'einv_${now.millisecondsSinceEpoch}',
      companyId: company.id,
      companyName: company.name,
      email: normalizedEmail,
      name: name.trim(),
      phone: phone.trim(),
      designation: designation.trim().isNotEmpty
          ? designation.trim()
          : 'Sales Executive',
      role: role,
      teamId: teamId,
      managerId: managerId,
      invitedByUserId: actor.userId,
      tokenHash: hashInviteToken(rawToken),
      plainToken: rawToken,
      status: 'pending',
      emailDeliveryStatus: 'local_only',
      expiresAt: now.add(const Duration(days: 7)),
      createdAt: now,
      updatedAt: now,
    );

    existing.insert(0, inv);
    await _storage.writeMapList(
      AppConstants.prefCompanyInvitations,
      existing.map((e) => e.toMap()).toList(),
    );
    _empInvitesCtrl.add(existing);

    await addActivityLog(
      ActivityLog(
        id: 'log_inv_${now.millisecondsSinceEpoch}',
        userId: actor.userId,
        companyId: company.id,
        actorName: actor.name,
        meetingId: '',
        actionTitle: 'Employee Invited',
        note: 'Invited ${inv.name} (${inv.email}) as ${inv.role.label}',
        statusKey: 'invitation_created',
        createdAt: now,
        updatedAt: now,
      ),
    );

    return inv;
  }

  @override
  Future<UserProfile> acceptEmployeeInvitation({
    required UserProfile user,
    required String inviteToken,
  }) async {
    final hash = hashInviteToken(inviteToken);
    final all = _storage
        .readMapList(AppConstants.prefCompanyInvitations)
        .map(EmployeeInvitation.fromMap)
        .toList();
    final idx = all.indexWhere(
      (i) => i.tokenHash == hash && i.status == 'pending',
    );
    if (idx < 0) {
      throw Exception('Invalid or already-used invitation code.');
    }
    final inv = all[idx];
    if (inv.isExpired) {
      all[idx] = inv.copyWith(status: 'expired', updatedAt: DateTime.now());
      await _storage.writeMapList(
        AppConstants.prefCompanyInvitations,
        all.map((e) => e.toMap()).toList(),
      );
      _empInvitesCtrl.add(all);
      throw Exception('This invitation has expired.');
    }
    if (user.email.isNotEmpty &&
        inv.email.isNotEmpty &&
        user.email.toLowerCase() != inv.email.toLowerCase()) {
      throw Exception(
        'Signed-in email (${user.email}) does not match invitation email (${inv.email}).',
      );
    }

    final now = DateTime.now();
    all[idx] = inv.copyWith(
      status: 'accepted',
      acceptedByUserId: user.userId,
      updatedAt: now,
    );
    await _storage.writeMapList(
      AppConstants.prefCompanyInvitations,
      all.map((e) => e.toMap()).toList(),
    );
    _empInvitesCtrl.add(all);

    final updatedUser = user.copyWith(
      name: inv.name.isNotEmpty ? inv.name : user.name,
      phone: inv.phone.isNotEmpty ? inv.phone : user.phone,
      companyId: inv.companyId,
      organizationId: inv.companyId,
      companyName: inv.companyName,
      organizationName: inv.companyName,
      role: inv.role,
      orgRole: inv.role.toOrgRole(),
      roleTitle: inv.designation,
      teamId: inv.teamId,
      managerId: inv.managerId,
      isActive: true,
      joinedAt: now,
      updatedAt: now,
    );
    await _storage.writeMap(AppConstants.prefUser, updatedUser.toMap());

    await saveEmployee(
      EmployeeRecord(
        id: updatedUser.userId,
        companyId: inv.companyId,
        userId: updatedUser.userId,
        name: updatedUser.name,
        email: updatedUser.email,
        phone: updatedUser.phone,
        designation: inv.designation,
        photoUrl: updatedUser.photoUrl,
        role: inv.role,
        teamId: inv.teamId,
        managerId: inv.managerId,
        isActive: true,
        joinedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await addActivityLog(
      ActivityLog(
        id: 'log_acc_${now.millisecondsSinceEpoch}',
        userId: updatedUser.userId,
        companyId: inv.companyId,
        actorName: updatedUser.name,
        meetingId: '',
        actionTitle: 'Invitation Accepted',
        note: '${updatedUser.name} joined ${inv.companyName} as ${inv.role.label}',
        statusKey: 'invitation_accepted',
        createdAt: now,
        updatedAt: now,
      ),
    );

    return updatedUser;
  }

  @override
  Stream<Organization?> watchOrganization(String organizationId) async* {
    final user = _currentStoredUser();
    final now = DateTime.now();
    yield Organization(
      id: organizationId,
      name: user?.organizationName ?? 'Personal Workspace',
      ownerUserId: user?.userId ?? '',
      createdAt: user?.createdAt ?? now,
      updatedAt: user?.updatedAt ?? now,
    );
  }

  List<TeamMember> _readTeamMembers(String organizationId) {
    final saved = _storage
        .readMapList(AppConstants.prefTeamMembers)
        .map(TeamMember.fromMap)
        .where((m) => m.organizationId == organizationId)
        .toList();
    if (saved.isNotEmpty) return saved;
    final u = _currentStoredUser();
    if (u == null) return const [];
    return [
      TeamMember(
        id: u.userId,
        organizationId: organizationId,
        userId: u.userId,
        name: u.name,
        email: u.email,
        photoUrl: u.photoUrl,
        role: u.orgRole,
        createdAt: u.createdAt,
        updatedAt: u.updatedAt,
      ),
    ];
  }

  @override
  Stream<List<TeamMember>> watchTeamMembers(String organizationId) async* {
    yield _readTeamMembers(organizationId);
    yield* _teamCtrl.stream.map((_) => _readTeamMembers(organizationId));
  }

  @override
  Future<void> saveTeamMember(TeamMember member) async {
    final all = _storage
        .readMapList(AppConstants.prefTeamMembers)
        .map(TeamMember.fromMap)
        .toList();
    final idx = all.indexWhere((m) => m.id == member.id);
    if (idx >= 0) {
      all[idx] = member;
    } else {
      all.add(member);
    }
    await _storage.writeMapList(
      AppConstants.prefTeamMembers,
      all.map((m) => m.toMap()).toList(),
    );
    _teamCtrl.add(all);
  }

  @override
  Stream<List<Client>> watchClients(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) async* {
    yield _readClients(userId, companyId: companyId, actor: actor);
    yield* _clientsCtrl.stream
        .map((_) => _readClients(userId, companyId: companyId, actor: actor));
  }

  @override
  Stream<List<Meeting>> watchMeetings(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) async* {
    yield _readMeetings(userId, companyId: companyId, actor: actor);
    yield* _meetingsCtrl.stream
        .map((_) => _readMeetings(userId, companyId: companyId, actor: actor));
  }

  @override
  Stream<List<Visit>> watchVisits(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) async* {
    yield _readVisits(userId, companyId: companyId, actor: actor);
    yield* _visitsCtrl.stream
        .map((_) => _readVisits(userId, companyId: companyId, actor: actor));
  }

  @override
  Stream<List<Followup>> watchFollowups(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) async* {
    yield _readFollowups(userId, companyId: companyId, actor: actor);
    yield* _followupsCtrl.stream.map(
      (_) => _readFollowups(userId, companyId: companyId, actor: actor),
    );
  }

  @override
  Stream<List<AppNotification>> watchNotifications(
    String userId, {
    String? companyId,
  }) async* {
    yield _readNotifications(userId, companyId: companyId);
    yield* _notificationsCtrl.stream
        .map((_) => _readNotifications(userId, companyId: companyId));
  }

  @override
  Stream<List<CalendarInvitation>> watchCalendarInvitations(
      String userId) async* {
    yield _readInvitations(userId);
    yield* _invitationsCtrl.stream.map((_) => _readInvitations(userId));
  }

  @override
  Stream<List<EmailLog>> watchEmailLogs(String userId) async* {
    yield _readEmailLogs(userId);
    yield* _emailLogsCtrl.stream.map((_) => _readEmailLogs(userId));
  }

  @override
  Stream<List<ActivityLog>> watchActivityLogs(
    String userId, {
    String? companyId,
    String? meetingId,
  }) async* {
    List<ActivityLog> filter(List<ActivityLog> all) {
      if (meetingId == null) return all;
      return all.where((l) => l.meetingId == meetingId).toList();
    }

    yield filter(_readLogs(userId, companyId: companyId));
    yield* _logsCtrl.stream
        .map((_) => filter(_readLogs(userId, companyId: companyId)));
  }

  @override
  Stream<AppSettings> watchSettings(String userId) async* {
    yield _readSettings(userId);
    yield* _settingsCtrl.stream;
  }

  @override
  Future<List<Client>> getClients(String userId, {String? companyId}) async =>
      _readClients(userId, companyId: companyId);

  @override
  Future<Client> saveClient(Client client) async {
    final all = _storage
        .readMapList(AppConstants.prefClients)
        .map(Client.fromMap)
        .toList();
    final idx = all.indexWhere((c) => c.id == client.id);
    if (idx >= 0) {
      all[idx] = client;
    } else {
      all.add(client);
    }
    await _storage.writeMapList(
      AppConstants.prefClients,
      all.map((c) => c.toMap()).toList(),
    );
    _clientsCtrl.add(all);
    return client;
  }

  @override
  Future<void> deleteClient(
    String userId,
    String clientId, {
    String? companyId,
  }) async {
    final all = _storage
        .readMapList(AppConstants.prefClients)
        .map(Client.fromMap)
        .where((c) => c.id != clientId)
        .toList();
    await _storage.writeMapList(
      AppConstants.prefClients,
      all.map((c) => c.toMap()).toList(),
    );
    _clientsCtrl.add(all);
  }

  @override
  Future<void> mergeClients({
    required String userId,
    String? companyId,
    required Client primaryClient,
    required Client duplicateClient,
  }) async {
    final meetings = _storage
        .readMapList(AppConstants.prefMeetings)
        .map(Meeting.fromMap)
        .map(
          (m) => m.clientId == duplicateClient.id
              ? m.copyWith(
                  clientId: primaryClient.id,
                  clientName: primaryClient.name,
                  businessName: primaryClient.businessName,
                  mobile: primaryClient.mobile,
                )
              : m,
        )
        .toList();
    await _storage.writeMapList(
      AppConstants.prefMeetings,
      meetings.map((m) => m.toMap()).toList(),
    );
    _meetingsCtrl.add(meetings);

    final followups = _storage
        .readMapList(AppConstants.prefFollowups)
        .map(Followup.fromMap)
        .map(
          (f) => f.clientId == duplicateClient.id
              ? f.copyWith(
                  clientId: primaryClient.id,
                  clientName: primaryClient.name,
                  businessName: primaryClient.businessName,
                  mobile: primaryClient.mobile,
                )
              : f,
        )
        .toList();
    await _storage.writeMapList(
      AppConstants.prefFollowups,
      followups.map((f) => f.toMap()).toList(),
    );
    _followupsCtrl.add(followups);

    await saveClient(primaryClient);
    await deleteClient(userId, duplicateClient.id, companyId: companyId);
  }

  @override
  Future<List<Meeting>> getMeetings(String userId, {String? companyId}) async =>
      _readMeetings(userId, companyId: companyId);

  @override
  Future<Meeting> saveMeeting(Meeting meeting) async {
    final all = _storage
        .readMapList(AppConstants.prefMeetings)
        .map(Meeting.fromMap)
        .toList();
    final idx = all.indexWhere((m) => m.id == meeting.id);
    if (idx >= 0) {
      all[idx] = meeting;
    } else {
      all.add(meeting);
    }
    await _storage.writeMapList(
      AppConstants.prefMeetings,
      all.map((m) => m.toMap()).toList(),
    );
    _meetingsCtrl.add(all);
    return meeting;
  }

  @override
  Future<void> deleteMeeting(
    String userId,
    String meetingId, {
    String? companyId,
  }) async {
    final all = _storage
        .readMapList(AppConstants.prefMeetings)
        .map(Meeting.fromMap)
        .where((m) => m.id != meetingId)
        .toList();
    await _storage.writeMapList(
      AppConstants.prefMeetings,
      all.map((m) => m.toMap()).toList(),
    );
    _meetingsCtrl.add(all);
  }

  @override
  Future<List<Meeting>> fetchMeetingsPage(
    String userId, {
    String? companyId,
    int limit = 15,
    DateTime? startAfterMeetingDate,
  }) async {
    final all = _readMeetings(userId, companyId: companyId);
    final filtered = startAfterMeetingDate == null
        ? all
        : all.where((m) => m.meetingDate.isAfter(startAfterMeetingDate)).toList();
    return filtered.take(limit).toList();
  }

  @override
  Future<List<Visit>> getVisits(String userId, {String? companyId}) async =>
      _readVisits(userId, companyId: companyId);

  @override
  Future<Visit> saveVisit(Visit visit) async {
    final all = _storage
        .readMapList(AppConstants.prefVisits)
        .map(Visit.fromMap)
        .toList();
    final idx = all.indexWhere((v) => v.id == visit.id);
    if (idx >= 0) {
      // Preserve immutable check-in GPS & timestamps if visit already exists
      final existing = all[idx];
      if (existing.verificationLocked) {
        all[idx] = visit.copyWith(
          latitude: existing.latitude,
          longitude: existing.longitude,
          accuracyMeters: existing.accuracyMeters,
          locationCapturedAt: existing.locationCapturedAt,
          checkInTime: existing.checkInTime,
          selfieStoragePath: existing.selfieStoragePath,
          selfieCapturedAt: existing.selfieCapturedAt,
        );
      } else {
        all[idx] = visit;
      }
    } else {
      all.add(visit);
    }
    await _storage.writeMapList(
      AppConstants.prefVisits,
      all.map((v) => v.toMap(includeLocalBase64: true)).toList(),
    );
    _visitsCtrl.add(all);
    return all.firstWhere((v) => v.id == visit.id);
  }

  @override
  Future<Visit> reviewVisit({
    required Visit visit,
    required UserProfile reviewer,
    required VisitVerificationStatus status,
    String note = '',
  }) async {
    if (!_permissions.canApproveVisits(reviewer)) {
      throw Exception('Only Managers or Admins can review visit verification.');
    }
    final now = DateTime.now();
    final updated = visit.copyWith(
      verificationStatus: status,
      reviewedByUserId: reviewer.userId,
      reviewedByName: reviewer.name,
      reviewedAt: now,
      reviewNote: note.trim(),
      updatedAt: now,
    );
    await saveVisit(updated);
    await addActivityLog(
      ActivityLog(
        id: 'log_rev_${now.millisecondsSinceEpoch}',
        userId: reviewer.userId,
        companyId: visit.effectiveCompanyId,
        actorName: reviewer.name,
        meetingId: visit.meetingId,
        actionTitle: 'Visit ${status.label}',
        note: note.isNotEmpty
            ? note
            : '${reviewer.name} marked visit verification as ${status.label}.',
        statusKey: status.key,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return updated;
  }

  @override
  Future<List<Followup>> getFollowups(
    String userId, {
    String? companyId,
  }) async =>
      _readFollowups(userId, companyId: companyId);

  @override
  Future<Followup> saveFollowup(Followup followup) async {
    final all = _storage
        .readMapList(AppConstants.prefFollowups)
        .map(Followup.fromMap)
        .toList();
    final idx = all.indexWhere((f) => f.id == followup.id);
    if (idx >= 0) {
      all[idx] = followup;
    } else {
      all.add(followup);
    }
    await _storage.writeMapList(
      AppConstants.prefFollowups,
      all.map((f) => f.toMap()).toList(),
    );
    _followupsCtrl.add(all);
    return followup;
  }

  @override
  Future<void> deleteFollowup(
    String userId,
    String followupId, {
    String? companyId,
  }) async {
    final all = _storage
        .readMapList(AppConstants.prefFollowups)
        .map(Followup.fromMap)
        .where((f) => f.id != followupId)
        .toList();
    await _storage.writeMapList(
      AppConstants.prefFollowups,
      all.map((f) => f.toMap()).toList(),
    );
    _followupsCtrl.add(all);
  }

  @override
  Future<AppNotification> saveNotification(AppNotification notification) async {
    final all = _storage
        .readMapList(AppConstants.prefNotifications)
        .map(AppNotification.fromMap)
        .toList();
    final idx = all.indexWhere((n) => n.id == notification.id);
    if (idx >= 0) {
      all[idx] = notification;
    } else {
      all.insert(0, notification);
    }
    await _storage.writeMapList(
      AppConstants.prefNotifications,
      all.map((n) => n.toMap()).toList(),
    );
    _notificationsCtrl.add(all);
    return notification;
  }

  @override
  Future<void> markNotificationRead(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    final all = _storage
        .readMapList(AppConstants.prefNotifications)
        .map(AppNotification.fromMap)
        .map(
          (n) => n.id == notificationId
              ? n.copyWith(isRead: true, updatedAt: DateTime.now())
              : n,
        )
        .toList();
    await _storage.writeMapList(
      AppConstants.prefNotifications,
      all.map((n) => n.toMap()).toList(),
    );
    _notificationsCtrl.add(all);
  }

  @override
  Future<void> markAllNotificationsRead(
    String userId, {
    String? companyId,
  }) async {
    final now = DateTime.now();
    final all = _storage
        .readMapList(AppConstants.prefNotifications)
        .map(AppNotification.fromMap)
        .map((n) => n.copyWith(isRead: true, updatedAt: now))
        .toList();
    await _storage.writeMapList(
      AppConstants.prefNotifications,
      all.map((n) => n.toMap()).toList(),
    );
    _notificationsCtrl.add(all);
  }

  @override
  Future<void> deleteNotification(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    final all = _storage
        .readMapList(AppConstants.prefNotifications)
        .map(AppNotification.fromMap)
        .where((n) => n.id != notificationId)
        .toList();
    await _storage.writeMapList(
      AppConstants.prefNotifications,
      all.map((n) => n.toMap()).toList(),
    );
    _notificationsCtrl.add(all);
  }

  @override
  Future<void> refreshNotifications() async {}

  @override
  Future<int> sendAdminAnnouncement({
    required UserProfile actor,
    required String title,
    required String body,
    List<String>? targetUserIds,
  }) async {
    if (!_permissions.canSendAnnouncements(actor)) {
      throw Exception('Only Admins or Super Admins can send announcements.');
    }
    final compId = actor.effectiveCompanyId;
    final recipients = targetUserIds ??
        _readEmployees(compId)
            .where((e) => e.isActive)
            .map((e) => e.userId)
            .toList();
    final now = DateTime.now();
    for (final uid in recipients) {
      await saveNotification(
        AppNotification(
          id: 'ann_${now.millisecondsSinceEpoch}_$uid',
          userId: uid,
          organizationId: compId,
          companyId: compId,
          title: title.trim(),
          body: body.trim(),
          type: AppNotificationType.adminAnnouncement,
          scheduledAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await addActivityLog(
      ActivityLog(
        id: 'log_ann_${now.millisecondsSinceEpoch}',
        userId: actor.userId,
        companyId: compId,
        actorName: actor.name,
        meetingId: '',
        actionTitle: 'Admin Announcement',
        note: '${title.trim()} (${recipients.length} recipients)',
        statusKey: 'announcement',
        createdAt: now,
        updatedAt: now,
      ),
    );
    return recipients.length;
  }

  @override
  Future<CalendarInvitation> saveCalendarInvitation(
      CalendarInvitation invitation) async {
    final all = _storage
        .readMapList(AppConstants.prefInvitations)
        .map(CalendarInvitation.fromMap)
        .toList();
    final idx = all.indexWhere((i) => i.id == invitation.id);
    if (idx >= 0) {
      all[idx] = invitation;
    } else {
      all.insert(0, invitation);
    }
    await _storage.writeMapList(
      AppConstants.prefInvitations,
      all.map((i) => i.toMap()).toList(),
    );
    _invitationsCtrl.add(all);
    return invitation;
  }

  @override
  Future<EmailLog> saveEmailLog(EmailLog log) async {
    final all = _storage
        .readMapList(AppConstants.prefEmailLogs)
        .map(EmailLog.fromMap)
        .toList()
      ..insert(0, log);
    await _storage.writeMapList(
      AppConstants.prefEmailLogs,
      all.map((l) => l.toMap()).toList(),
    );
    _emailLogsCtrl.add(all);
    return log;
  }

  @override
  Future<void> addActivityLog(ActivityLog log) async {
    final all = _storage
        .readMapList(AppConstants.prefActivityLogs)
        .map(ActivityLog.fromMap)
        .toList()
      ..insert(0, log);
    await _storage.writeMapList(
      AppConstants.prefActivityLogs,
      all.map((l) => l.toMap()).toList(),
    );
    _logsCtrl.add(all);
  }

  @override
  Future<AppSettings> getSettings(String userId) async => _readSettings(userId);

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final updated = settings.copyWith(updatedAt: DateTime.now());
    await _storage.writeMap(AppConstants.prefSettings, updated.toMap());
    _settingsCtrl.add(updated);
  }

  @override
  Future<String?> uploadAttachmentBytes({
    required String userId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    return null;
  }

  @override
  Future<String> uploadVisitSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.5);
    final path = 'users/$userId/visits/$visitId/selfie.jpg';
    _localSelfieCache[path] = bytes;
    onProgress?.call(1.0);
    return path;
  }

  @override
  Future<String> uploadVisitCheckOutSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.5);
    final path = companyId.isNotEmpty
        ? 'companies/$companyId/visits/$visitId/checkout_selfie.jpg'
        : 'users/$userId/visits/$visitId/checkout_selfie.jpg';
    _localSelfieCache[path] = bytes;
    onProgress?.call(1.0);
    return path;
  }

  @override
  Future<Uint8List?> loadPrivateStorageBytes(String storagePath) async {
    if (_localSelfieCache.containsKey(storagePath)) {
      return _localSelfieCache[storagePath];
    }
    final visits = _storage
        .readMapList(AppConstants.prefVisits)
        .map(Visit.fromMap)
        .toList();
    for (final v in visits) {
      if (v.selfieStoragePath == storagePath && v.selfieLocalBase64 != null) {
        return base64Decode(v.selfieLocalBase64!);
      }
      if (v.checkOutSelfieStoragePath == storagePath &&
          v.checkOutSelfieLocalBase64 != null) {
        return base64Decode(v.checkOutSelfieLocalBase64!);
      }
    }
    return null;
  }

  @override
  Future<void> restoreBackup({
    required String userId,
    String? companyId,
    required List<Client> clients,
    required List<Meeting> meetings,
    required List<Followup> followups,
  }) async {
    final compId = companyId ?? '';
    await _storage.writeMapList(
      AppConstants.prefClients,
      clients
          .map(
            (c) => c
                .copyWith(
                  userId: userId,
                  companyId: compId.isNotEmpty ? compId : c.companyId,
                  organizationId: compId.isNotEmpty ? compId : c.organizationId,
                )
                .toMap(),
          )
          .toList(),
    );
    await _storage.writeMapList(
      AppConstants.prefMeetings,
      meetings
          .map(
            (m) => m
                .copyWith(
                  userId: userId,
                  companyId: compId.isNotEmpty ? compId : m.companyId,
                  organizationId: compId.isNotEmpty ? compId : m.organizationId,
                )
                .toMap(),
          )
          .toList(),
    );
    await _storage.writeMapList(
      AppConstants.prefFollowups,
      followups
          .map(
            (f) => f
                .copyWith(
                  userId: userId,
                  companyId: compId.isNotEmpty ? compId : f.companyId,
                  organizationId: compId.isNotEmpty ? compId : f.organizationId,
                )
                .toMap(),
          )
          .toList(),
    );
    _clientsCtrl.add(_readClients(userId, companyId: companyId));
    _meetingsCtrl.add(_readMeetings(userId, companyId: companyId));
    _followupsCtrl.add(_readFollowups(userId, companyId: companyId));
  }
}
