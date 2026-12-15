import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:my_own_follow/core/services/calendar_invitation_service.dart';
import 'package:my_own_follow/core/services/ics_generator.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/services/reminder_engine.dart';
import 'package:my_own_follow/core/services/visit_verification_service.dart';
import 'package:my_own_follow/core/theme/app_theme.dart';
import 'package:my_own_follow/core/widgets/smartmeet_logo.dart';
import 'package:my_own_follow/data/models/app_settings.dart';
import 'package:my_own_follow/data/models/client.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/models/meeting.dart';
import 'package:my_own_follow/data/models/user_profile.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';
import 'package:my_own_follow/features/clients/presentation/client_detail_screen.dart';
import 'package:my_own_follow/features/visits/presentation/visit_checkin_screen.dart';
import 'package:my_own_follow/features/visits/presentation/visit_detail_screen.dart';
import 'package:my_own_follow/features/visits/presentation/visit_history_screen.dart';

Uint8List _createSampleJpegBytes({int width = 120, int height = 120}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(200, 200, 200));
  return Uint8List.fromList(img.encodeJpg(image, quality: 85));
}

class _FakeLocationAdapter implements LocationCaptureAdapter {
  _FakeLocationAdapter({
    this.accuracyMeters = 18.5,
    this.denyPermission = false,
  });

  double accuracyMeters;
  bool denyPermission;

  @override
  Future<CapturedGpsData> captureCurrentLocation() async {
    if (denyPermission) {
      throw VisitCaptureException(
        'Location permission denied',
        isPermissionDenied: true,
      );
    }
    return CapturedGpsData(
      latitude: 23.0225,
      longitude: 72.5714,
      accuracyMeters: accuracyMeters,
      capturedAt: DateTime(2026, 12, 10, 10, 30),
      address: 'CG Road, Ahmedabad',
    );
  }
}

class _FakeSelfieAdapter implements SelfieCaptureAdapter {
  _FakeSelfieAdapter({this.returnNull = false});

  bool returnNull;

  @override
  Future<Uint8List?> captureFrontCameraSelfie() async {
    if (returnNull) return null;
    return _createSampleJpegBytes();
  }
}

class _MockEmailTransport implements EmailInvitationTransport {
  final List<({String fn, Map<String, dynamic> payload})> calls = [];

  @override
  Future<InvitationDispatchResult> dispatch({
    required String functionName,
    required Map<String, dynamic> payload,
  }) async {
    calls.add((fn: functionName, payload: payload));
    return InvitationDispatchResult(
      status: InvitationStatus.sent,
      provider: 'mock_resend',
      providerMessageId: 'msg_${calls.length}',
    );
  }
}

class _FailingUploadRepository extends LocalSmartMeetRepository {
  _FailingUploadRepository(super.storage);

  @override
  Future<String> uploadVisitSelfie({
    required String userId,
    required String visitId,
    required Uint8List bytes,
    String companyId = '',
    void Function(double progress)? onProgress,
  }) async {
    throw Exception('Network upload failed');
  }
}

ProviderContainer _makeContainer({
  required LocalStorageService storage,
  required LocalSmartMeetRepository repo,
  required String uid,
  EmailInvitationTransport? transport,
  VisitVerificationService? verificationSvc,
}) {
  final now = DateTime.now();
  final engine = ReminderEngine(
    repository: repo,
    notificationService: NotificationService(),
  );
  final user = UserProfile(
    id: uid,
    userId: uid,
    name: 'Jaydeep Solanki',
    email: 'jaydeep@smartmeet.app',
    createdAt: now,
    updatedAt: now,
  );
  final container = ProviderContainer(
    overrides: [
      localStorageProvider.overrideWithValue(storage),
      smartMeetRepositoryProvider.overrideWithValue(repo),
      notificationServiceProvider.overrideWithValue(NotificationService()),
      reminderEngineProvider.overrideWithValue(engine),
      currentUserIdProvider.overrideWithValue(uid),
      currentUserStreamProvider.overrideWithValue(AsyncValue.data(user)),
      appSettingsProvider.overrideWithValue(
        AsyncValue.data(
          AppSettings(timezone: 'Asia/Kolkata', createdAt: now, updatedAt: now),
        ),
      ),
      if (transport != null)
        calendarInvitationServiceProvider.overrideWithValue(
          CalendarInvitationService(repository: repo, transport: transport),
        ),
      if (verificationSvc != null)
        visitVerificationServiceProvider.overrideWithValue(verificationSvc),
    ],
  );
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();

  group('Visit Verification System Tests', () {
    late LocalStorageService storage;
    late LocalSmartMeetRepository repo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
      repo = LocalSmartMeetRepository(storage);
    });

    test(
      'Camera capture cancellation returns null without verification',
      () async {
        final svc = VisitVerificationService(
          locationAdapter: _FakeLocationAdapter(),
          selfieAdapter: _FakeSelfieAdapter(returnNull: true),
        );
        final selfie = await svc.captureLiveSelfie();
        expect(selfie, isNull);
      },
    );

    test('Location permission denial throws VisitCaptureException', () async {
      final svc = VisitVerificationService(
        locationAdapter: _FakeLocationAdapter(denyPermission: true),
        selfieAdapter: _FakeSelfieAdapter(),
      );
      expect(
        () => svc.captureForegroundLocation(),
        throwsA(predicate<VisitCaptureException>((e) => e.isPermissionDenied)),
      );
    });

    test(
      'Selfie compression reduces oversized image width to <= 960px',
      () async {
        final svc = VisitVerificationService(
          locationAdapter: _FakeLocationAdapter(),
          selfieAdapter: _FakeSelfieAdapter(),
        );
        final largeRaw = _createSampleJpegBytes(width: 1400, height: 1400);
        final compressed = await svc.compressSelfieBytes(largeRaw);
        final decoded = img.decodeImage(compressed);
        expect(decoded, isNotNull);
        expect(decoded!.width, lessThanOrEqualTo(960));
      },
    );

    test('Check-in saves private Storage path, verifies GPS accuracy, and Check-out computes duration', () async {
      const uid = 'u_visit';
      final now = DateTime.now();
      final svc = VisitVerificationService(
        locationAdapter: _FakeLocationAdapter(accuracyMeters: 22),
        selfieAdapter: _FakeSelfieAdapter(),
      );
      final container = _makeContainer(
        storage: storage,
        repo: repo,
        uid: uid,
        transport: _MockEmailTransport(),
        verificationSvc: svc,
      );
      addTearDown(() {
        container.read(reminderEngineProvider).stopMonitoring();
        container.dispose();
      });

      final controller = container.read(smartMeetControllerProvider);

      final meeting = Meeting(
        id: 'mtg_vis_1',
        userId: uid,
        clientId: 'cli_1',
        clientName: 'Patel Store',
        businessName: 'Patel Electronics',
        mobile: '+919825011223',
        meetingType: EntryType.shopVisit,
        meetingDate: now,
        startTime: '11:00',
        createdAt: now,
        updatedAt: now,
      );
      await repo.saveMeeting(meeting);

      final gps = await svc.captureForegroundLocation();
      final rawSelfie = await svc.captureLiveSelfie();
      final compressed = await svc.compressSelfieBytes(rawSelfie!);

      final visit = await controller.completeVisitCheckIn(
        meeting: meeting,
        compressedSelfieBytes: compressed,
        selfieCapturedAt: now,
        gps: gps,
        acceptableAccuracyMeters: 50.0,
      );

      expect(visit.selfieStoragePath, startsWith('users/$uid/visits/'));
      expect(visit.selfieStoragePath.startsWith('http'), isFalse);
      expect(visit.verificationStatus, VisitVerificationStatus.verified);
      expect(visit.visitStatus, VisitStatus.checkedIn);
      expect(visit.latitude, 23.0225);
      expect(visit.accuracyMeters, 22.0);

      // Accuracy exceeding configured threshold marks poorAccuracy transparently
      final poorVisit = await controller.completeVisitCheckIn(
        meeting: meeting,
        compressedSelfieBytes: compressed,
        selfieCapturedAt: now,
        gps: gps,
        acceptableAccuracyMeters: 10.0,
      );
      expect(
        poorVisit.verificationStatus,
        VisitVerificationStatus.poorAccuracy,
      );

      // Check-Out updates timestamps & duration
      final outVisit = await controller.completeVisitCheckOut(
        visit: visit,
        linkedMeeting: meeting,
        checkOutGps: gps,
      );
      expect(outVisit.visitStatus, VisitStatus.completed);
      expect(outVisit.checkOutTime, isNotNull);
      expect(outVisit.durationSeconds, greaterThanOrEqualTo(0));

      final visits = await repo.getVisits(uid);
      expect(visits.length, 2);
      expect(await repo.getVisits('other_user'), isEmpty);
    });

    test('Failed selfie upload does not save verified visit', () async {
      final failingRepo = _FailingUploadRepository(storage);
      final svc = VisitVerificationService(
        locationAdapter: _FakeLocationAdapter(),
        selfieAdapter: _FakeSelfieAdapter(),
      );
      final now = DateTime.now();
      final container = _makeContainer(
        storage: storage,
        repo: failingRepo,
        uid: 'u_fail',
        transport: _MockEmailTransport(),
        verificationSvc: svc,
      );
      addTearDown(container.dispose);

      final controller = container.read(smartMeetControllerProvider);
      final meeting = Meeting(
        id: 'mtg_fail',
        userId: 'u_fail',
        clientId: 'c1',
        clientName: 'Client',
        mobile: '9825011223',
        meetingType: EntryType.shopVisit,
        meetingDate: now,
        startTime: '10:00',
        createdAt: now,
        updatedAt: now,
      );
      final gps = await svc.captureForegroundLocation();
      final bytes = await svc.compressSelfieBytes(
        (await svc.captureLiveSelfie())!,
      );

      await expectLater(
        controller.completeVisitCheckIn(
          meeting: meeting,
          compressedSelfieBytes: bytes,
          selfieCapturedAt: now,
          gps: gps,
          acceptableAccuracyMeters: 50,
        ),
        throwsException,
      );
      expect(await failingRepo.getVisits('u_fail'), isEmpty);
    });
  });

  group('Calendar ICS & Email Invitation Tests', () {
    late LocalStorageService storage;
    late LocalSmartMeetRepository repo;
    late _MockEmailTransport transport;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await LocalStorageService.create();
      repo = LocalSmartMeetRepository(storage);
      transport = _MockEmailTransport();
      container = _makeContainer(
        storage: storage,
        repo: repo,
        uid: 'u_cal',
        transport: transport,
      );
    });

    tearDown(() => container.dispose());

    test(
      'Generates standards-compliant RFC 5545 ICS for REQUEST and CANCEL',
      () {
        final now = DateTime(2026, 12, 15, 11, 0);
        final meeting = Meeting(
          id: 'mtg_ics',
          userId: 'u_cal',
          clientId: 'c1',
          clientName: 'Ramesh Patel',
          businessName: 'Patel Electronics',
          mobile: '+919825011223',
          email: 'ramesh@patelelectronics.in',
          meetingType: EntryType.meeting,
          meetingDate: now,
          startTime: '11:00',
          endTime: '12:00',
          location: 'CG Road, Ahmedabad',
          purpose: 'Annual SLA Sign-off',
          meetingDescription: 'Bring contract copy',
          calendarEventUid: 'mtg_ics@smartmeet.app',
          calendarSequence: 2,
          createdAt: now,
          updatedAt: now,
        );

        final requestIcs = IcsGenerator.generateMeetingIcs(
          meeting: meeting,
          organizerName: 'Jaydeep Solanki',
          organizerEmail: 'jaydeep@smartmeet.app',
          timezoneName: 'Asia/Kolkata',
        );

        expect(requestIcs, contains('BEGIN:VCALENDAR'));
        expect(requestIcs, contains('METHOD:REQUEST'));
        expect(requestIcs, contains('UID:mtg_ics@smartmeet.app'));
        expect(requestIcs, contains('DTSTAMP:'));
        expect(requestIcs, contains('DTSTART;TZID=Asia/Kolkata:'));
        expect(requestIcs, contains('DTEND;TZID=Asia/Kolkata:'));
        expect(requestIcs, contains('SEQUENCE:2'));
        expect(requestIcs, contains('STATUS:CONFIRMED'));
        expect(requestIcs, contains('SUMMARY:Meeting — Patel Electronics'));
        expect(requestIcs, contains('Purpose: Annual SLA Sign-off'));
        expect(
          requestIcs,
          contains('ORGANIZER;CN=Jaydeep Solanki:mailto:jaydeep@smartmeet.app'),
        );
        expect(requestIcs, contains('ATTENDEE;'));
        expect(requestIcs, contains('CN=Ramesh Patel'));
        expect(requestIcs, contains('END:VCALENDAR'));

        final cancelIcs = IcsGenerator.generateMeetingIcs(
          meeting: meeting,
          organizerName: 'Jaydeep Solanki',
          organizerEmail: 'jaydeep@smartmeet.app',
          timezoneName: 'Asia/Kolkata',
          isCancelled: true,
        );
        expect(cancelIcs, contains('METHOD:CANCEL'));
        expect(cancelIcs, contains('STATUS:CANCELLED'));
      },
    );

    test('Send, Reschedule (SEQUENCE++), Cancel & Deduplicate calendar invitations via mocked transport', () async {
      final controller = container.read(smartMeetControllerProvider);
      final now = DateTime.now().add(const Duration(days: 2));
      final draft = Meeting(
        id: 'mtg_inv_1',
        userId: 'u_cal',
        clientId: 'c1',
        clientName: 'Ramesh Patel',
        businessName: 'Patel Electronics',
        mobile: '+919825011223',
        email: 'ramesh@patelelectronics.in',
        meetingType: EntryType.meeting,
        meetingDate: now,
        startTime: '11:00',
        purpose: 'Product Demo',
        sendCalendarInvitation: true,
        reminderEnabled: false,
        createdAt: now,
        updatedAt: now,
      );

      // 1. Send initial invitation
      final saved = await controller.saveMeetingWithWorkflow(
        draft: draft,
        isEdit: false,
      );
      expect(transport.calls.length, 1);
      expect(transport.calls.first.fn, 'sendMeetingInvitation');
      expect(saved.invitationStatus, InvitationStatus.sent);
      expect(saved.calendarEventUid, isNotEmpty);
      expect(saved.calendarSequence, 0);

      final uid = saved.calendarEventUid;

      // 2. Reschedule preserves UID & increments SEQUENCE
      final rescheduled = await controller.rescheduleMeeting(
        meeting: saved,
        newDate: now.add(const Duration(days: 1)),
        newStartTime: '15:30',
        reason: 'Client requested afternoon',
      );
      expect(transport.calls.length, 2);
      expect(transport.calls[1].fn, 'updateMeetingInvitation');
      expect(rescheduled.calendarEventUid, uid);
      expect(rescheduled.calendarSequence, 1);

      // 3. Cancel sends METHOD:CANCEL
      final cancelled = await controller.updateMeetingStatus(
        meeting: rescheduled,
        newStatus: MeetingStatus.cancelled,
      );
      expect(transport.calls.length, 3);
      expect(transport.calls[2].fn, 'cancelMeetingInvitation');
      expect(cancelled.calendarEventUid, uid);
      expect(cancelled.calendarSequence, 2);
      expect(
        transport.calls[2].payload['icsContent'],
        contains('METHOD:CANCEL'),
      );

      // 4. Duplicate follow-up prevention on same date/time
      final f1 = await controller.createFollowup(
        meetingId: saved.id,
        clientId: saved.clientId,
        clientName: saved.clientName,
        date: now,
        time: '16:00',
        description: 'Call back',
      );
      final f2 = await controller.createFollowup(
        meetingId: saved.id,
        clientId: saved.clientId,
        clientName: saved.clientName,
        date: now,
        time: '16:00',
        description: 'Call back duplicate',
      );
      expect(f2.id, f1.id);
    });
  });

  group('UI Tests for Visit Check-In, Visit Detail, Visit History & Client Visits Tab', () {
    testWidgets(
      'Visit Check-In flow captures GPS & selfie, saves visit, renders Visit Detail, History & Client Visits Tab',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = await LocalStorageService.create();
        final repo = LocalSmartMeetRepository(storage);
        final now = DateTime.now();
        const uid = 'local_tester';
        final user = UserProfile(
          id: uid,
          userId: uid,
          name: 'Jaydeep',
          email: 'jaydeep@smartmeet.app',
          createdAt: now,
          updatedAt: now,
        );

        await repo.saveClient(
          Client(
            id: 'cli_patel',
            userId: uid,
            name: 'Ramesh Patel',
            businessName: 'Patel Electronics',
            mobile: '+919825011223',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await repo.saveMeeting(
          Meeting(
            id: 'mtg_test_visit',
            userId: uid,
            clientId: 'cli_patel',
            clientName: 'Ramesh Patel',
            businessName: 'Patel Electronics',
            mobile: '+919825011223',
            meetingType: EntryType.shopVisit,
            meetingDate: now,
            startTime: '11:00',
            createdAt: now,
            updatedAt: now,
          ),
        );

        final fakeVerificationSvc = VisitVerificationService(
          locationAdapter: _FakeLocationAdapter(accuracyMeters: 15),
          selfieAdapter: _FakeSelfieAdapter(),
        );

        List<dynamic> sharedOverrides() => [
          localStorageProvider.overrideWithValue(storage),
          smartMeetRepositoryProvider.overrideWithValue(repo),
          visitVerificationServiceProvider.overrideWithValue(
            fakeVerificationSvc,
          ),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          currentUserIdProvider.overrideWithValue(uid),
          currentUserStreamProvider.overrideWith((_) => Stream.value(user)),
          appSettingsProvider.overrideWith(
            (_) => Stream.value(
              AppSettings(
                timezone: 'Asia/Kolkata',
                createdAt: now,
                updatedAt: now,
              ),
            ),
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: sharedOverrides().cast(),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const VisitCheckInScreen(meetingId: 'mtg_test_visit'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Start Visit'), findsOneWidget);
        expect(find.text('CG Road, Ahmedabad'), findsOneWidget);
        expect(find.text('Capture Live Selfie'), findsOneWidget);

        await tester.ensureVisible(find.text('Capture Live Selfie'));
        await tester.tap(find.text('Capture Live Selfie'));
        await tester.pumpAndSettle();
        expect(find.text('Retake'), findsOneWidget);

        await tester.ensureVisible(find.text('Confirm Check-In'));
        await tester.tap(find.text('Confirm Check-In'));
        await tester.pumpAndSettle();

        expect(find.text('Visit Checked In'), findsWidgets);
        expect(find.text('Open in Google Maps'), findsOneWidget);
        expect(find.text('Check Out'), findsOneWidget);

        final visits = await repo.getVisits(uid);
        expect(visits.length, 1);

        // Verify VisitDetailScreen renders private storage path & coordinates
        await tester.pumpWidget(
          ProviderScope(
            overrides: sharedOverrides().cast(),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: VisitDetailScreen(visitId: visits.first.id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Visit Verification'), findsOneWidget);
        expect(find.textContaining('23.022500'), findsOneWidget);
        expect(
          find.textContaining('users/local_tester/visits/'),
          findsOneWidget,
        );

        // Verify VisitHistoryScreen renders visit & filters
        await tester.pumpWidget(
          ProviderScope(
            overrides: sharedOverrides().cast(),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const VisitHistoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Visit History'), findsOneWidget);
        expect(find.text('Ramesh Patel'), findsWidgets);

        // Verify ClientDetailScreen shows Visits tab
        await tester.pumpWidget(
          ProviderScope(
            overrides: sharedOverrides().cast(),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ClientDetailScreen(clientId: 'cli_patel'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Visits (1)'), findsOneWidget);
      },
    );

    testWidgets(
      'SmartMeet launch loading & error recovery view renders brand logo cleanly',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const SmartMeetLaunchView(),
          ),
        );
        expect(find.byType(SmartMeetLogo), findsOneWidget);
        expect(find.text('SmartMeet'), findsOneWidget);

        var retried = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: SmartMeetLaunchView(
              errorMessage: 'Storage unavailable',
              onRetry: () => retried = true,
            ),
          ),
        );
        expect(find.text('Storage unavailable'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        expect(retried, isTrue);
      },
    );
  });
}
