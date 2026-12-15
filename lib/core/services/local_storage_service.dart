import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';
import '../../data/models/company.dart';
import '../../data/models/enums.dart';
import '../../data/models/user_profile.dart';

class LocalStorageService {
  LocalStorageService(this._prefs);

  final SharedPreferences _prefs;

  static Future<LocalStorageService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return LocalStorageService(prefs);
  }

  List<Map<String, dynamic>> readMapList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> writeMapList(
    String key,
    List<Map<String, dynamic>> items,
  ) async {
    await _prefs.setString(key, jsonEncode(items));
  }

  Map<String, dynamic>? readMap(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> writeMap(String key, Map<String, dynamic>? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, jsonEncode(value));
    }
  }

  Future<void> clearAllUserData() async {
    await _prefs.remove(AppConstants.prefClients);
    await _prefs.remove(AppConstants.prefMeetings);
    await _prefs.remove(AppConstants.prefFollowups);
    await _prefs.remove(AppConstants.prefNotifications);
    await _prefs.remove(AppConstants.prefActivityLogs);
  }

  Future<void> ensureDemoCompanySeeded(String userId) async {
    final compId = 'org_$userId';
    final companies = readMapList(AppConstants.prefCompanies);
    final now = DateTime.now();
    if (companies.isEmpty) {
      await writeMapList(AppConstants.prefCompanies, [
        Company(
          id: compId,
          name:
              (readMap(AppConstants.prefUser)?['organizationName']
                  as String?) ??
              'Local Workspace',
          ownerUserId: userId,
          industry: '',
          acceptableGpsAccuracyMeters:
              AppConstants.defaultAcceptableGpsAccuracyMeters,
          requireCheckoutSelfie: true,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      ]);
    }
    final employees = readMapList(AppConstants.prefEmployees);
    if (employees.isEmpty) {
      final userMap = readMap(AppConstants.prefUser);
      final owner = userMap != null ? UserProfile.fromMap(userMap) : null;
      await writeMapList(AppConstants.prefEmployees, [
        EmployeeRecord(
          id: userId,
          companyId: compId,
          userId: userId,
          name: owner?.name ?? 'Local User',
          email: owner?.email ?? '',
          phone: owner?.phone ?? '',
          designation: 'Company Owner',
          role: UserRole.superAdmin,
          teamId: '',
          isActive: true,
          joinedAt: now,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      ]);
    }
  }

  Future<UserProfile> ensureDemoUser() async {
    final existing = readMap(AppConstants.prefUser);
    if (existing != null) {
      return UserProfile.fromMap(existing);
    }
    final now = DateTime.now();
    final userId = 'local_${const Uuid().v4()}';
    final user = UserProfile(
      id: userId,
      userId: userId,
      name: 'Local User',
      email: '',
      phone: '',
      companyName: 'Local Workspace',
      roleTitle: 'Company Owner',
      companyId: 'org_$userId',
      organizationId: 'org_$userId',
      organizationName: 'Local Workspace',
      role: UserRole.superAdmin,
      orgRole: OrgRole.owner,
      teamId: '',
      joinedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await writeMap(AppConstants.prefUser, user.toMap());
    return user;
  }
}
