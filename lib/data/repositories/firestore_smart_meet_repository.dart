import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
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

class FirestoreSmartMeetRepository implements SmartMeetRepository {
  FirestoreSmartMeetRepository(this._firestore, this._storage);

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final PermissionService _permissions = const PermissionService();

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _firestore.collection(name);

  CollectionReference<Map<String, dynamic>> _companySub(
    String companyId,
    String subcollection,
  ) => _firestore
      .collection(AppConstants.colCompanies)
      .doc(companyId)
      .collection(subcollection);

  Future<T> _withRetry<T>(Future<T> Function() op) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        return await op();
      } on FirebaseException catch (e) {
        final transient =
            e.code == 'unavailable' || e.code == 'deadline-exceeded';
        if (!transient || attempt == 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    return op();
  }

  Stream<List<T>> _combineUniqueStreams<T>(
    List<Stream<List<T>>> streams,
    String Function(T item) idOf,
    int Function(T a, T b) sortBy,
  ) {
    if (streams.isEmpty) return Stream.value(const []);
    if (streams.length == 1) {
      return streams.first.map((items) => [...items]..sort(sortBy));
    }
    return Stream<List<T>>.multi((controller) {
      final latest = List<List<T>>.generate(streams.length, (_) => []);
      final subs = <StreamSubscription<List<T>>>[];

      void emit() {
        final map = <String, T>{};
        for (final list in latest) {
          for (final item in list) {
            map[idOf(item)] = item;
          }
        }
        final merged = map.values.toList()..sort(sortBy);
        if (!controller.isClosed) {
          controller.add(merged);
        }
      }

      for (var i = 0; i < streams.length; i++) {
        subs.add(
          streams[i].listen((items) {
            latest[i] = items;
            emit();
          }, onError: controller.addError),
        );
      }

      controller.onCancel = () async {
        for (final s in subs) {
          await s.cancel();
        }
      };
    });
  }

  @override
  Stream<UserProfile?> watchUserProfile(String userId) {
    final profileRef = _col(AppConstants.colUsers).doc(userId);
    if (kDebugMode) debugPrint('[AUTH] profile listen path=${profileRef.path}');
    return profileRef
        .snapshots()
        .handleError((Object error) {
          if (kDebugMode && error is FirebaseException) {
            debugPrint(
              '[AUTH] profile listen path=${profileRef.path} code=${error.code}',
            );
          }
          throw error;
        })
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return UserProfile.fromMap(doc.data()!);
        });
  }

  @override
  Stream<Company?> watchCompany(String companyId) {
    if (companyId.isEmpty) return Stream.value(null);
    return _col(AppConstants.colCompanies)
        .doc(companyId)
        .snapshots()
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return Company.fromMap(doc.data()!);
        });
  }

  @override
  Future<Company> saveCompany(Company company) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _withRetry(
      () => _col(AppConstants.colCompanies).doc(company.id).set({
        ...company.toMap(),
        'updatedAt': nowIso,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
    await _col(AppConstants.colOrganizations).doc(company.id).set({
      'id': company.id,
      'name': company.name,
      'ownerUserId': company.ownerUserId,
      'updatedAt': nowIso,
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return company;
  }

  @override
  Stream<List<EmployeeRecord>> watchEmployees(
    String companyId, {
    UserProfile? actor,
  }) {
    if (companyId.isEmpty) return Stream.value(const []);
    final col = _companySub(companyId, AppConstants.colEmployees);
    Query<Map<String, dynamic>> query = col;

    if (actor != null) {
      if (actor.role == UserRole.employee) {
        query = col.where('userId', isEqualTo: actor.userId);
      } else if (actor.role == UserRole.manager) {
        if (actor.teamId.isNotEmpty) {
          return _combineUniqueStreams<EmployeeRecord>(
            [
              col
                  .where('teamId', isEqualTo: actor.teamId)
                  .snapshots()
                  .map(
                    (s) => s.docs
                        .map((d) => EmployeeRecord.fromMap(d.data()))
                        .toList(),
                  ),
              col
                  .where('managerId', isEqualTo: actor.userId)
                  .snapshots()
                  .map(
                    (s) => s.docs
                        .map((d) => EmployeeRecord.fromMap(d.data()))
                        .toList(),
                  ),
            ],
            (e) => e.userId,
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        }
        query = col.where('managerId', isEqualTo: actor.userId);
      }
    }

    return query.snapshots().map((snap) {
      final list =
          snap.docs.map((d) => EmployeeRecord.fromMap(d.data())).toList()..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
      return list;
    });
  }

  @override
  Future<EmployeeRecord> saveEmployee(EmployeeRecord employee) async {
    await _withRetry(
      () => _companySub(employee.companyId, AppConstants.colEmployees)
          .doc(employee.userId)
          .set({
            ...employee.toMap(),
            'serverUpdatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)),
    );
    return employee;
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
    throw Exception(
      'Direct employee password creation is only available in NestJS REST mode; use Employee Invitation in Firebase mode.',
    );
  }

  @override
  Stream<List<TeamRecord>> watchTeams(String companyId) {
    if (companyId.isEmpty) return Stream.value(const []);
    return _companySub(companyId, AppConstants.colTeams).snapshots().map((
      snap,
    ) {
      final list = snap.docs.map((d) => TeamRecord.fromMap(d.data())).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  @override
  Future<TeamRecord> saveTeam(TeamRecord team) async {
    await _withRetry(
      () => _companySub(team.companyId, AppConstants.colTeams).doc(team.id).set(
        {...team.toMap(), 'serverUpdatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      ),
    );
    return team;
  }

  @override
  Future<void> deleteTeam(String companyId, String teamId) async {
    await _companySub(companyId, AppConstants.colTeams).doc(teamId).delete();
  }

  @override
  Stream<List<EmployeeInvitation>> watchEmployeeInvitations(String companyId) {
    if (companyId.isEmpty) return Stream.value(const []);
    return _companySub(companyId, AppConstants.colInvitations).snapshots().map((
      snap,
    ) {
      final list =
          snap.docs.map((d) => EmployeeInvitation.fromMap(d.data())).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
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
        'Access denied: ${actor.role.label} cannot assign ${role.label}.',
      );
    }
    final callable = FirebaseFunctions.instance.httpsCallable(
      'createEmployeeInvitation',
    );
    final result = await callable.call<Map<String, dynamic>>({
      'companyId': company.id,
      'email': email.trim().toLowerCase(),
      'name': name.trim(),
      'phone': phone.trim(),
      'designation': designation.trim().isNotEmpty
          ? designation.trim()
          : 'Sales Executive',
      'role': role.key,
      'teamId': teamId,
      'managerId': managerId,
    });
    final data = Map<String, dynamic>.from(result.data);
    final rawInv = data['invitation'];
    final invMap = rawInv is Map
        ? Map<String, dynamic>.from(rawInv)
        : Map<String, dynamic>.from(data);
    return EmployeeInvitation.fromMap(invMap)
        .copyWith(plainToken: data['inviteCode']?.toString());
  }

  @override
  Future<UserProfile> acceptEmployeeInvitation({
    required UserProfile user,
    required String inviteToken,
  }) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'acceptEmployeeInvitation',
    );
    final result = await callable.call<Map<String, dynamic>>({
      'inviteToken': inviteToken.trim(),
    });
    final data = Map<String, dynamic>.from(result.data);
    final updatedProfile = user.copyWith(
      companyId: data['companyId']?.toString() ?? user.companyId,
      organizationId: data['companyId']?.toString() ?? user.organizationId,
      companyName: data['companyName']?.toString() ?? user.companyName,
      organizationName:
          data['companyName']?.toString() ?? user.organizationName,
      role: UserRole.fromKey(data['role']?.toString()),
      orgRole: UserRole.fromKey(data['role']?.toString()).toOrgRole(),
      roleTitle: data['designation']?.toString() ?? user.roleTitle,
      teamId: data['teamId']?.toString() ?? user.teamId,
      managerId: data['managerId']?.toString() ?? user.managerId,
      isActive: true,
      joinedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    return updatedProfile;
  }

  @override
  Stream<Organization?> watchOrganization(String organizationId) {
    if (organizationId.isEmpty) return Stream.value(null);
    return _col(AppConstants.colOrganizations)
        .doc(organizationId)
        .snapshots()
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return Organization.fromMap(doc.data()!);
        });
  }

  @override
  Stream<List<TeamMember>> watchTeamMembers(String organizationId) {
    if (organizationId.isEmpty) return Stream.value(const []);
    return _col(AppConstants.colOrganizations)
        .doc(organizationId)
        .collection('members')
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => TeamMember.fromMap(d.data())).toList(),
        );
  }

  @override
  Future<void> saveTeamMember(TeamMember member) async {
    await _withRetry(
      () => _col(AppConstants.colOrganizations)
          .doc(member.organizationId)
          .collection('members')
          .doc(member.userId)
          .set({
            ...member.toMap(),
            'serverUpdatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)),
    );
  }

  @override
  Future<List<Meeting>> fetchMeetingsPage(
    String userId, {
    String? companyId,
    int limit = 15,
    DateTime? startAfterMeetingDate,
  }) async {
    Query<Map<String, dynamic>> query =
        (companyId != null && companyId.isNotEmpty)
        ? _companySub(
            companyId,
            AppConstants.colMeetings,
          ).orderBy('meetingDate').limit(limit)
        : _col(AppConstants.colMeetings)
              .where('userId', isEqualTo: userId)
              .orderBy('meetingDate')
              .limit(limit);
    if (startAfterMeetingDate != null) {
      query = query.startAfter([startAfterMeetingDate.toIso8601String()]);
    }
    final snap = await _withRetry(() => query.get());
    return snap.docs.map((d) => Meeting.fromMap(d.data())).toList();
  }

  @override
  Stream<List<Client>> watchClients(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final compId = companyId ?? actor?.effectiveCompanyId ?? '';
    if (compId.isNotEmpty) {
      final col = _companySub(compId, AppConstants.colClients);
      if (actor != null && actor.role == UserRole.employee) {
        return _combineUniqueStreams<Client>(
          [
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Client.fromMap(d.data())).toList(),
                ),
            col
                .where('assignedToUserId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Client.fromMap(d.data())).toList(),
                ),
          ],
          (c) => c.id,
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      }
      if (actor != null &&
          actor.role == UserRole.manager &&
          actor.teamId.isNotEmpty) {
        return _combineUniqueStreams<Client>(
          [
            col
                .where('teamId', isEqualTo: actor.teamId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Client.fromMap(d.data())).toList(),
                ),
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Client.fromMap(d.data())).toList(),
                ),
          ],
          (c) => c.id,
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      }
      return col.snapshots().map((snap) {
        final list = snap.docs.map((d) => Client.fromMap(d.data())).toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        return list;
      });
    }

    return _col(
      AppConstants.colClients,
    ).where('userId', isEqualTo: userId).snapshots().map((snap) {
      final list = snap.docs.map((d) => Client.fromMap(d.data())).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  @override
  Stream<List<Meeting>> watchMeetings(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final compId = companyId ?? actor?.effectiveCompanyId ?? '';
    if (compId.isNotEmpty) {
      final col = _companySub(compId, AppConstants.colMeetings);
      if (actor != null && actor.role == UserRole.employee) {
        return _combineUniqueStreams<Meeting>(
          [
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Meeting.fromMap(d.data())).toList(),
                ),
            col
                .where('assignedToUserId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Meeting.fromMap(d.data())).toList(),
                ),
          ],
          (m) => m.id,
          (a, b) => a.startDateTime.compareTo(b.startDateTime),
        );
      }
      if (actor != null &&
          actor.role == UserRole.manager &&
          actor.teamId.isNotEmpty) {
        return _combineUniqueStreams<Meeting>(
          [
            col
                .where('teamId', isEqualTo: actor.teamId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Meeting.fromMap(d.data())).toList(),
                ),
            col
                .where('managerId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Meeting.fromMap(d.data())).toList(),
                ),
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Meeting.fromMap(d.data())).toList(),
                ),
          ],
          (m) => m.id,
          (a, b) => a.startDateTime.compareTo(b.startDateTime),
        );
      }
      return col.snapshots().map((snap) {
        final list = snap.docs.map((d) => Meeting.fromMap(d.data())).toList()
          ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
        return list;
      });
    }

    return _col(AppConstants.colMeetings)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) => Meeting.fromMap(d.data())).toList()
            ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
          return list;
        });
  }

  @override
  Stream<List<Visit>> watchVisits(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final compId = companyId ?? actor?.effectiveCompanyId ?? '';
    if (compId.isNotEmpty) {
      final col = _companySub(compId, AppConstants.colVisits);
      if (actor != null && actor.role == UserRole.employee) {
        return _combineUniqueStreams<Visit>(
          [
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Visit.fromMap(d.data())).toList(),
                ),
            col
                .where('employeeId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Visit.fromMap(d.data())).toList(),
                ),
          ],
          (v) => v.id,
          (a, b) => b.checkInTime.compareTo(a.checkInTime),
        );
      }
      if (actor != null &&
          actor.role == UserRole.manager &&
          actor.teamId.isNotEmpty) {
        return _combineUniqueStreams<Visit>(
          [
            col
                .where('teamId', isEqualTo: actor.teamId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Visit.fromMap(d.data())).toList(),
                ),
            col
                .where('managerId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Visit.fromMap(d.data())).toList(),
                ),
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Visit.fromMap(d.data())).toList(),
                ),
          ],
          (v) => v.id,
          (a, b) => b.checkInTime.compareTo(a.checkInTime),
        );
      }
      return col.snapshots().map((snap) {
        final list = snap.docs.map((d) => Visit.fromMap(d.data())).toList()
          ..sort((a, b) => b.checkInTime.compareTo(a.checkInTime));
        return list;
      });
    }

    return _col(AppConstants.colVisits)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) => Visit.fromMap(d.data())).toList()
            ..sort((a, b) => b.checkInTime.compareTo(a.checkInTime));
          return list;
        });
  }

  @override
  Stream<List<Followup>> watchFollowups(
    String userId, {
    String? companyId,
    UserProfile? actor,
  }) {
    final compId = companyId ?? actor?.effectiveCompanyId ?? '';
    if (compId.isNotEmpty) {
      final col = _companySub(compId, AppConstants.colFollowups);
      if (actor != null && actor.role == UserRole.employee) {
        return _combineUniqueStreams<Followup>(
          [
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Followup.fromMap(d.data())).toList(),
                ),
            col
                .where('assignedToUserId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Followup.fromMap(d.data())).toList(),
                ),
          ],
          (f) => f.id,
          (a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime),
        );
      }
      if (actor != null &&
          actor.role == UserRole.manager &&
          actor.teamId.isNotEmpty) {
        return _combineUniqueStreams<Followup>(
          [
            col
                .where('teamId', isEqualTo: actor.teamId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Followup.fromMap(d.data())).toList(),
                ),
            col
                .where('userId', isEqualTo: actor.userId)
                .snapshots()
                .map(
                  (s) => s.docs.map((d) => Followup.fromMap(d.data())).toList(),
                ),
          ],
          (f) => f.id,
          (a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime),
        );
      }
      return col.snapshots().map((snap) {
        final list = snap.docs.map((d) => Followup.fromMap(d.data())).toList()
          ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));
        return list;
      });
    }

    return _col(
      AppConstants.colFollowups,
    ).where('userId', isEqualTo: userId).snapshots().map((snap) {
      final list = snap.docs.map((d) => Followup.fromMap(d.data())).toList()
        ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));
      return list;
    });
  }

  @override
  Stream<List<AppNotification>> watchNotifications(
    String userId, {
    String? companyId,
  }) {
    if (companyId != null && companyId.isNotEmpty) {
      final col = _companySub(companyId, AppConstants.colNotifications);
      return _combineUniqueStreams<AppNotification>(
        [
          col
              .where('userId', isEqualTo: userId)
              .snapshots()
              .map(
                (snap) => snap.docs
                    .map((d) => AppNotification.fromMap(d.data()))
                    .toList(),
              ),
          col
              .where('recipientId', isEqualTo: userId)
              .snapshots()
              .map(
                (snap) => snap.docs
                    .map((d) => AppNotification.fromMap(d.data()))
                    .toList(),
              ),
        ],
        (n) => n.id,
        (a, b) => b.createdAt.compareTo(a.createdAt),
      );
    }
    return _col(AppConstants.colNotifications)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snap) {
          final list =
              snap.docs.map((d) => AppNotification.fromMap(d.data())).toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<CalendarInvitation>> watchCalendarInvitations(String userId) {
    return _col(
      AppConstants.colCalendarInvitations,
    ).where('userId', isEqualTo: userId).snapshots().map((snap) {
      final list =
          snap.docs.map((d) => CalendarInvitation.fromMap(d.data())).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  @override
  Stream<List<EmailLog>> watchEmailLogs(String userId) {
    return _col(AppConstants.colEmailLogs)
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) => EmailLog.fromMap(d.data())).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<ActivityLog>> watchActivityLogs(
    String userId, {
    String? companyId,
    String? meetingId,
  }) {
    if (companyId != null && companyId.isNotEmpty) {
      Query<Map<String, dynamic>> query = _companySub(
        companyId,
        AppConstants.colActivityLogs,
      );
      if (meetingId != null) {
        query = query.where('meetingId', isEqualTo: meetingId);
      }
      return query.snapshots().map((snap) {
        final list =
            snap.docs.map((d) => ActivityLog.fromMap(d.data())).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });
    }

    Query<Map<String, dynamic>> query = _col(AppConstants.colActivityLogs)
        .where('userId', isEqualTo: userId);
    if (meetingId != null) {
      query = query.where('meetingId', isEqualTo: meetingId);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs.map((d) => ActivityLog.fromMap(d.data())).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<AppSettings> watchSettings(String userId) {
    return _col(AppConstants.colSettings).doc(userId).snapshots().map((doc) {
      if (doc.exists && doc.data() != null) {
        return AppSettings.fromMap(doc.data()!);
      }
      final now = DateTime.now();
      return AppSettings(
        id: userId,
        userId: userId,
        createdAt: now,
        updatedAt: now,
      );
    });
  }

  @override
  Future<List<Client>> getClients(String userId, {String? companyId}) async {
    final snap = (companyId != null && companyId.isNotEmpty)
        ? await _companySub(companyId, AppConstants.colClients).get()
        : await _col(AppConstants.colClients)
              .where('userId', isEqualTo: userId)
              .get();
    return snap.docs.map((d) => Client.fromMap(d.data())).toList();
  }

  @override
  Future<Client> saveClient(Client client) async {
    final payload = {
      ...client.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    final compId = client.effectiveCompanyId;
    if (compId.isNotEmpty) {
      await _companySub(
        compId,
        AppConstants.colClients,
      ).doc(client.id).set(payload, SetOptions(merge: true));
    }
    await _col(AppConstants.colClients)
        .doc(client.id)
        .set(payload, SetOptions(merge: true));
    return client;
  }

  @override
  Future<void> deleteClient(
    String userId,
    String clientId, {
    String? companyId,
  }) async {
    if (companyId != null && companyId.isNotEmpty) {
      await _companySub(
        companyId,
        AppConstants.colClients,
      ).doc(clientId).delete();
    }
    await _col(AppConstants.colClients).doc(clientId).delete();
  }

  @override
  Future<void> mergeClients({
    required String userId,
    String? companyId,
    required Client primaryClient,
    required Client duplicateClient,
  }) async {
    final effComp = companyId ?? primaryClient.effectiveCompanyId;
    final batch = _firestore.batch();
    batch.set(
      _col(AppConstants.colClients).doc(primaryClient.id),
      primaryClient.toMap(),
    );
    batch.delete(_col(AppConstants.colClients).doc(duplicateClient.id));
    if (effComp.isNotEmpty) {
      batch.set(
        _companySub(effComp, AppConstants.colClients).doc(primaryClient.id),
        primaryClient.toMap(),
      );
      batch.delete(
        _companySub(effComp, AppConstants.colClients).doc(duplicateClient.id),
      );
    }

    final meetings = await _col(AppConstants.colMeetings)
        .where('userId', isEqualTo: userId)
        .where('clientId', isEqualTo: duplicateClient.id)
        .get();
    for (final doc in meetings.docs) {
      batch.update(doc.reference, {
        'clientId': primaryClient.id,
        'clientName': primaryClient.name,
        'businessName': primaryClient.businessName,
        'mobile': primaryClient.mobile,
      });
      if (effComp.isNotEmpty) {
        batch.set(_companySub(effComp, AppConstants.colMeetings).doc(doc.id), {
          'clientId': primaryClient.id,
          'clientName': primaryClient.name,
          'businessName': primaryClient.businessName,
          'mobile': primaryClient.mobile,
        }, SetOptions(merge: true));
      }
    }

    final followups = await _col(AppConstants.colFollowups)
        .where('userId', isEqualTo: userId)
        .where('clientId', isEqualTo: duplicateClient.id)
        .get();
    for (final doc in followups.docs) {
      batch.update(doc.reference, {
        'clientId': primaryClient.id,
        'clientName': primaryClient.name,
        'businessName': primaryClient.businessName,
        'mobile': primaryClient.mobile,
      });
      if (effComp.isNotEmpty) {
        batch.set(_companySub(effComp, AppConstants.colFollowups).doc(doc.id), {
          'clientId': primaryClient.id,
          'clientName': primaryClient.name,
          'businessName': primaryClient.businessName,
          'mobile': primaryClient.mobile,
        }, SetOptions(merge: true));
      }
    }

    await batch.commit();
  }

  @override
  Future<List<Meeting>> getMeetings(String userId, {String? companyId}) async {
    final snap = (companyId != null && companyId.isNotEmpty)
        ? await _companySub(companyId, AppConstants.colMeetings).get()
        : await _col(AppConstants.colMeetings)
              .where('userId', isEqualTo: userId)
              .get();
    return snap.docs.map((d) => Meeting.fromMap(d.data())).toList();
  }

  @override
  Future<Meeting> saveMeeting(Meeting meeting) async {
    final payload = {
      ...meeting.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    final compId = meeting.effectiveCompanyId;
    if (compId.isNotEmpty) {
      await _withRetry(
        () => _companySub(
          compId,
          AppConstants.colMeetings,
        ).doc(meeting.id).set(payload, SetOptions(merge: true)),
      );
    }
    await _withRetry(
      () =>
          _col(AppConstants.colMeetings)
              .doc(meeting.id)
              .set(payload, SetOptions(merge: true)),
    );

    for (final rem in meeting.reminders) {
      final remStatus = (meeting.status.isClosed || rem.cancelled)
          ? 'cancelled'
          : (rem.triggered ? 'sent' : 'scheduled');
      await _withRetry(
        () =>
            _col(AppConstants.colReminders).doc('${meeting.id}_${rem.id}').set({
              ...rem.toMap(),
              'id': '${meeting.id}_${rem.id}',
              'userId': meeting.userId,
              'organizationId': compId,
              'companyId': compId,
              'meetingId': meeting.id,
              'clientId': meeting.clientId,
              'scheduledAt': rem.effectiveTriggerTime.toUtc().toIso8601String(),
              'status': remStatus,
              'notificationType': meeting.meetingType.isVisit
                  ? AppNotificationType.visitReminder.key
                  : AppNotificationType.meetingReminder.key,
              'retryCount': 0,
              'createdAt': meeting.createdAt.toUtc().toIso8601String(),
              'updatedAt': DateTime.now().toUtc().toIso8601String(),
            }, SetOptions(merge: true)),
      );
    }

    return meeting;
  }

  @override
  Future<void> deleteMeeting(
    String userId,
    String meetingId, {
    String? companyId,
  }) async {
    if (companyId != null && companyId.isNotEmpty) {
      await _companySub(
        companyId,
        AppConstants.colMeetings,
      ).doc(meetingId).delete();
    }
    await _col(AppConstants.colMeetings).doc(meetingId).delete();
  }

  @override
  Future<List<Visit>> getVisits(String userId, {String? companyId}) async {
    final snap = (companyId != null && companyId.isNotEmpty)
        ? await _companySub(companyId, AppConstants.colVisits).get()
        : await _col(AppConstants.colVisits)
              .where('userId', isEqualTo: userId)
              .get();
    return snap.docs.map((d) => Visit.fromMap(d.data())).toList();
  }

  @override
  Future<Visit> saveVisit(Visit visit) async {
    final payload = {
      ...visit.toMap(includeLocalBase64: false),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    final compId = visit.effectiveCompanyId;
    if (compId.isNotEmpty) {
      await _companySub(
        compId,
        AppConstants.colVisits,
      ).doc(visit.id).set(payload, SetOptions(merge: true));
    }
    await _col(AppConstants.colVisits)
        .doc(visit.id)
        .set(payload, SetOptions(merge: true));
    return visit;
  }

  @override
  Future<Visit> reviewVisit({
    required Visit visit,
    required UserProfile reviewer,
    required VisitVerificationStatus status,
    String note = '',
  }) async {
    if (!_permissions.canApproveVisits(reviewer)) {
      throw Exception('Only Managers or Admins can review visits.');
    }
    final now = DateTime.now();
    final compId = visit.effectiveCompanyId;
    final patch = {
      'verificationStatus': status.key,
      'reviewedByUserId': reviewer.userId,
      'reviewedByName': reviewer.name,
      'reviewedAt': now.toUtc().toIso8601String(),
      'reviewNote': note.trim(),
      'updatedAt': now.toUtc().toIso8601String(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    if (compId.isNotEmpty) {
      await _companySub(
        compId,
        AppConstants.colVisits,
      ).doc(visit.id).update(patch);
    }
    await _col(AppConstants.colVisits)
        .doc(visit.id)
        .set(patch, SetOptions(merge: true));

    await addActivityLog(
      ActivityLog(
        id: 'log_rev_${now.millisecondsSinceEpoch}',
        userId: reviewer.userId,
        companyId: compId,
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

    return visit.copyWith(
      verificationStatus: status,
      reviewedByUserId: reviewer.userId,
      reviewedByName: reviewer.name,
      reviewedAt: now,
      reviewNote: note.trim(),
      updatedAt: now,
    );
  }

  @override
  Future<List<Followup>> getFollowups(
    String userId, {
    String? companyId,
  }) async {
    final snap = (companyId != null && companyId.isNotEmpty)
        ? await _companySub(companyId, AppConstants.colFollowups).get()
        : await _col(AppConstants.colFollowups)
              .where('userId', isEqualTo: userId)
              .get();
    return snap.docs.map((d) => Followup.fromMap(d.data())).toList();
  }

  @override
  Future<Followup> saveFollowup(Followup followup) async {
    final payload = {
      ...followup.toMap(),
      if (followup.status.isActive) 'reminderDispatched': false,
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    final compId = followup.effectiveCompanyId;
    if (compId.isNotEmpty) {
      await _companySub(
        compId,
        AppConstants.colFollowups,
      ).doc(followup.id).set(payload, SetOptions(merge: true));
    }
    await _col(AppConstants.colFollowups)
        .doc(followup.id)
        .set(payload, SetOptions(merge: true));
    return followup;
  }

  @override
  Future<void> deleteFollowup(
    String userId,
    String followupId, {
    String? companyId,
  }) async {
    if (companyId != null && companyId.isNotEmpty) {
      await _companySub(
        companyId,
        AppConstants.colFollowups,
      ).doc(followupId).delete();
    }
    await _col(AppConstants.colFollowups).doc(followupId).delete();
  }

  @override
  Future<AppNotification> saveNotification(AppNotification notification) async {
    final payload = {
      ...notification.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    final compId = notification.companyId.isNotEmpty
        ? notification.companyId
        : notification.organizationId;
    if (compId.isNotEmpty) {
      await _companySub(
        compId,
        AppConstants.colNotifications,
      ).doc(notification.id).set(payload, SetOptions(merge: true));
    }
    await _col(AppConstants.colNotifications)
        .doc(notification.id)
        .set(payload, SetOptions(merge: true));
    return notification;
  }

  @override
  Future<void> markNotificationRead(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    final patch = {
      'isRead': true,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    if (companyId != null && companyId.isNotEmpty) {
      await _companySub(
        companyId,
        AppConstants.colNotifications,
      ).doc(notificationId).set(patch, SetOptions(merge: true));
    }
    await _col(AppConstants.colNotifications)
        .doc(notificationId)
        .set(patch, SetOptions(merge: true));
  }

  @override
  Future<void> markAllNotificationsRead(
    String userId, {
    String? companyId,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final batch = _firestore.batch();
    if (companyId != null && companyId.isNotEmpty) {
      final compSnap =
          await _companySub(companyId, AppConstants.colNotifications)
              .where('userId', isEqualTo: userId)
              .where('isRead', isEqualTo: false)
              .get();
      for (final doc in compSnap.docs) {
        batch.update(doc.reference, {'isRead': true, 'updatedAt': now});
      }
    }
    final rootSnap = await _col(AppConstants.colNotifications)
        .where('userId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .get();
    for (final doc in rootSnap.docs) {
      batch.update(doc.reference, {'isRead': true, 'updatedAt': now});
    }
    await batch.commit();
  }

  @override
  Future<void> deleteNotification(
    String userId,
    String notificationId, {
    String? companyId,
  }) async {
    if (companyId != null && companyId.isNotEmpty) {
      await _companySub(
        companyId,
        AppConstants.colNotifications,
      ).doc(notificationId).delete();
    }
    await _col(AppConstants.colNotifications).doc(notificationId).delete();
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
    final callable = FirebaseFunctions.instance.httpsCallable(
      'sendAdminAnnouncement',
    );
    final result = await callable.call<Map<String, dynamic>>({
      'companyId': actor.effectiveCompanyId,
      'title': title.trim(),
      'body': body.trim(),
      'targetUserIds': ?targetUserIds,
    });
    return (result.data['recipientCount'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<CalendarInvitation> saveCalendarInvitation(
    CalendarInvitation invitation,
  ) async {
    await _col(AppConstants.colCalendarInvitations).doc(invitation.id).set({
      ...invitation.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return invitation;
  }

  @override
  Future<EmailLog> saveEmailLog(EmailLog log) async {
    await _col(AppConstants.colEmailLogs).doc(log.id).set({
      ...log.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return log;
  }

  @override
  Future<void> addActivityLog(ActivityLog log) async {
    final payload = {
      ...log.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    };
    if (log.companyId.isNotEmpty) {
      await _companySub(
        log.companyId,
        AppConstants.colActivityLogs,
      ).doc(log.id).set(payload);
    }
    await _col(AppConstants.colActivityLogs).doc(log.id).set(payload);
  }

  @override
  Future<AppSettings> getSettings(String userId) async {
    final doc = await _col(AppConstants.colSettings).doc(userId).get();
    if (doc.exists && doc.data() != null) {
      return AppSettings.fromMap(doc.data()!);
    }
    final now = DateTime.now();
    return AppSettings(
      id: userId,
      userId: userId,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _col(AppConstants.colSettings).doc(settings.userId).set({
      ...settings.toMap(),
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<String?> uploadAttachmentBytes({
    required String userId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final path = 'users/$userId/meetings/$meetingId/$fileName';
    final ref = _storage.ref().child(path);
    await ref.putData(bytes);
    await _col(AppConstants.colAttachments).add({
      'id': '${meetingId}_$fileName',
      'userId': userId,
      'meetingId': meetingId,
      'name': fileName,
      'storagePath': path,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    return path;
  }

  Future<String> _uploadSelfieAtPath(
    String path,
    Uint8List bytes,
    void Function(double progress)? onProgress,
  ) async {
    final ref = _storage.ref().child(path);
    final task = ref.putData(
      bytes,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    final sub = task.snapshotEvents.listen((snap) {
      if (snap.totalBytes > 0) {
        onProgress?.call(snap.bytesTransferred / snap.totalBytes);
      }
    });
    try {
      await task;
    } finally {
      await sub.cancel();
    }
    return path;
  }

  @override
  Future<String> uploadVisitSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    final path = companyId.isNotEmpty
        ? 'companies/$companyId/visits/$visitId/checkin_selfie.jpg'
        : 'users/$userId/visits/$visitId/selfie.jpg';
    return _uploadSelfieAtPath(path, bytes, onProgress);
  }

  @override
  Future<String> uploadVisitCheckOutSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  }) async {
    final path = companyId.isNotEmpty
        ? 'companies/$companyId/visits/$visitId/checkout_selfie.jpg'
        : 'users/$userId/visits/$visitId/checkout_selfie.jpg';
    return _uploadSelfieAtPath(path, bytes, onProgress);
  }

  @override
  Future<Uint8List?> loadPrivateStorageBytes(String storagePath) async {
    if (storagePath.isEmpty) return null;
    try {
      return await _storage.ref().child(storagePath).getData(8 * 1024 * 1024);
    } catch (_) {
      return null;
    }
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
    final ops =
        <
          MapEntry<
            DocumentReference<Map<String, dynamic>>,
            Map<String, dynamic>
          >
        >[];

    for (final c in clients) {
      final item = c.copyWith(
        userId: userId,
        companyId: compId.isNotEmpty ? compId : c.companyId,
        organizationId: compId.isNotEmpty ? compId : c.organizationId,
      );
      ops.add(
        MapEntry(_col(AppConstants.colClients).doc(item.id), item.toMap()),
      );
      if (compId.isNotEmpty) {
        ops.add(
          MapEntry(
            _companySub(compId, AppConstants.colClients).doc(item.id),
            item.toMap(),
          ),
        );
      }
    }

    for (final m in meetings) {
      final item = m.copyWith(
        userId: userId,
        companyId: compId.isNotEmpty ? compId : m.companyId,
        organizationId: compId.isNotEmpty ? compId : m.organizationId,
      );
      ops.add(
        MapEntry(_col(AppConstants.colMeetings).doc(item.id), item.toMap()),
      );
      if (compId.isNotEmpty) {
        ops.add(
          MapEntry(
            _companySub(compId, AppConstants.colMeetings).doc(item.id),
            item.toMap(),
          ),
        );
      }
    }

    for (final f in followups) {
      final item = f.copyWith(
        userId: userId,
        companyId: compId.isNotEmpty ? compId : f.companyId,
        organizationId: compId.isNotEmpty ? compId : f.organizationId,
      );
      ops.add(
        MapEntry(_col(AppConstants.colFollowups).doc(item.id), item.toMap()),
      );
      if (compId.isNotEmpty) {
        ops.add(
          MapEntry(
            _companySub(compId, AppConstants.colFollowups).doc(item.id),
            item.toMap(),
          ),
        );
      }
    }

    const chunkSize = 400;
    for (var i = 0; i < ops.length; i += chunkSize) {
      final batch = _firestore.batch();
      final slice = ops.sublist(i, (i + chunkSize).clamp(0, ops.length));
      for (final entry in slice) {
        batch.set(entry.key, entry.value);
      }
      await batch.commit();
    }
  }
}
