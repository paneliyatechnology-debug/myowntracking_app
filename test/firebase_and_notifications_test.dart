import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_own_follow/core/constants/app_constants.dart';
import 'package:my_own_follow/core/services/calendar_invitation_service.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/theme/app_theme.dart';
import 'package:my_own_follow/core/widgets/app_inputs.dart';
import 'package:my_own_follow/data/models/app_notification.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/models/meeting.dart';
import 'package:my_own_follow/data/models/organization.dart';
import 'package:my_own_follow/data/models/user_profile.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/auth_repository.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';
import 'package:my_own_follow/features/authentication/presentation/auth_screen.dart';
import 'package:my_own_follow/features/meetings/presentation/meeting_detail_screen.dart';
import 'package:my_own_follow/features/settings/presentation/settings_screen.dart';

class _ToggleableEmailTransport implements EmailInvitationTransport {
  bool shouldSucceed = false;
  int dispatchCount = 0;

  @override
  Future<InvitationDispatchResult> dispatch({
    required String functionName,
    required Map<String, dynamic> payload,
  }) async {
    dispatchCount++;
    if (!shouldSucceed) {
      return const InvitationDispatchResult(
        status: InvitationStatus.failed,
        provider: 'unconfigured',
        errorMessage: 'RESEND_API_KEY secret missing',
      );
    }
    return InvitationDispatchResult(
      status: InvitationStatus.sent,
      provider: 'resend',
      providerMessageId: 're_ok_$dispatchCount',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Firebase Auth, Orgs & FCM Channels Tests', () {
    late LocalStorageService storage;
    late LocalSmartMeetRepository repo;
    late LocalAuthRepository authRepo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
      repo = LocalSmartMeetRepository(storage);
      authRepo = LocalAuthRepository(storage);
    });

    test('new local workspace has no sample business records', () async {
      await authRepo.signInDemoWorkspace();
      expect(storage.readMapList(AppConstants.prefClients), isEmpty);
      expect(storage.readMapList(AppConstants.prefMeetings), isEmpty);
      expect(storage.readMapList(AppConstants.prefFollowups), isEmpty);
      expect(storage.readMapList(AppConstants.prefNotifications), isEmpty);
      expect(storage.readMapList(AppConstants.prefTeams), isEmpty);
      expect(storage.readMapList(AppConstants.prefEmployees), hasLength(1));
    });

    test('opening local workspace preserves existing records', () async {
      await storage.writeMapList(AppConstants.prefClients, [
        {'id': 'existing', 'name': 'Existing client'},
      ]);
      await authRepo.signInDemoWorkspace();
      expect(
        storage.readMapList(AppConstants.prefClients).single['id'],
        'existing',
      );
    });

    test(
      'LocalAuthRepository never fakes Google OAuth when Firebase unconfigured',
      () async {
        await expectLater(
          authRepo.signInWithGoogle(),
          throwsA(
            predicate<Exception>(
              (e) =>
                  e.toString().contains('Live authentication is unavailable'),
            ),
          ),
        );
      },
    );

    test(
      'UserProfile preserves organization, role, photoUrl & authProvider',
      () {
        final now = DateTime.now();
        final p = UserProfile(
          id: 'uid_123',
          userId: 'uid_123',
          name: 'Jaydeep Solanki',
          email: 'jaydeep@smartmeet.app',
          photoUrl: 'https://example.com/photo.jpg',
          organizationId: 'org_uid_123',
          organizationName: 'Solanki Sales',
          orgRole: OrgRole.owner,
          authProvider: 'google',
          fcmTokens: const ['tok_1'],
          createdAt: now,
          updatedAt: now,
        );
        final roundTrip = UserProfile.fromMap(p.toMap());
        expect(roundTrip.photoUrl, 'https://example.com/photo.jpg');
        expect(roundTrip.effectiveOrganizationId, 'org_uid_123');
        expect(roundTrip.organizationName, 'Solanki Sales');
        expect(roundTrip.orgRole, OrgRole.owner);
        expect(roundTrip.authProvider, 'google');
        expect(roundTrip.fcmTokens, ['tok_1']);
      },
    );

    test(
      'Organization, TeamMember and paginated meetings sync cleanly',
      () async {
        final now = DateTime.now();
        final member = TeamMember(
          id: 'm1',
          organizationId: 'org_team',
          userId: 'u_1',
          name: 'Kiran Shah',
          email: 'kiran@smartmeet.app',
          role: OrgRole.admin,
          createdAt: now,
          updatedAt: now,
        );
        await repo.saveTeamMember(member);
        final emitted = await repo.watchTeamMembers('org_team').first;
        expect(emitted.length, 1);
        expect(emitted.first.role, OrgRole.admin);

        for (var i = 0; i < 6; i++) {
          await repo.saveMeeting(
            Meeting(
              id: 'pg_$i',
              userId: 'u_pg',
              organizationId: 'org_team',
              clientId: 'c1',
              clientName: 'Client $i',
              mobile: '982500000$i',
              meetingType: EntryType.meeting,
              meetingDate: now.add(Duration(days: i)),
              startTime: '10:00',
              createdAt: now,
              updatedAt: now,
            ),
          );
        }

        final page1 = await repo.fetchMeetingsPage('u_pg', limit: 4);
        expect(page1.length, 4);
      },
    );

    test('Android FCM notification channel routing and deep link payload extraction', () {
      expect(
        NotificationService.channelIdForTypeKey('new_meeting_created'),
        AppConstants.androidChannelMeetingsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('new_meeting_assigned'),
        AppConstants.androidChannelMeetingsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('visit_completed'),
        AppConstants.androidChannelVisitsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('visit_selfie_uploaded'),
        AppConstants.androidChannelVisitsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('visit_location_captured'),
        AppConstants.androidChannelVisitsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('overdue_reminder'),
        AppConstants.androidChannelFollowupsId,
      );
      expect(
        NotificationService.channelIdForTypeKey('team_activity'),
        AppConstants.androidChannelSystemId,
      );
      expect(
        NotificationService.channelIdForTypeKey('admin_announcement'),
        AppConstants.androidChannelSystemId,
      );

      expect(
        NotificationService.payloadFromMessageData({'meetingId': 'mtg_99'}),
        'meeting:mtg_99',
      );
      expect(
        NotificationService.payloadFromMessageData({'visitId': 'vis_12'}),
        'visit:vis_12',
      );
      expect(
        NotificationService.payloadFromMessageData({
          'visitId': 'vis_12',
          'eventType': 'visit_selfie_uploaded',
        }),
        'route:/visits/vis_12?section=selfie',
      );
      expect(
        NotificationService.payloadFromMessageData({
          'visitId': 'vis_12',
          'eventType': 'visit_checked_in',
        }),
        'route:/visits/vis_12?section=location',
      );
      expect(
        NotificationService.payloadFromMessageData({
          'navigationRoute': '/followups?followupId=fup_2',
          'followupId': 'fup_2',
        }),
        'route:/followups?followupId=fup_2',
      );
      expect(
        NotificationService.payloadFromMessageData({'clientId': 'cli_7'}),
        'client:cli_7',
      );
      expect(
        NotificationService.payloadFromMessageData({'followupId': 'fup_2'}),
        'followup:fup_2',
      );
      expect(
        NotificationService.payloadFromMessageData({
          'type': 'admin_announcement',
          'action': 'open_notifications',
        }),
        'notifications:',
      );

      final svc = NotificationService();
      expect(svc.wasRecentlyDisplayed('notif_1'), isFalse);
      svc.markDisplayed('notif_1');
      expect(svc.wasRecentlyDisplayed('notif_1'), isTrue);
    });

    testWidgets('AuthScreen hides unavailable Google sign-in', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            authRepositoryProvider.overrideWithValue(authRepo),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsNothing);
    });

    testWidgets('SettingsScreen omits removed WhatsApp Cloud API option', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            currentUserIdProvider.overrideWithValue('u_set'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('WhatsApp Cloud API'), findsNothing);
    });

    testWidgets(
      'Office Visit screen displays Failed reason, Retry Invitation & independent Download .ics',
      (tester) async {
        final now = DateTime.now();
        const uid = 'u_office';
        final transport = _ToggleableEmailTransport();
        final invService = CalendarInvitationService(
          repository: repo,
          transport: transport,
        );

        final officeVisit = Meeting(
          id: 'mtg_office_1',
          userId: uid,
          organizationId: 'org_$uid',
          clientId: 'cli_patel',
          clientName: 'Ramesh Patel',
          businessName: 'Patel Electronics',
          mobile: '+919825011223',
          email: 'patel@example.com',
          meetingType: EntryType.officeVisit,
          meetingDate: now,
          startTime: '11:00',
          calendarEventUid: 'mtg_office_1@smartmeet.app',
          calendarSequence: 0,
          invitationStatus: InvitationStatus.notSent,
          createdAt: now,
          updatedAt: now,
        );
        await repo.saveMeeting(officeVisit);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(storage),
              smartMeetRepositoryProvider.overrideWithValue(repo),
              currentUserIdProvider.overrideWithValue(uid),
              calendarInvitationServiceProvider.overrideWithValue(invService),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const MeetingDetailScreen(meetingId: 'mtg_office_1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Download .ics'), findsOneWidget);
        await tester.ensureVisible(find.text('Send Invitation'));
        await tester.tap(find.text('Send Invitation'));
        await tester.pumpAndSettle();

        expect(find.text('Retry Invitation'), findsOneWidget);
        expect(find.text('RESEND_API_KEY secret missing'), findsWidgets);

        // Simulate secret now configured and tap Retry Invitation
        transport.shouldSucceed = true;
        await tester.tap(find.text('Retry Invitation'));
        await tester.pumpAndSettle();

        expect(transport.dispatchCount, 2);
        expect(find.text('Sent'), findsWidgets);
      },
    );

    test(
      'AppNotification normalizes smartmeet:// deep links and resolves entity routes',
      () {
        final now = DateTime.now();
        final visitNotif = AppNotification.fromMap({
          'id': 'n1',
          'userId': 'u1',
          'title': 'Visit Approved: sunrise',
          'body': 'Reviewed: APPROVED',
          'type': 'visit_approved',
          'deepLink': 'smartmeet://visits/visit-123',
          'scheduledAt': now.toIso8601String(),
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        });
        expect(visitNotif.navigationRoute, '/visits/visit-123');
        expect(visitNotif.resolvedRoute, '/visits/visit-123');

        final selfieNotif = AppNotification(
          id: 'n2',
          userId: 'u1',
          title: 'Visit Selfie Uploaded',
          body: 'Staff uploaded selfie',
          type: AppNotificationType.visitReminder,
          visitId: 'visit-456',
          eventType: 'visit_selfie_uploaded',
          navigationRoute: '/notifications',
          scheduledAt: now,
          createdAt: now,
          updatedAt: now,
        );
        expect(selfieNotif.resolvedRoute, '/visits/visit-456?section=selfie');

        expect(
          AppNotification.normalizeRoute('smartmeet://dashboard'),
          '/',
        );
        expect(
          AppNotification.normalizeRoute('smartmeet://meetings/mtg-1'),
          '/meetings/mtg-1',
        );
      },
    );

    testWidgets(
      'AppTimePicker renders dial and input modes safely at 0.85 text scale',
      (tester) async {
        TimeOfDay? picked;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 780),
                textScaler: TextScaler.linear(0.85),
              ),
              child: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () async {
                        picked = await AppTimePicker.pick(
                          ctx,
                          initialTime: const TimeOfDay(hour: 11, minute: 23),
                        );
                      },
                      child: const Text('Pick Time'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pick Time'));
        await tester.pumpAndSettle();

        // Toggle into text-input mode (which triggers _kTimePickerInputMinimumHeight = 216.0).
        await tester.tap(find.byIcon(Icons.keyboard_outlined));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(picked, const TimeOfDay(hour: 11, minute: 23));
      },
    );
  });
}
