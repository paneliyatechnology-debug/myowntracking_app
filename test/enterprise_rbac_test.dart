import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_own_follow/app.dart';
import 'package:my_own_follow/core/constants/app_constants.dart';
import 'package:my_own_follow/core/services/export_service.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/services/permission_service.dart';
import 'package:my_own_follow/core/services/reminder_engine.dart';
import 'package:my_own_follow/core/services/rest_api_client.dart';
import 'package:my_own_follow/core/theme/app_theme.dart';
import 'package:my_own_follow/data/models/app_notification.dart';
import 'package:my_own_follow/data/models/client.dart';
import 'package:my_own_follow/data/models/company.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/models/followup.dart';
import 'package:my_own_follow/data/models/meeting.dart';
import 'package:my_own_follow/data/models/user_profile.dart';
import 'package:my_own_follow/data/models/visit.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/auth_repository.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';
import 'package:my_own_follow/data/repositories/rest_auth_repository.dart';
import 'package:my_own_follow/data/repositories/rest_smart_meet_repository.dart';
import 'package:my_own_follow/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:my_own_follow/features/admin/presentation/employees_screen.dart';
import 'package:my_own_follow/features/admin/presentation/visit_verification_screen.dart';
import 'package:my_own_follow/features/authentication/presentation/auth_screen.dart';
import 'package:my_own_follow/features/dashboard/presentation/dashboard_screen.dart';
import 'package:my_own_follow/features/meetings/presentation/meeting_form_screen.dart';
import 'package:my_own_follow/features/meetings/presentation/meeting_history_screen.dart';
import 'package:my_own_follow/features/more/presentation/more_screen.dart';
import 'package:my_own_follow/features/profile/presentation/profile_screen.dart';
import 'package:my_own_follow/features/reports/presentation/reports_screen.dart';
import 'package:my_own_follow/features/settings/presentation/settings_screen.dart';
import 'package:my_own_follow/features/visits/presentation/visit_history_screen.dart';

class _FakeGoogleAuthAdapter implements GoogleAuthAdapter {
  @override
  Future<GoogleCredentialBundle> signIn({bool selectAccount = false}) async {
    return const GoogleCredentialBundle(
      idToken: 'fake_google_id_token',
      displayName: 'Jaydeep Patel',
      email: 'jaydeep@acme.test',
      photoUrl: 'https://example.com/avatar.png',
    );
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.now();

  UserProfile makeUser({
    required String id,
    required String companyId,
    required UserRole role,
    String email = 'user@company.test',
    String teamId = '',
    String managerId = '',
    bool isActive = true,
  }) {
    return UserProfile(
      id: id,
      userId: id,
      name: 'User $id',
      email: email,
      companyId: companyId,
      organizationId: companyId,
      companyName: 'Company $companyId',
      role: role,
      orgRole: role.toOrgRole(),
      teamId: teamId,
      managerId: managerId,
      isActive: isActive,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('PermissionService & RBAC escalation guards', () {
    const perms = PermissionService();
    final superAdmin =
        makeUser(id: 'u_super', companyId: 'comp_a', role: UserRole.superAdmin);
    final admin =
        makeUser(id: 'u_admin', companyId: 'comp_a', role: UserRole.admin);
    final manager = makeUser(
      id: 'u_mgr',
      companyId: 'comp_a',
      role: UserRole.manager,
      teamId: 'team_1',
    );
    final emp1 = makeUser(
      id: 'u_emp1',
      companyId: 'comp_a',
      role: UserRole.employee,
      teamId: 'team_1',
      managerId: 'u_mgr',
    );
    final empOtherTeam = makeUser(
      id: 'u_emp2',
      companyId: 'comp_a',
      role: UserRole.employee,
      teamId: 'team_2',
      managerId: 'u_mgr_other',
    );
    final otherCompanyAdmin =
        makeUser(id: 'u_other', companyId: 'comp_b', role: UserRole.superAdmin);

    test('role assignment enforces privilege ceiling', () {
      expect(perms.canAssignRole(superAdmin, UserRole.admin), isTrue);
      expect(perms.canAssignRole(superAdmin, UserRole.manager), isTrue);
      expect(perms.canAssignRole(superAdmin, UserRole.employee), isTrue);
      expect(perms.canAssignRole(superAdmin, UserRole.superAdmin), isFalse);

      // Admin cannot promote anyone to Admin or Super Admin
      expect(perms.canAssignRole(admin, UserRole.superAdmin), isFalse);
      expect(perms.canAssignRole(admin, UserRole.admin), isFalse);
      expect(perms.canAssignRole(admin, UserRole.manager), isTrue);
      expect(perms.canAssignRole(admin, UserRole.employee), isTrue);

      // Manager & Employee cannot assign any roles
      expect(perms.canAssignRole(manager, UserRole.employee), isFalse);
      expect(perms.canAssignRole(emp1, UserRole.employee), isFalse);
      expect(perms.canAssignRole(emp1, UserRole.admin), isFalse);
    });

    test('company & team scoping isolates visits across companies and teams',
        () {
      final emp1Visit = Visit(
        id: 'vis_1',
        visitId: 'vis_1',
        userId: emp1.userId,
        employeeId: emp1.userId,
        employeeName: emp1.name,
        companyId: 'comp_a',
        organizationId: 'comp_a',
        teamId: 'team_1',
        managerId: 'u_mgr',
        meetingId: 'mtg_1',
        clientId: 'cli_1',
        clientName: 'Patel Traders',
        selfieStoragePath: 'companies/comp_a/visits/vis_1/checkin.jpg',
        selfieCapturedAt: now,
        latitude: 23.02,
        longitude: 72.57,
        accuracyMeters: 15,
        locationCapturedAt: now,
        checkInTime: now,
        createdAt: now,
        updatedAt: now,
      );

      final otherTeamVisit = emp1Visit.copyWith(
        id: 'vis_2',
        visitId: 'vis_2',
        userId: empOtherTeam.userId,
        employeeId: empOtherTeam.userId,
        teamId: 'team_2',
        managerId: 'u_mgr_other',
      );

      expect(perms.canViewVisit(superAdmin, emp1Visit), isTrue);
      expect(perms.canViewVisit(admin, otherTeamVisit), isTrue);
      expect(
        perms.canViewVisit(
          manager,
          emp1Visit,
          managedTeamMemberIds: {emp1.userId},
        ),
        isTrue,
      );
      expect(
        perms.canViewVisit(
          manager,
          otherTeamVisit,
          managedTeamMemberIds: {emp1.userId},
        ),
        isFalse,
      );
      expect(perms.canViewVisit(emp1, emp1Visit), isTrue);
      expect(perms.canViewVisit(emp1, otherTeamVisit), isFalse);
      expect(perms.canViewVisit(otherCompanyAdmin, emp1Visit), isFalse);
    });
  });

  group('Multi-tenant repository, invitations & verified visit workflow', () {
    late LocalStorageService storage;
    late LocalSmartMeetRepository repo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
      repo = LocalSmartMeetRepository(storage);
    });

    test('company isolation & invitation lifecycle prevents duplicates/escalation',
        () async {
      final owner = makeUser(
        id: 'u_owner_a',
        companyId: 'comp_a',
        role: UserRole.superAdmin,
        email: 'owner@compa.com',
      );
      final companyA = Company(
        id: 'comp_a',
        name: 'Company A Pvt Ltd',
        ownerUserId: owner.userId,
        createdAt: now,
        updatedAt: now,
      );
      await repo.saveCompany(companyA);
      await storage.writeMap(AppConstants.prefUser, owner.toMap());

      final invite = await repo.createEmployeeInvitation(
        company: companyA,
        actor: owner,
        email: 'sales@compa.com',
        name: 'Riya Shah',
        phone: '+919876543210',
        role: UserRole.manager,
      );

      expect(invite.plainToken, isNotNull);
      expect(invite.tokenHash, isNotEmpty);

      // Duplicate pending invitation must fail
      await expectLater(
        () => repo.createEmployeeInvitation(
          company: companyA,
          actor: owner,
          email: 'sales@compa.com',
          name: 'Riya Shah',
          role: UserRole.employee,
        ),
        throwsException,
      );

      // Email mismatch blocked on accept
      final wrongUser = makeUser(
        id: 'u_wrong',
        companyId: 'comp_personal',
        role: UserRole.employee,
        email: 'someoneelse@compa.com',
      );
      await expectLater(
        () => repo.acceptEmployeeInvitation(
          user: wrongUser,
          inviteToken: invite.plainToken!,
        ),
        throwsException,
      );

      // Matching email accepts cleanly and attaches user to comp_a with manager role
      final newUser = makeUser(
        id: 'u_riya',
        companyId: 'comp_personal',
        role: UserRole.employee,
        email: 'sales@compa.com',
      );
      final accepted = await repo.acceptEmployeeInvitation(
        user: newUser,
        inviteToken: invite.plainToken!,
      );
      expect(accepted.companyId, 'comp_a');
      expect(accepted.role, UserRole.manager);
      expect(accepted.name, 'Riya Shah');

      // Same token cannot be reused
      await expectLater(
        () => repo.acceptEmployeeInvitation(
          user: newUser,
          inviteToken: invite.plainToken!,
        ),
        throwsException,
      );

      // Cross-company isolation check on clients
      await repo.saveClient(
        Client(
          id: 'cli_a',
          userId: owner.userId,
          companyId: 'comp_a',
          organizationId: 'comp_a',
          name: 'Client A',
          mobile: '9999900001',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await repo.saveClient(
        Client(
          id: 'cli_b',
          userId: 'u_owner_b',
          companyId: 'comp_b',
          organizationId: 'comp_b',
          name: 'Client B',
          mobile: '9999900002',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final compAClients =
          await repo.getClients(owner.userId, companyId: 'comp_a');
      expect(compAClients.map((c) => c.id), equals(['cli_a']));
    });

    test('locked visit preserves check-in GPS & reviewVisit enforces role',
        () async {
      final manager = makeUser(
        id: 'u_mgr_v',
        companyId: 'comp_v',
        role: UserRole.manager,
      );
      final employee = makeUser(
        id: 'u_emp_v',
        companyId: 'comp_v',
        role: UserRole.employee,
        managerId: 'u_mgr_v',
      );

      final path = await repo.uploadVisitSelfie(
        userId: employee.userId,
        companyId: 'comp_v',
        visitId: 'vis_lock',
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      expect(path, contains('vis_lock'));

      final initial = Visit(
        id: 'vis_lock',
        visitId: 'vis_lock',
        userId: employee.userId,
        employeeId: employee.userId,
        employeeName: employee.name,
        companyId: 'comp_v',
        organizationId: 'comp_v',
        meetingId: 'mtg_v1',
        clientId: 'cli_v1',
        clientName: 'Patel Electronics',
        selfieStoragePath: path,
        selfieCapturedAt: now,
        latitude: 23.0225,
        longitude: 72.5714,
        accuracyMeters: 18.0,
        locationCapturedAt: now,
        checkInTime: now,
        verificationStatus: VisitVerificationStatus.verified,
        verificationLocked: true,
        createdAt: now,
        updatedAt: now,
      );
      await repo.saveVisit(initial);

      // Attempted tamper on latitude while locked must preserve original latitude
      final tampered = await repo.saveVisit(
        initial.copyWith(latitude: 19.0760, accuracyMeters: 1.0),
      );
      expect(tampered.latitude, closeTo(23.0225, 0.0001));
      expect(tampered.accuracyMeters, closeTo(18.0, 0.0001));

      // Employee cannot approve their own visit
      await expectLater(
        () => repo.reviewVisit(
          visit: tampered,
          reviewer: employee,
          status: VisitVerificationStatus.approved,
        ),
        throwsException,
      );

      // Manager can approve visit
      final reviewed = await repo.reviewVisit(
        visit: tampered,
        reviewer: manager,
        status: VisitVerificationStatus.approved,
        note: 'Verified on site',
      );
      expect(reviewed.verificationStatus, VisitVerificationStatus.approved);
      expect(reviewed.reviewedByUserId, manager.userId);
    });
  });

  group('RestApiClient & RestAuthRepository (mock http.Client)', () {
    late LocalStorageService storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
    });

    test('login, Google OAuth exchange & automatic 401 token refresh work',
        () async {
      var refreshCalls = 0;
      var protectedCalls = 0;

      final mockClient = MockClient((req) async {
        if (req.url.path.endsWith('/auth/login')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['companyCode'], 'ACME01');
          return http.Response(
            jsonEncode({
              'accessToken': 'acc_login_1',
              'refreshToken': 'ref_login_1',
              'user': {
                'id': 'usr_nest_emp',
                'email': 'emp@acme.test',
                'fullName': 'Amit Shah',
                'companyId': 'comp_nest_1',
                'companyName': 'Acme Pvt Ltd',
                'companyCode': 'ACME01',
                'role': 'EMPLOYEE',
                'isActive': true,
              },
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/auth/google')) {
          return http.Response(
            jsonEncode({
              'accessToken': 'acc_1',
              'refreshToken': 'ref_1',
              'user': {
                'id': 'usr_nest_1',
                'email': 'jaydeep@acme.test',
                'fullName': 'Jaydeep Patel',
                'companyId': 'comp_nest_1',
                'companyName': 'Acme Pvt Ltd',
                'role': 'SUPER_ADMIN',
                'isActive': true,
              },
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return http.Response(
            jsonEncode({
              'accessToken': 'acc_2',
              'refreshToken': 'ref_2',
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/companies/me')) {
          protectedCalls++;
          if (req.headers['Authorization'] == 'Bearer acc_1') {
            return http.Response(jsonEncode({'message': 'Expired'}), 401);
          }
          return http.Response(
            jsonEncode({'id': 'comp_nest_1', 'name': 'Acme Pvt Ltd'}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final api = RestApiClient(storage, httpClient: mockClient);
      final authRepo = RestAuthRepository(
        api,
        storage,
        googleAdapter: _FakeGoogleAuthAdapter(),
      );

      final emailSignedIn = await authRepo.signInWithEmail(
        'emp@acme.test',
        'Emp@1234',
        companyCode: 'acme01',
      );
      expect(emailSignedIn.companyCode, 'ACME01');
      expect(emailSignedIn.role, UserRole.employee);

      final signedIn = await authRepo.signInWithGoogle();
      expect(signedIn.userId, 'usr_nest_1');
      expect(signedIn.companyId, 'comp_nest_1');
      expect(signedIn.role, UserRole.superAdmin);
      expect(api.accessToken, 'acc_1');

      // Calling protected endpoint triggers 401 -> single refresh -> retry with acc_2
      final compRes = await api.get('/companies/me') as Map<String, dynamic>;
      expect(compRes['name'], 'Acme Pvt Ltd');
      expect(refreshCalls, 1);
      expect(protectedCalls, 2);
      expect(api.accessToken, 'acc_2');
      expect(api.refreshToken, 'ref_2');
    });
  });

  group('Mobile 320px responsive layout & overflow smoke tests', () {
    late LocalStorageService storage;
    late LocalSmartMeetRepository repo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
      repo = LocalSmartMeetRepository(storage);
    });

    Future<void> pumpAt320(
      WidgetTester tester,
      Widget screen, {
      required UserProfile actor,
    }) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final company = Company(
        id: actor.effectiveCompanyId,
        name: actor.companyName,
        ownerUserId: actor.userId,
        createdAt: now,
        updatedAt: now,
      );
      final employees = [
        EmployeeRecord(
          id: actor.userId,
          companyId: actor.effectiveCompanyId,
          userId: actor.userId,
          name: actor.name,
          email: actor.email,
          role: actor.role,
          joinedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final clients = [
        Client(
          id: 'c1',
          userId: actor.userId,
          companyId: actor.effectiveCompanyId,
          name: 'A Very Long Client Name That Must Ellipsize Cleanly',
          businessName: 'Long Business Enterprise Private Limited',
          mobile: '9876543210',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final meetings = [
        Meeting(
          id: 'm1',
          userId: actor.userId,
          companyId: actor.effectiveCompanyId,
          clientId: 'c1',
          clientName: 'Long Client Name',
          businessName: 'Long Business Name',
          mobile: '9876543210',
          meetingDate: now,
          startTime: '10:30',
          meetingType: EntryType.shopVisit,
          status: MeetingStatus.scheduled,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final visits = [
        Visit(
          id: 'v1',
          visitId: 'v1',
          userId: actor.userId,
          employeeId: actor.userId,
          employeeName: 'Very Long Employee Name For Small Phone Width',
          companyId: actor.effectiveCompanyId,
          meetingId: 'm1',
          clientId: 'c1',
          clientName: 'Very Long Client Name For Small Phone Width',
          businessName: 'Long Business Enterprise',
          selfieStoragePath: 'companies/comp_1/visits/v1/checkin.jpg',
          selfieCapturedAt: now,
          latitude: 23.02,
          longitude: 72.57,
          accuracyMeters: 16,
          locationCapturedAt: now,
          checkInTime: now,
          verificationStatus: VisitVerificationStatus.verified,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            currentUserStreamProvider.overrideWith((_) => Stream.value(actor)),
            currentUserIdProvider.overrideWithValue(actor.userId),
            currentCompanyProvider.overrideWith((_) => Stream.value(company)),
            employeesProvider.overrideWith((_) => Stream.value(employees)),
            teamsProvider.overrideWith((_) => Stream.value(const <TeamRecord>[])),
            employeeInvitationsProvider
                .overrideWith((_) => Stream.value(const <EmployeeInvitation>[])),
            clientsProvider.overrideWith((_) => Stream.value(clients)),
            meetingsProvider.overrideWith((_) => Stream.value(meetings)),
            visitsProvider.overrideWith((_) => Stream.value(visits)),
            followupsProvider.overrideWith((_) => Stream.value(const <Followup>[])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: screen,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    final adminActor = makeUser(
      id: 'u_qa_admin',
      companyId: 'comp_qa',
      role: UserRole.superAdmin,
      email: 'admin@qa.test',
    ).copyWith(companyCode: 'QA-01');

    testWidgets('AdminDashboardScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const AdminDashboardScreen(), actor: adminActor);
      expect(find.text('Super Admin Console'), findsOneWidget);
    });

    testWidgets('EmployeesScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const EmployeesScreen(), actor: adminActor);
      expect(find.text('Employees & Invitations'), findsOneWidget);
    });

    testWidgets('VisitVerificationScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const VisitVerificationScreen(), actor: adminActor);
      expect(find.text('Visit Verification Queue'), findsOneWidget);
    });

    testWidgets('MeetingHistoryScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const MeetingHistoryScreen(), actor: adminActor);
      expect(find.text('History'), findsOneWidget);
    });

    testWidgets('VisitHistoryScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const VisitHistoryScreen(), actor: adminActor);
      expect(find.text('Visit History'), findsOneWidget);
    });

    testWidgets('ReportsScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const ReportsScreen(), actor: adminActor);
      expect(find.text('Reports & Analytics'), findsOneWidget);
    });

    testWidgets('SettingsScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const SettingsScreen(), actor: adminActor);
      expect(find.text('Settings'), findsOneWidget);
      await tester.ensureVisible(find.text('Test Notification'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Send'), findsOneWidget);
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('MeetingFormScreen renders cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const MeetingFormScreen(), actor: adminActor);
      expect(find.text('New Follow-up'), findsOneWidget);
    });

    testWidgets('ProfileScreen & MoreScreen display Company Code cleanly at 320px width',
        (tester) async {
      await pumpAt320(tester, const ProfileScreen(), actor: adminActor);
      expect(find.textContaining('QA-01'), findsOneWidget);

      await pumpAt320(tester, const MoreScreen(), actor: adminActor);
      expect(find.textContaining('QA-01'), findsOneWidget);
    });

    testWidgets('AuthScreen enforces Company Code and hides Google/self-signup in REST mode',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            smartMeetRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AuthScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Company Code *'), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Create Account'), findsNothing);
      expect(find.text('Quick Start Workspace'), findsNothing);
    });

    testWidgets(
      'Regression: Auth -> Shell navigation -> Quick Create -> Add Employee dialog -> Logout has zero _dependents/controller errors',
      (tester) async {
        tester.view.physicalSize = const Size(390 * 2, 844 * 2);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final testStorage = await LocalStorageService.create();
        final notif = NotificationService();
        final nowIso = DateTime.now().toIso8601String();

        final mockClient = MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/auth/login')) {
            return http.Response(
              jsonEncode({
                'accessToken': 'acc_1',
                'refreshToken': 'ref_1',
                'user': {
                  'id': 'u_admin',
                  'email': 'jaydeep@patel.test',
                  'fullName': 'Jaydeep Patel',
                  'companyId': 'comp_1',
                  'companyName': 'Patel Traders',
                  'companyCode': 'PAT-1234',
                  'role': 'SUPER_ADMIN',
                  'isActive': true,
                },
              }),
              200,
            );
          }
          if (path.endsWith('/auth/logout')) {
            return http.Response(jsonEncode({'ok': true}), 200);
          }
          if (path.endsWith('/auth/me')) {
            return http.Response(
              jsonEncode({
                'id': 'u_admin',
                'email': 'jaydeep@patel.test',
                'fullName': 'Jaydeep Patel',
                'companyId': 'comp_1',
                'companyName': 'Patel Traders',
                'companyCode': 'PAT-1234',
                'role': 'SUPER_ADMIN',
                'isActive': true,
              }),
              200,
            );
          }
          if (path.endsWith('/companies/current') || path.endsWith('/companies')) {
            return http.Response(
              jsonEncode({
                'id': 'comp_1',
                'name': 'Patel Traders',
                'companyCode': 'PAT-1234',
                'ownerUserId': 'u_admin',
              }),
              200,
            );
          }
          if (path.endsWith('/companies/employees') && req.method == 'POST') {
            return http.Response(
              jsonEncode({
                'employee': {
                  'id': 'u_emp2',
                  'userId': 'u_emp2',
                  'name': 'Karan Shah',
                  'email': 'karan@patel.test',
                  'role': 'EMPLOYEE',
                  'isActive': true,
                },
                'companyCode': 'PAT-1234',
                'emailSent': true,
              }),
              201,
            );
          }
          if (path.endsWith('/meetings') && req.method == 'POST') {
            return http.Response(
              jsonEncode({
                'id': 'm_2',
                'userId': 'u_admin',
                'companyId': 'comp_1',
                'clientId': 'c_1',
                'clientName': 'Amit Patel',
                'businessName': 'Patel Corp',
                'mobile': '9876500000',
                'meetingDate': nowIso,
                'startTime': '11:00',
                'meetingType': 'MEETING',
                'status': 'SCHEDULED',
                'priority': 'MEDIUM',
                'createdAt': nowIso,
                'updatedAt': nowIso,
              }),
              201,
            );
          }
          return http.Response(jsonEncode({'items': []}), 200);
        });

        final api = RestApiClient(testStorage, httpClient: mockClient);
        final authRepo = RestAuthRepository(api, testStorage);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(testStorage),
              notificationServiceProvider.overrideWithValue(notif),
              restApiClientProvider.overrideWithValue(api),
              restAuthRepositoryProvider.overrideWithValue(authRepo),
              authRepositoryProvider.overrideWithValue(authRepo),
            ],
            child: const SmartMeetApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).at(0), 'PAT-1234');
        await tester.enterText(find.byType(TextFormField).at(1), 'jaydeep@patel.test');
        await tester.enterText(find.byType(TextFormField).at(2), 'Pass@1234');
        await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
        await tester.pumpAndSettle();

        for (final tab in ['Calendar', 'Clients', 'Follow-ups', 'More', 'Home', 'Visits', 'Home']) {
          await tester.tap(find.text(tab).first);
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('New Visit'), findsOneWidget);
        expect(find.text('New Follow-up'), findsOneWidget);
        expect(find.text('New Meeting'), findsNothing);
        await tester.tap(find.text('New Follow-up'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Client / Visitor Name *'),
          'Amit Patel',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Mobile Number (Optional)'),
          '9876500000',
        );
        await tester.tap(find.text('Save Follow-up'));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();

        await tester.tap(find.text('More').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Employees & Invitations'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Employee'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), 'Karan Shah');
        await tester.enterText(find.byType(TextField).at(1), 'karan@patel.test');
        await tester.enterText(find.byType(TextField).at(2), 'Pass@1234');
        await tester.tap(find.text('Create & Email'));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(LucideIcons.arrowLeft));
        await tester.pumpAndSettle();

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Logout'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Logout'));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Sign In'), findsWidgets);

        // Invite activation is intentionally not exposed on the login screen.
        expect(find.text('Activate with Invite Code'), findsNothing);
      },
    );

    test('RestAuthRepository.claimInvite activates pending invite and signs user in',
        () async {
      SharedPreferences.setMockInitialValues({});
      final testStorage = await LocalStorageService.create();
      final mockClient = MockClient((req) async {
        expect(req.url.path.endsWith('/auth/claim-invite'), isTrue);
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['inviteToken'], 'SM-6EB07F3B');
        expect(body['password'], 'Jatin@123');
        return http.Response(
          jsonEncode({
            'accessToken': 'acc_jatin',
            'refreshToken': 'ref_jatin',
            'user': {
              'id': 'u_jatin',
              'email': 'jatin@jk.test',
              'fullName': 'Jatin Patel',
              'companyId': 'comp_jk',
              'companyName': 'JK',
              'companyCode': 'JK-1234',
              'role': 'EMPLOYEE',
              'isActive': true,
            },
          }),
          200,
        );
      });
      final api = RestApiClient(testStorage, httpClient: mockClient);
      final repo = RestAuthRepository(api, testStorage);
      final user = await repo.claimInvite(
        inviteToken: 'sm-6eb07f3b',
        password: 'Jatin@123',
        fullName: 'Jatin Patel',
      );
      expect(user.email, 'jatin@jk.test');
      expect(user.companyCode, 'JK-1234');
      expect(user.role, UserRole.employee);
    });
  });

  group('Manager notifications, role-scoped reports & compact REST payloads',
      () {
    test(
        'NotificationService handles visitId payloads & AppNotification preserves visitId',
        () {
      expect(
        NotificationService.payloadFromMessageData({
          'visitId': 'vis_991',
          'meetingId': 'mtg_1',
        }),
        'visit:vis_991',
      );
      expect(
        NotificationService.channelIdForTypeKey('visit_approval'),
        AppConstants.androidChannelVisitsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('followup_created'),
        AppConstants.androidChannelFollowupsId,
      );

      final notif = AppNotification(
        id: 'n_1',
        userId: 'mgr_1',
        companyId: 'comp_1',
        title: 'Approve Visit: Rahul',
        body: 'Check photo & GPS',
        type: AppNotificationType.visitCompleted,
        visitId: 'vis_991',
        meetingId: 'mtg_1',
        scheduledAt: now,
        createdAt: now,
        updatedAt: now,
      );
      final roundTrip = AppNotification.fromMap(notif.toMap());
      expect(roundTrip.visitId, 'vis_991');
      expect(roundTrip.meetingId, 'mtg_1');
    });

    test('Staff createFollowup notifies immediate manager head', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final repo = LocalSmartMeetRepository(storage);
      final staff = makeUser(
        id: 'u_staff',
        companyId: 'comp_1',
        role: UserRole.employee,
        managerId: 'u_head',
      );
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue(staff.userId),
          currentUserStreamProvider.overrideWith((_) => Stream.value(staff)),
          employeesProvider.overrideWith((_) => Stream.value(const [])),
          teamsProvider.overrideWith((_) => Stream.value(const <TeamRecord>[])),
        ],
      );
      addTearDown(container.dispose);

      container.listen(currentUserStreamProvider, (_, _) {});
      container.listen(employeesProvider, (_, _) {});
      container.listen(teamsProvider, (_, _) {});
      await container.read(currentUserStreamProvider.future);
      await container.read(smartMeetControllerProvider).createFollowup(
            meetingId: 'mtg_1',
            clientId: 'c_1',
            clientName: 'Patel Traders',
            businessName: 'Patel Store',
            date: now.add(const Duration(days: 1)),
            time: '11:00',
            description: 'Demo follow-up',
            enableReminder: false,
          );

      final headNotifs = await repo
          .watchNotifications('u_head', companyId: 'comp_1')
          .first;
      expect(
        headNotifs.any(
          (n) =>
              n.userId == 'u_head' &&
              n.title.contains('Check Follow-up') &&
              n.title.contains('Patel Store'),
        ),
        isTrue,
      );
    });

    test('RestSmartMeetRepository uses valid standard query params for visits, notifications & activity logs',
        () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final requestedPaths = <Uri>[];
      final mockClient = MockClient((req) async {
        requestedPaths.add(req.url);
        return http.Response(jsonEncode({'items': []}), 200);
      });
      final api = RestApiClient(storage, httpClient: mockClient);
      final repo = RestSmartMeetRepository(api, storage);

      await repo.getVisits('u_1');
      await repo.watchNotifications('u_1').first;
      await repo.watchActivityLogs('u_1').first;

      expect(requestedPaths[0].path.endsWith('/visits'), isTrue);
      expect(requestedPaths[0].queryParameters['limit'], '100');
      expect(requestedPaths[0].queryParameters.containsKey('compact'), isFalse);
      expect(requestedPaths[1].path.endsWith('/notifications'), isTrue);
      expect(requestedPaths[1].queryParameters['limit'], '100');
      expect(requestedPaths[1].queryParameters.containsKey('compact'), isFalse);
      expect(requestedPaths[2].path.endsWith('/companies/activity-logs'), isTrue);
      expect(requestedPaths[2].queryParameters, isEmpty);
    });

    test(
        'RestSmartMeetRepository.saveNotification posts manager alert and ReminderEngine raises local alert on new staff visit',
        () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final postBodies = <Map<String, dynamic>>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'POST' && req.url.path.endsWith('/notifications')) {
          postBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({'id': 'srv_n1'}), 201);
        }
        return http.Response(jsonEncode({'items': []}), 200);
      });
      final api = RestApiClient(storage, httpClient: mockClient);
      final repo = RestSmartMeetRepository(api, storage);

      final headNotif = AppNotification(
        id: 'visit_head_v1_u_admin',
        userId: 'u_admin',
        companyId: 'comp_1',
        title: 'Approve Visit: Ravi · Shop A',
        body: 'Check photo, GPS & approve visit.',
        type: AppNotificationType.visitCompleted,
        visitId: 'v1',
        meetingId: 'm1',
        scheduledAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await repo.saveNotification(headNotif);
      expect(postBodies.length, 1);
      expect(postBodies[0]['userId'], 'u_admin');
      expect(postBodies[0]['data']['visitId'], 'v1');

      final admin = makeUser(
        id: 'u_admin',
        companyId: 'comp_1',
        role: UserRole.admin,
      );
      final engine = ReminderEngine(
        repository: repo,
        notificationService: NotificationService(),
      );
      // Seed baseline empty visits
      await engine.handleIncomingStaffVisits(admin, const []);
      // Staff submits a new visit
      final staffVisit = Visit(
        id: 'vis_staff_99',
        visitId: 'vis_staff_99',
        userId: 'u_emp',
        employeeId: 'u_emp',
        employeeName: 'Rahul Mehta',
        companyId: 'comp_1',
        meetingId: 'm_99',
        clientId: 'c_99',
        clientName: 'Patel Mart',
        businessName: 'Patel Super Mart',
        selfieStoragePath: 'p',
        selfieCapturedAt: now,
        latitude: 23.0,
        longitude: 72.5,
        accuracyMeters: 12,
        locationCapturedAt: now,
        checkInTime: now,
        visitStatus: VisitStatus.completed,
        verificationStatus: VisitVerificationStatus.verified,
        notes: 'Order confirmed',
        createdAt: now,
        updatedAt: now,
      );
      await engine.handleIncomingStaffVisits(admin, [staffVisit]);

      final adminNotifs = await repo.watchNotifications('u_admin').first;
      expect(
        adminNotifs.any(
          (n) =>
              n.visitId == 'vis_staff_99' &&
              n.title.contains('Approve Visit: Rahul Mehta') &&
              n.title.contains('Patel Super Mart'),
        ),
        isTrue,
      );

      // Staff edits the visit notes -> manager receives Visit Edited alert
      await engine.handleIncomingStaffVisits(admin, [
        staffVisit.copyWith(notes: 'Order confirmed + payment tomorrow'),
      ]);
      final afterEditNotifs = await repo.watchNotifications('u_admin').first;
      expect(
        afterEditNotifs.any(
          (n) =>
              n.visitId == 'vis_staff_99' &&
              n.title.contains('Visit Edited: Rahul Mehta'),
        ),
        isTrue,
      );

      // Staff changes follow-up status -> manager receives status update alert
      final fup = Followup(
        id: 'fup_staff_1',
        userId: 'u_emp',
        companyId: 'comp_1',
        meetingId: 'm_99',
        clientId: 'c_99',
        clientName: 'Patel Mart',
        businessName: 'Patel Super Mart',
        followupDate: now.add(const Duration(days: 1)),
        followupTime: '11:00',
        followupType: EntryType.followup,
        description: 'Collect PO',
        status: FollowupStatus.scheduled,
        createdAt: now,
        updatedAt: now,
      );
      await engine.handleIncomingStaffFollowups(admin, [fup]);
      await engine.handleIncomingStaffFollowups(admin, [
        fup.copyWith(status: FollowupStatus.completed),
      ]);
      final fupNotifs = await repo.watchNotifications('u_admin').first;
      expect(
        fupNotifs.any(
          (n) =>
              n.followupId == 'fup_staff_1' &&
              n.title.contains('Follow-up Completed: Patel Super Mart'),
        ),
        isTrue,
      );
    });

    testWidgets(
        'DashboardScheduleSorter & DashboardScreen order Next Up -> Missed (priority) -> Done/Past for both Staff and Admin',
        (tester) async {
      final refNow = DateTime(now.year, now.month, now.day, 14, 0);
      Meeting makeMtg({
        required String id,
        required String client,
        required String start,
        MeetingPriority priority = MeetingPriority.medium,
        MeetingStatus status = MeetingStatus.scheduled,
      }) =>
          Meeting(
            id: id,
            userId: 'u_emp',
            companyId: 'comp_d',
            clientId: 'c_$id',
            clientName: client,
            businessName: client,
            mobile: '9876543210',
            meetingDate: DateTime(now.year, now.month, now.day),
            startTime: start,
            meetingType: EntryType.shopVisit,
            priority: priority,
            status: status,
            createdAt: refNow,
            updatedAt: refNow,
          );

      final items = [
        makeMtg(
          id: 'done_am',
          client: 'Done Morning Shop',
          start: '09:00',
          status: MeetingStatus.completed,
        ),
        makeMtg(
          id: 'missed_low',
          client: 'Missed Low Shop',
          start: '12:00',
          priority: MeetingPriority.low,
        ),
        makeMtg(
          id: 'missed_high',
          client: 'Missed Urgent Shop',
          start: '11:00',
          priority: MeetingPriority.urgent,
        ),
        makeMtg(
          id: 'next_later',
          client: 'Next Later Shop',
          start: '16:30',
          priority: MeetingPriority.low,
        ),
        makeMtg(
          id: 'next_soon_low',
          client: 'Next Soon Low',
          start: '15:00',
          priority: MeetingPriority.low,
        ),
        makeMtg(
          id: 'next_soon_high',
          client: 'Next Soon High',
          start: '15:00',
          priority: MeetingPriority.high,
        ),
      ];

      final smartOrder = DashboardScheduleSorter.sortAndFilter(
        items,
        now: refNow,
        filter: ScheduleFilter.smart,
      );
      expect(
        smartOrder.map((m) => m.id).toList(),
        [
          'next_soon_high',
          'next_soon_low',
          'next_later',
          'missed_high',
          'missed_low',
          'done_am',
        ],
      );

      expect(
        DashboardScheduleSorter.sortAndFilter(
          items,
          now: refNow,
          filter: ScheduleFilter.nextUp,
        ).map((m) => m.id).toList(),
        ['next_soon_high', 'next_soon_low', 'next_later'],
      );
      expect(
        DashboardScheduleSorter.sortAndFilter(
          items,
          now: refNow,
          filter: ScheduleFilter.missed,
        ).map((m) => m.id).toList(),
        ['missed_high', 'missed_low'],
      );

      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final repo = LocalSmartMeetRepository(storage);
      final staff = makeUser(
        id: 'u_emp',
        companyId: 'comp_d',
        role: UserRole.employee,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            currentUserStreamProvider.overrideWith((_) => Stream.value(staff)),
            currentUserIdProvider.overrideWithValue(staff.userId),
            meetingsProvider.overrideWith((_) => Stream.value(items)),
            followupsProvider.overrideWith((_) => Stream.value(const [])),
            notificationsProvider.overrideWith((_) => Stream.value(const [])),
            clientsProvider.overrideWith((_) => Stream.value(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const DashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Priority & Time'), findsOneWidget);
      expect(find.textContaining('Next Up ('), findsOneWidget);
      expect(find.textContaining('Missed ('), findsOneWidget);
      expect(find.textContaining('Done / Past ('), findsOneWidget);

      await tester.tap(find.textContaining('Done / Past ('));
      await tester.pumpAndSettle();
      expect(find.text('Done Morning Shop'), findsWidgets);
      expect(find.text('Next Later Shop'), findsNothing);
    });

    test('ExportService visit outcome and summary calculation are accurate', () {
      final approvedVisit = Visit(
        id: 'v_ok',
        visitId: 'v_ok',
        userId: 'u_1',
        employeeId: 'u_1',
        employeeName: 'Asha',
        meetingId: 'm_1',
        clientId: 'c_1',
        clientName: 'Client A',
        businessName: 'Shop A',
        selfieStoragePath: 'p',
        selfieCapturedAt: now,
        latitude: 23.0,
        longitude: 72.5,
        accuracyMeters: 10,
        locationCapturedAt: now,
        checkInTime: now,
        visitStatus: VisitStatus.completed,
        verificationStatus: VisitVerificationStatus.approved,
        createdAt: now,
        updatedAt: now,
      );
      expect(ExportService.isVisitSuccessful(approvedVisit), isTrue);
      expect(ExportService.formatVisitOutcome(approvedVisit), 'Approved');

      const summary = EmployeeReportSummary(
        employeeId: 'u_1',
        employeeName: 'Asha',
        roleLabel: 'Employee',
        totalVisits: 4,
        successfulVisits: 3,
        approvedVisits: 2,
        followups: 2,
        completedFollowups: 1,
      );
      expect(summary.successRatePercent, 75);
    });

    testWidgets(
        'ReportsScreen scopes Employee strictly to own visits & shows Employee-Wise Report to Admin',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final repo = LocalSmartMeetRepository(storage);
      final empA = makeUser(
        id: 'u_emp_a',
        companyId: 'comp_r',
        role: UserRole.employee,
      );
      final adminR = makeUser(
        id: 'u_admin_r',
        companyId: 'comp_r',
        role: UserRole.admin,
      );
      final staffList = [
        EmployeeRecord(
          id: 'u_emp_a',
          companyId: 'comp_r',
          userId: 'u_emp_a',
          name: 'Ravi Patel',
          email: 'ravi@r.test',
          role: UserRole.employee,
          joinedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        EmployeeRecord(
          id: 'u_emp_b',
          companyId: 'comp_r',
          userId: 'u_emp_b',
          name: 'Meera Shah',
          email: 'meera@r.test',
          role: UserRole.employee,
          joinedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final visitList = [
        Visit(
          id: 'vis_a',
          visitId: 'vis_a',
          userId: 'u_emp_a',
          employeeId: 'u_emp_a',
          employeeName: 'Ravi Patel',
          companyId: 'comp_r',
          meetingId: 'm_a',
          clientId: 'c_a',
          clientName: 'Alpha Client',
          businessName: 'Ravi Alpha Shop',
          selfieStoragePath: 'p1',
          selfieCapturedAt: now,
          latitude: 23.0,
          longitude: 72.5,
          accuracyMeters: 10,
          locationCapturedAt: now,
          checkInTime: now,
          visitStatus: VisitStatus.completed,
          verificationStatus: VisitVerificationStatus.approved,
          createdAt: now,
          updatedAt: now,
        ),
        Visit(
          id: 'vis_b',
          visitId: 'vis_b',
          userId: 'u_emp_b',
          employeeId: 'u_emp_b',
          employeeName: 'Meera Shah',
          companyId: 'comp_r',
          meetingId: 'm_b',
          clientId: 'c_b',
          clientName: 'Beta Client',
          businessName: 'Meera Secret Shop',
          selfieStoragePath: 'p2',
          selfieCapturedAt: now,
          latitude: 23.0,
          longitude: 72.5,
          accuracyMeters: 10,
          locationCapturedAt: now,
          checkInTime: now,
          visitStatus: VisitStatus.completed,
          verificationStatus: VisitVerificationStatus.verified,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      Widget buildReports(UserProfile actor) => ProviderScope(
            key: ValueKey(actor.userId),
            overrides: [
              localStorageProvider.overrideWithValue(storage),
              smartMeetRepositoryProvider.overrideWithValue(repo),
              currentUserStreamProvider.overrideWith((_) => Stream.value(actor)),
              currentUserIdProvider.overrideWithValue(actor.userId),
              currentCompanyProvider.overrideWith(
                (_) => Stream.value(
                  Company(
                    id: 'comp_r',
                    name: 'Acme Sales',
                    ownerUserId: 'u_admin_r',
                    createdAt: now,
                    updatedAt: now,
                  ),
                ),
              ),
              employeesProvider.overrideWith((_) => Stream.value(staffList)),
              teamsProvider
                  .overrideWith((_) => Stream.value(const <TeamRecord>[])),
              clientsProvider.overrideWith((_) => Stream.value(const [])),
              meetingsProvider.overrideWith((_) => Stream.value(const [])),
              visitsProvider.overrideWith((_) => Stream.value(visitList)),
              followupsProvider.overrideWith((_) => Stream.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ReportsScreen(),
            ),
          );

      // 1. Employee sees only own visits and no Employee-Wise Report
      await tester.pumpWidget(buildReports(empA));
      await tester.pumpAndSettle();
      expect(find.text('My Visiting Report'), findsOneWidget);
      expect(find.text('Ravi Alpha Shop'), findsWidgets);
      expect(find.text('Meera Secret Shop'), findsNothing);
      expect(find.text('Employee-Wise Report'), findsNothing);

      // 2. Company Admin sees Employee-Wise Report + both staff & shops
      await tester.pumpWidget(buildReports(adminR));
      await tester.pumpAndSettle();
      expect(find.text('Employee-Wise Report'), findsOneWidget);
      expect(find.text('Ravi Patel'), findsWidgets);
      expect(find.text('Meera Shah'), findsWidgets);
      expect(find.text('Meera Secret Shop'), findsWidgets);
    });
  });
}
