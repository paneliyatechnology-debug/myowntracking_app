import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_own_follow/app.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/constants/app_constants.dart';
import 'package:my_own_follow/core/widgets/app_shell.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Workflows 1-12: Register/Login, Create Client, Meeting & Shop Visit, Reminder, Notification -> Open Meeting, Status Update, Complete & Follow-up',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final notifService = NotificationService();
      final user = await storage.ensureDemoUser();
      final now = DateTime.now();
      final past = now.subtract(const Duration(days: 2)).toIso8601String();
      final timestamp = now.toIso8601String();
      final base = {
        'userId': user.userId,
        'companyId': user.companyId,
        'organizationId': user.organizationId,
        'createdAt': timestamp,
        'updatedAt': timestamp,
      };
      await storage.writeMapList(AppConstants.prefMeetings, [
        {
          ...base,
          'id': 'meeting_test',
          'clientId': 'client_test',
          'clientName': 'Shah Traders',
          'businessName': 'Shah Traders',
          'mobile': '9999999999',
          'meetingDate': timestamp,
          'startTime': '10:00',
        },
      ]);
      await storage.writeMapList(AppConstants.prefNotifications, [
        {
          ...base,
          'id': 'notification_test',
          'title': 'Shah Traders',
          'body': 'Meeting reminder',
          'meetingId': 'meeting_test',
          'scheduledAt': timestamp,
        },
      ]);
      await storage.writeMapList(AppConstants.prefFollowups, [
        {
          ...base,
          'id': 'followup_test',
          'meetingId': 'meeting_test',
          'clientId': 'client_test',
          'clientName': 'Karan Mehta',
          'followupDate': past,
          'followupTime': '10:00',
        },
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            notificationServiceProvider.overrideWithValue(notifService),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository(storage)),
          ],
          child: const SmartMeetApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Restore the local workspace with explicit test-only records.

      // Dashboard shows 2 compact sales overview cards, today's schedule & overdue strip
      expect(find.text('Visits'), findsOneWidget);
      expect(find.text('Follow-ups'), findsWidgets);
      expect(find.text('Overdue Follow-ups'), findsOneWidget);
      expect(find.text("Today's Schedule"), findsOneWidget);

      // 2. Create a Client via Clients tab
      await tester.tap(find.text('Clients').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Client').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Client Name *'),
        'Neha Desai',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Shop / Business Name'),
        'Desai Optics',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile Number *'),
        '+91 98250 55443',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save Client'));
      await tester.pumpAndSettle();
      expect(find.text('Neha Desai'), findsOneWidget);

      // 3. Quick Create + shows 2 options (New Visit & New Follow-up) and creates a Follow-up
      await tester.tap(find.text('Home').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton).first);
      await tester.pumpAndSettle();
      expect(find.text('New Visit'), findsOneWidget);
      expect(find.text('New Follow-up'), findsOneWidget);
      expect(find.text('New Meeting'), findsNothing);
      await tester.tap(find.text('New Follow-up'));
      await tester.pumpAndSettle();

      expect(find.text('1. Client / Visitor'), findsOneWidget);
      expect(find.text('2. Schedule & Purpose'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Client / Visitor Name *'),
        'Aarav Joshi',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile Number (Optional)'),
        '+91 98111 22334',
      );
      await tester.tap(find.text('Save Follow-up'));
      await tester.pumpAndSettle();
      expect(find.text('Aarav Joshi'), findsWidgets);

      // 4. Quick Create + -> New Visit opens InstantVisitScreen with On-Time badge (no time selection)
      await tester.tap(find.byType(FloatingActionButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Visit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('On-Time'), findsOneWidget);
      expect(find.text('1. Shop / Office Details'), findsOneWidget);
      expect(find.text('2. Live Selfie & Location'), findsOneWidget);
      expect(find.text('3. Visit Discussion'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 5-6 & 12. Open Notification Center and open related meeting from notification
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Notification Center'), findsOneWidget);
      final shahFinder = find.textContaining('Shah Traders');
      await tester.scrollUntilVisible(shahFinder, 200);
      expect(shahFinder, findsWidgets);
      await tester.tap(shahFinder.first);
      await tester.pumpAndSettle();
      expect(find.text('Update Status'), findsOneWidget);
      expect(find.text('Status Timeline'), findsOneWidget);

      // 7-9. Update status to Completed and create next follow-up
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Completed'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Completed'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Update Status'));
      await tester.pumpAndSettle();
      expect(find.text('Meeting Completed'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Create Follow-up'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create Follow-up'));
      await tester.pumpAndSettle();

      // Return to Dashboard and check Follow-ups tab (10-11)
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follow-ups').first);
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      await tester.tap(find.text('Overdue'));
      await tester.pumpAndSettle();
      expect(find.text('Karan Mehta'), findsWidgets);
    },
  );

  testWidgets(
    'SmartMeet responsive desktop/web layout renders sidebar and navigates modules',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final notifService = NotificationService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            notificationServiceProvider.overrideWithValue(notifService),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository(storage)),
          ],
          child: const SmartMeetApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Start Workspace'));
      await tester.pumpAndSettle();

      expect(find.text('WORKSPACE'), findsOneWidget);
      expect(find.text('INSIGHTS & SYSTEM'), findsOneWidget);
      expect(find.text('Reports & Analytics'), findsOneWidget);
      final sidebar = find.byType(AppSidebar);
      expect(tester.getTopLeft(sidebar).dy, 0);
      expect(tester.getSize(sidebar).height, 900);

      await tester.tap(find.text('Calendar').first);
      await tester.pumpAndSettle();
      expect(find.text('Month'), findsOneWidget);
      expect(find.text('Week'), findsOneWidget);
      expect(find.text('Day'), findsOneWidget);
      final calendarGrid = find.byType(GridView);
      expect(calendarGrid, findsOneWidget);
      expect(tester.getSize(calendarGrid).height, lessThan(350));

      tester.view.physicalSize = const Size(800, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reports & Analytics').first);
      await tester.pumpAndSettle();
      expect(find.text('Weekly Activity'), findsOneWidget);
    },
  );
}
