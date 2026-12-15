import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/services/rest_api_client.dart';
import 'package:my_own_follow/core/widgets/assign_to_staff_field.dart';
import 'package:my_own_follow/data/models/app_notification.dart';
import 'package:my_own_follow/data/models/company.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/models/followup.dart';
import 'package:my_own_follow/data/models/meeting.dart';
import 'package:my_own_follow/data/models/user_profile.dart';
import 'package:my_own_follow/data/models/visit.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';
import 'package:my_own_follow/data/repositories/rest_smart_meet_repository.dart';
import 'package:my_own_follow/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:my_own_follow/features/followups/presentation/followups_screen.dart';
import 'package:my_own_follow/features/meetings/presentation/meeting_form_screen.dart';
import 'package:my_own_follow/features/notifications/presentation/notifications_screen.dart';
import 'package:my_own_follow/features/visits/presentation/instant_visit_screen.dart';

class _ToggleErrorFollowupRepo extends LocalSmartMeetRepository {
  _ToggleErrorFollowupRepo(super.storage);
  bool shouldFailSave = false;

  @override
  Future<Followup> saveFollowup(Followup followup) async {
    if (shouldFailSave) {
      throw Exception('Conflict: server rejected transition');
    }
    return super.saveFollowup(followup);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RestSmartMeetRepository parses canonical notifications and followup statuses accurately', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final mockClient = MockClient((req) async {
      if (req.url.path.endsWith('/notifications')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'items': [
                {
                  'id': 'notif-1',
                  'userId': 'admin-1',
                  'companyId': 'comp-1',
                  'title': 'Visit Completed',
                  'body': 'Rahul completed visit',
                  'type': 'TEAM_ACTIVITY',
                  'isRead': false,
                  'deliveryStatus': 'SENT',
                  'sentAt': '2026-12-12T10:00:00Z',
                  'createdAt': '2026-12-12T10:00:00Z',
                  'updatedAt': '2026-12-12T10:00:00Z',
                  'data': {
                    'eventId': 'visit_completed:v-1',
                    'eventType': 'visit_completed',
                    'actorId': 'staff-1',
                    'recipientId': 'admin-1',
                    'entityType': 'visit',
                    'entityId': 'v-1',
                    'visitId': 'v-1',
                    'channelId': 'smartmeet_visits',
                    'navigationRoute': '/visits/v-1',
                    'deliveryStatus': 'sent',
                  },
                },
              ],
            },
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/followups')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'items': [
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'userId': 'staff-1',
                  'companyId': 'comp-1',
                  'title': 'Price Quote',
                  'status': 'OVERDUE',
                  'dueAt': '2026-12-10T10:00:00Z',
                  'completionNotes': '[UNSUCCESSFUL] Budget frozen',
                  'createdAt': '2026-12-09T10:00:00Z',
                  'updatedAt': '2026-12-10T10:00:00Z',
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
    });

    final api = RestApiClient(storage, httpClient: mockClient);
    final repo = RestSmartMeetRepository(api, storage);

    final notifs = await repo.watchNotifications('admin-1').first;
    expect(notifs.length, 1);
    expect(notifs.first.eventId, 'visit_completed:v-1');
    expect(notifs.first.eventType, 'visit_completed');
    expect(notifs.first.navigationRoute, '/visits/v-1');
    expect(notifs.first.actorId, 'staff-1');
    expect(notifs.first.recipientId, 'admin-1');
    expect(notifs.first.visitId, 'v-1');
    expect(notifs.first.deliveryStatus, 'sent');

    final followups = await repo.getFollowups('staff-1');
    expect(followups.length, 1);
    expect(followups.first.status, FollowupStatus.overdue);
    expect(followups.first.isOverdue, true);
    expect(followups.first.isUnsuccessful, true);
  });

  testWidgets('FollowupsScreen updates status on success and displays error when save fails', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final repo = _ToggleErrorFollowupRepo(storage);
    final now = DateTime.now();

    final f1 = Followup(
      id: 'fup-ui-1',
      userId: 'staff-1',
      companyId: 'comp-1',
      organizationId: 'comp-1',
      meetingId: '',
      clientId: 'cli-1',
      clientName: 'ABC Traders',
      followupDate: now,
      followupTime: '23:59',
      description: 'Send invoice copy',
      status: FollowupStatus.scheduled,
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveFollowup(f1);

    final profile = UserProfile(
      id: 'staff-1',
      userId: 'staff-1',
      name: 'Rahul Staff',
      email: 'rahul@test.com',
      companyId: 'comp-1',
      organizationId: 'comp-1',
      role: UserRole.employee,
      joinedAt: now,
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserStreamProvider.overrideWith((_) => Stream.value(profile)),
          currentUserIdProvider.overrideWithValue('staff-1'),
        ],
        child: const MaterialApp(home: FollowupsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ABC Traders'), findsOneWidget);

    // Trigger failure on complete -> must keep card & show error snackbar
    repo.shouldFailSave = true;
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not complete follow-up'), findsOneWidget);
    expect(find.text('ABC Traders'), findsOneWidget);

    // Succeed -> moves to closed/completed list
    repo.shouldFailSave = false;
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(find.text('Follow-up marked completed'), findsOneWidget);
    expect(find.text('ABC Traders'), findsNothing);

    await tester.tap(find.byTooltip('Completed History'));
    await tester.pumpAndSettle();
    expect(find.text('ABC Traders'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('Admin dashboard bell shows unread count and notification tap marks read & navigates', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final repo = LocalSmartMeetRepository(storage);
    final now = DateTime.now();

    final adminProfile = UserProfile(
      id: 'admin-1',
      userId: 'admin-1',
      name: 'Company Admin',
      email: 'admin@test.com',
      companyId: 'comp-1',
      organizationId: 'comp-1',
      role: UserRole.admin,
      createdAt: now,
      updatedAt: now,
    );

    await repo.saveNotification(
      AppNotification(
        id: 'notif-admin-1',
        userId: 'admin-1',
        recipientId: 'admin-1',
        companyId: 'comp-1',
        organizationId: 'comp-1',
        title: 'New Visit Activity',
        body: 'Rahul completed a visit for ABC Traders.',
        type: AppNotificationType.visitCompleted,
        visitId: 'vis-99',
        navigationRoute: '/visits/vis-99',
        scheduledAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );

    String? navigatedRoute;
    final router = GoRouter(
      initialLocation: '/admin',
      routes: [
        GoRoute(
          path: '/admin',
          builder: (_, _) => const AdminDashboardScreen(),
        ),
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationsScreen(),
        ),
        GoRoute(
          path: '/visits/:id',
          builder: (_, state) {
            navigatedRoute = '/visits/${state.pathParameters['id']}';
            return Scaffold(body: Text('Visit ${state.pathParameters['id']}'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserStreamProvider.overrideWith((_) => Stream.value(adminProfile)),
          currentUserIdProvider.overrideWithValue('admin-1'),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    expect(find.text('Notification Center'), findsOneWidget);
    expect(find.text('New Visit Activity'), findsOneWidget);
    expect(find.text('Unread (1)'), findsOneWidget);

    await tester.tap(find.text('New Visit Activity'));
    await tester.pumpAndSettle();

    expect(navigatedRoute, '/visits/vis-99');
    final persisted = await repo.watchNotifications('admin-1').first;
    expect(persisted.first.isRead, true);
  });

  testWidgets('Admin sees Assign To Staff in MeetingFormScreen & InstantVisitScreen and assigned staff receives notification', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final repo = LocalSmartMeetRepository(storage);
    final now = DateTime.now();

    final adminProfile = UserProfile(
      id: 'admin-1',
      userId: 'admin-1',
      name: 'Jaydip Admin',
      email: 'admin@test.com',
      companyId: 'comp-1',
      organizationId: 'comp-1',
      role: UserRole.admin,
      createdAt: now,
      updatedAt: now,
    );

    final staffEmployee = EmployeeRecord(
      id: 'emp-1',
      companyId: 'comp-1',
      userId: 'staff-1',
      name: 'Jack Staff',
      email: 'jack@test.com',
      role: UserRole.employee,
      joinedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveEmployee(staffEmployee);

    // 1. Admin creates and assigns a Follow-up / Meeting via MeetingFormScreen
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserStreamProvider.overrideWith((_) => Stream.value(adminProfile)),
          currentUserIdProvider.overrideWithValue('admin-1'),
        ],
        child: const MaterialApp(home: MeetingFormScreen(initialType: EntryType.followup)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Assign To Staff'), findsOneWidget);
    await tester.tap(find.byType(AssignToStaffField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jack Staff · Employee').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Client / Visitor Name *'),
      'Sunrise Distributors',
    );
    await tester.tap(find.text('Save Follow-up'));
    await tester.pumpAndSettle();

    final staffNotifsAfterMeeting = await repo.watchNotifications('staff-1').first;
    expect(staffNotifsAfterMeeting.length, 1);
    expect(staffNotifsAfterMeeting.first.recipientId, 'staff-1');
    expect(staffNotifsAfterMeeting.first.body, contains('Sunrise Distributors'));

    // 2. Admin assigns a Visit via InstantVisitScreen (no Admin selfie/GPS required)
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('visit-assign-scope'),
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserStreamProvider.overrideWith((_) => Stream.value(adminProfile)),
          currentUserIdProvider.overrideWithValue('admin-1'),
        ],
        child: const MaterialApp(home: InstantVisitScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Assign To Staff'), findsOneWidget);
    final visitAssignDrop = find.byType(AssignToStaffField);
    await tester.ensureVisible(visitAssignDrop);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(visitAssignDrop);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Jack Staff · Employee').last, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Assign Visit'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Shop / Office Name *'),
      'Patel Electronics',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'What was discussed? *'),
      'Show Q1 catalog',
    );
    await tester.tap(find.text('Assign Visit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final staffNotifsAfterVisit = await repo.watchNotifications('staff-1').first;
    expect(
      staffNotifsAfterVisit.any((n) => n.title == 'New Visit Assigned' && n.body.contains('Patel Electronics')),
      true,
    );
    final visits = await repo.getVisits('staff-1', companyId: 'comp-1');
    expect(
      visits.any((v) => v.employeeId == 'staff-1' && v.visitStatus == VisitStatus.scheduled),
      true,
    );

    // 3. Employee does NOT see Assign To Staff dropdown
    final employeeProfile = adminProfile.copyWith(
      id: 'staff-1',
      userId: 'staff-1',
      name: 'Jack Staff',
      role: UserRole.employee,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          currentUserStreamProvider.overrideWith((_) => Stream.value(employeeProfile)),
          currentUserIdProvider.overrideWithValue('staff-1'),
        ],
        child: const MaterialApp(home: InstantVisitScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Assign To Staff'), findsNothing);
  });

  test('RestSmartMeetRepository sends assignedToUserId when saving assigned meeting, scheduled visit, and followup', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final sentBodies = <String, Map<String, dynamic>>{};
    const staffUuid = '22222222-2222-2222-2222-222222222222';
    final now = DateTime.now();

    final mockClient = MockClient((req) async {
      if (req.method == 'POST') {
        sentBodies[req.url.path] = jsonDecode(req.body) as Map<String, dynamic>;
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'id': '33333333-3333-3333-3333-333333333333',
            'userId': '11111111-1111-1111-1111-111111111111',
            'assignedToUserId': staffUuid,
            'employeeId': staffUuid,
            'companyId': 'comp-1',
            'title': 'Assigned Entry',
            'status': 'SCHEDULED',
            'startTime': now.toUtc().toIso8601String(),
            'dueAt': now.toUtc().toIso8601String(),
            'createdAt': now.toUtc().toIso8601String(),
            'updatedAt': now.toUtc().toIso8601String(),
          },
        }),
        201,
      );
    });

    final repo = RestSmartMeetRepository(RestApiClient(storage, httpClient: mockClient), storage);
    await repo.saveMeeting(
      Meeting(
        id: 'tmp-m1',
        userId: '11111111-1111-1111-1111-111111111111',
        assignedToUserId: staffUuid,
        clientId: '',
        clientName: 'Patel Store',
        mobile: '',
        meetingType: EntryType.meeting,
        meetingDate: now,
        startTime: '11:00',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repo.saveVisit(
      Visit(
        id: 'tmp-v1',
        visitId: 'tmp-v1',
        userId: '11111111-1111-1111-1111-111111111111',
        employeeId: staffUuid,
        employeeName: 'Jack',
        meetingId: '',
        clientId: '',
        clientName: 'Patel Store',
        selfieStoragePath: '',
        selfieCapturedAt: now,
        latitude: 0,
        longitude: 0,
        accuracyMeters: 0,
        locationCapturedAt: now,
        checkInTime: now,
        visitStatus: VisitStatus.scheduled,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repo.saveFollowup(
      Followup(
        id: 'tmp-f1',
        userId: '11111111-1111-1111-1111-111111111111',
        assignedToUserId: staffUuid,
        meetingId: '',
        clientId: '',
        clientName: 'Patel Store',
        followupDate: now,
        followupTime: '14:00',
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect(sentBodies['/api/v1/meetings']?['assignedToUserId'], staffUuid);
    expect(sentBodies['/api/v1/visits']?['assignedToUserId'], staffUuid);
    expect(sentBodies['/api/v1/visits']?['status'], 'SCHEDULED');
    expect(sentBodies['/api/v1/followups']?['assignedToUserId'], staffUuid);
  });
}
