import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_own_follow/app.dart';
import 'package:my_own_follow/core/constants/app_constants.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/theme/app_colors.dart';
import 'package:my_own_follow/data/models/app_settings.dart';
import 'package:my_own_follow/data/providers/app_providers.dart';
import 'package:my_own_follow/data/repositories/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Switching theme light -> dark -> light works without error', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    await storage.ensureDemoUser();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository(storage)),
        ],
        child: const SmartMeetApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Go to More -> Settings
    await tester.tap(find.text('More').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Settings').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();

    // Toggle Dark Mode ON — switches in a single frame without waiting for network/disk
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dark Mode'));
    await tester.pump();
    final appAfterOn = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(appAfterOn.themeMode, ThemeMode.dark);
    expect(appAfterOn.themeAnimationDuration, Duration.zero);
    expect(appAfterOn.themeAnimationStyle, AnimationStyle.noAnimation);
    final darkCtx = tester.element(find.text('Dark Mode'));
    expect(Theme.of(darkCtx).brightness, Brightness.dark);
    expect(Theme.of(darkCtx).scaffoldBackgroundColor, AppColors.backgroundDark);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Toggle Dark Mode OFF (Dark -> White/Light) — instant single-frame switch
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dark Mode'));
    await tester.pump();
    final appAfterOff = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(appAfterOff.themeMode, ThemeMode.light);
    final lightCtx = tester.element(find.text('Dark Mode'));
    expect(Theme.of(lightCtx).brightness, Brightness.light);
    expect(
      Theme.of(lightCtx).scaffoldBackgroundColor,
      AppColors.backgroundLight,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets(
    'App launched in Dark Mode switches to Light Mode and continues working smoothly',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await LocalStorageService.create();
      final user = await storage.ensureDemoUser();
      final now = DateTime.now();
      await storage.writeMap(
        AppConstants.prefSettings,
        AppSettings(
          id: user.userId,
          userId: user.userId,
          darkMode: true,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            notificationServiceProvider
                .overrideWithValue(NotificationService()),
            authRepositoryProvider
                .overrideWithValue(LocalAuthRepository(storage)),
          ],
          child: const SmartMeetApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('More').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Settings').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(SwitchListTile, 'Dark Mode'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Navigate back and verify UI remains interactive
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').first);
      await tester.pumpAndSettle();
      expect(find.text('Visits'), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton).first);
      await tester.pumpAndSettle();
      expect(find.text('New Visit'), findsOneWidget);
      expect(find.text('New Follow-up'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
