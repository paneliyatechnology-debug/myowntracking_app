import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/services/visit_verification_service.dart';
import 'package:my_own_follow/core/theme/app_theme.dart';
import 'package:my_own_follow/core/widgets/client_quick_picker.dart';
import 'package:my_own_follow/core/widgets/quick_create_sheet.dart';
import 'package:my_own_follow/data/models/client.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';
import 'package:my_own_follow/features/meetings/presentation/meeting_form_screen.dart';
import 'package:my_own_follow/features/visits/presentation/instant_visit_screen.dart';

Uint8List _fakeJpeg() {
  final image = img.Image(width: 64, height: 64);
  img.fill(image, color: img.ColorRgb8(180, 180, 180));
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}

class _FakeLocationAdapter implements LocationCaptureAdapter {
  @override
  Future<CapturedGpsData> captureCurrentLocation() async {
    return CapturedGpsData(
      latitude: 23.0300,
      longitude: 72.5800,
      accuracyMeters: 12.0,
      capturedAt: DateTime(2026, 12, 11, 15, 25),
      address: 'Navrangpura, Ahmedabad',
    );
  }
}

class _FakeSelfieAdapter implements SelfieCaptureAdapter {
  @override
  Future<Uint8List?> captureFrontCameraSelfie() async => _fakeJpeg();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QuickCreateSheet shows only New Visit and New Follow-up', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showQuickCreateSheet(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('New Visit'), findsOneWidget);
    expect(find.text('New Follow-up'), findsOneWidget);
    expect(find.text('New Meeting'), findsNothing);
  });

  testWidgets(
    'ClientQuickPicker supports selecting and unselecting via Clear and None',
    (tester) async {
      final now = DateTime.now();
      final clients = [
        Client(
          id: 'cli_1',
          userId: 'u1',
          name: 'Ramesh Patel',
          businessName: 'Patel Electronics',
          mobile: '9825011223',
          createdAt: now,
          updatedAt: now,
        ),
        Client(
          id: 'cli_2',
          userId: 'u1',
          name: 'Suresh Shah',
          businessName: 'Shah Mart',
          mobile: '9825099887',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      String selectedId = '';
      int clearCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Padding(
                padding: const EdgeInsets.all(16),
                child: ClientQuickPicker(
                  clients: clients,
                  selectedClientId: selectedId,
                  onSelected: (c) => setState(() => selectedId = c.id),
                  onCleared: () => setState(() {
                    selectedId = '';
                    clearCalls++;
                  }),
                ),
              ),
            ),
          ),
        ),
      );

      // Initially no Clear button shown
      expect(find.text('Clear'), findsNothing);

      // Select first client from dropdown
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Patel Electronics · Ramesh Patel').last);
      await tester.pumpAndSettle();

      expect(selectedId, 'cli_1');
      expect(find.text('Clear'), findsOneWidget);

      // Unselect using Clear button
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(selectedId, '');
      expect(clearCalls, 1);
      expect(find.text('Clear'), findsNothing);

      // Select again, then unselect via "— None (Enter New) —" item
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shah Mart · Suresh Shah').last);
      await tester.pumpAndSettle();
      expect(selectedId, 'cli_2');

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('— None (Enter New) —').last);
      await tester.pumpAndSettle();

      expect(selectedId, '');
      expect(clearCalls, 2);
    },
  );

  testWidgets(
    'InstantVisitScreen logs on-time visit without mobile/time pickers and optionally schedules re-meeting',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final user = await storage.ensureDemoUser();
      final repo = LocalSmartMeetRepository(storage);
      final verificationSvc = VisitVerificationService(
        locationAdapter: _FakeLocationAdapter(),
        selfieAdapter: _FakeSelfieAdapter(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            notificationServiceProvider.overrideWithValue(NotificationService()),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            visitVerificationServiceProvider.overrideWithValue(verificationSvc),
            currentUserStreamProvider.overrideWith((_) => Stream.value(user)),
            currentUserIdProvider.overrideWithValue(user.userId),
            clientsProvider.overrideWith((_) => Stream.value(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const InstantVisitScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Shows On-Time badge and auto-detected GPS address, no start/end time pickers
      expect(find.textContaining('On-Time'), findsOneWidget);
      expect(find.textContaining('Navrangpura, Ahmedabad'), findsOneWidget);
      expect(find.text('Start Time'), findsNothing);
      expect(find.text('End Time'), findsNothing);

      // Enter Shop Name & Discussion (leaving mobile blank!)
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Shop / Office Name *'),
        'Ganesh Hardware',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'What was discussed? *'),
        'Shared new catalog and wholesale rate card.',
      );

      // Take live selfie
      await tester.ensureVisible(find.text('Take Live Selfie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take Live Selfie'));
      await tester.pumpAndSettle();

      // Enable Re-meeting / Schedule Next
      await tester.ensureVisible(find.text('Re-meeting / Schedule Next?'));
      await tester.tap(find.text('Re-meeting / Schedule Next?'));
      await tester.pumpAndSettle();
      expect(find.text('Next Date'), findsOneWidget);
      expect(find.text('Next Time'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Next Meeting Note (Optional)'),
        'Carry quotation & samples',
      );

      await tester.tap(find.text('Save Visit & Schedule Next'));
      await tester.pumpAndSettle();

      final visits = await repo.getVisits(user.userId);
      final meetings = await repo.getMeetings(user.userId);
      final followups = await repo.getFollowups(user.userId);

      expect(visits.length, 1);
      expect(visits.first.businessName, 'Ganesh Hardware');
      expect(visits.first.visitStatus, VisitStatus.completed);
      expect(visits.first.notes, 'Shared new catalog and wholesale rate card.');

      expect(meetings.length, 1);
      expect(meetings.first.meetingType, EntryType.shopVisit);
      expect(meetings.first.status, MeetingStatus.completed);

      expect(followups.length, 1);
      expect(followups.first.businessName, 'Ganesh Hardware');
      expect(followups.first.description, 'Carry quotation & samples');
    },
  );

  testWidgets(
    'MeetingFormScreen creates streamlined Follow-up and links Followup record',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final user = await storage.ensureDemoUser();
      final repo = LocalSmartMeetRepository(storage);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            notificationServiceProvider.overrideWithValue(NotificationService()),
            smartMeetRepositoryProvider.overrideWithValue(repo),
            currentUserStreamProvider.overrideWith((_) => Stream.value(user)),
            currentUserIdProvider.overrideWithValue(user.userId),
            clientsProvider.overrideWith((_) => Stream.value(const [])),
            meetingsProvider.overrideWith((_) => Stream.value(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MeetingFormScreen(initialType: EntryType.followup),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bloat removed
      expect(find.text('Send Calendar Invitation'), findsNothing);
      expect(find.text('End Time'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Client / Visitor Name *'),
        'Mahesh Desai',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Purpose / Agenda'),
        'Payment & order confirmation',
      );

      await tester.tap(find.text('Save Follow-up'));
      await tester.pumpAndSettle();

      final meetings = await repo.getMeetings(user.userId);
      final followups = await repo.getFollowups(user.userId);
      expect(meetings.length, 1);
      expect(meetings.first.meetingType, EntryType.followup);
      expect(followups.length, 1);
      expect(followups.first.clientName, 'Mahesh Desai');
      expect(followups.first.description, 'Payment & order confirmation');
    },
  );
}
