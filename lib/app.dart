import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/services/web_notification_bridge.dart';
import 'core/theme/app_theme.dart';
import 'data/models/app_notification.dart';
import 'data/models/app_settings.dart';
import 'data/models/followup.dart';
import 'data/models/meeting.dart';
import 'data/models/visit.dart';
import 'data/providers/app_providers.dart';

class SmartMeetApp extends ConsumerStatefulWidget {
  const SmartMeetApp({super.key});

  @override
  ConsumerState<SmartMeetApp> createState() => _SmartMeetAppState();
}

class _SmartMeetAppState extends ConsumerState<SmartMeetApp>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _notifTapSub;
  StreamSubscription<dynamic>? _fgMsgSub;
  GoRouter? _attachedRouter;
  VoidCallback? _routerListener;
  bool _splashRemoved = false;
  String? _permissionRequestedUid;
  final ThemeData _lightTheme = AppTheme.light();
  final ThemeData _darkTheme = AppTheme.dark();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final notifService = ref.read(notificationServiceProvider);
    _notifTapSub = notifService.onNotificationTap.listen(
      _handleNotificationPayload,
    );
    _fgMsgSub = notifService.onForegroundMessage.listen((_) {
      unawaited(ref.read(smartMeetRepositoryProvider).refreshNotifications());
    });

    _attachedRouter = ref.read(appRouterProvider);
    _routerListener = () {
      if (mounted) unawaited(_flushPendingInitialRoute());
    };
    _attachedRouter!.routerDelegate.addListener(_routerListener!);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_flushPendingInitialRoute());
      // Do not strand Android on the native launch surface when profile
      // loading fails (for example, before an invitation is accepted).
      _removeNativeSplashOnce();
    });
  }

  Future<void> _flushPendingInitialRoute() async {
    final notifService = ref.read(notificationServiceProvider);
    await notifService.initializedFuture;
    if (!mounted) return;
    final uid = ref.read(currentUserIdProvider);
    if (uid == null || uid.isEmpty) return;
    final router = ref.read(appRouterProvider);
    final currentPath = router.routerDelegate.currentConfiguration.uri.path;
    if (currentPath == '/launch' || currentPath == '/auth') return;
    final initial = notifService.consumeInitialRoutePayload();
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleNotificationPayload(initial);
      });
    }
  }

  void _removeNativeSplashOnce() {
    if (_splashRemoved) return;
    _splashRemoved = true;
    try {
      FlutterNativeSplash.remove();
    } catch (_) {}
  }

  void _handleNotificationPayload(String payload) {
    final router = ref.read(appRouterProvider);
    if (payload.startsWith('route:')) {
      final route = payload.substring('route:'.length);
      if (route.startsWith('/followups')) {
        router.go(route);
      } else if (route.startsWith('/')) {
        router.push(route);
      }
      return;
    }
    if (payload.startsWith('visit:')) {
      final id = payload.substring('visit:'.length);
      if (id.isNotEmpty) router.push('/visits/$id');
    } else if (payload.startsWith('meeting:')) {
      final id = payload.substring('meeting:'.length);
      if (id.isNotEmpty) router.push('/meetings/$id');
    } else if (payload.startsWith('client:')) {
      final id = payload.substring('client:'.length);
      if (id.isNotEmpty) router.push('/clients/$id');
    } else if (payload.startsWith('followup:')) {
      final id = payload.substring('followup:'.length);
      router.go(id.isNotEmpty ? '/followups?followupId=$id' : '/followups');
    } else if (payload == 'notifications:' ||
        payload.startsWith('notifications:')) {
      router.push('/notifications');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final uid = ref.read(currentUserIdProvider);
      if (uid != null && uid.isNotEmpty) {
        ref.read(reminderEngineProvider).evaluateDueReminders(uid);
        unawaited(ref.read(smartMeetRepositoryProvider).refreshNotifications());
        unawaited(ref.read(authRepositoryProvider).syncPushToken());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_routerListener != null) {
      _attachedRouter?.routerDelegate.removeListener(_routerListener!);
    }
    _notifTapSub?.cancel();
    _fgMsgSub?.cancel();
    super.dispose();
  }

  SystemUiOverlayStyle _overlayStyle(bool darkMode) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: darkMode ? Brightness.light : Brightness.dark,
      statusBarBrightness: darkMode ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: darkMode
          ? Brightness.light
          : Brightness.dark,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final darkMode = ref.watch(darkModeProvider);

    ref.listen<AsyncValue<AppSettings>>(appSettingsProvider, (_, next) {
      final settings = next.asData?.value;
      if (settings != null) {
        ref.read(notificationServiceProvider).setTimezone(settings.timezone);
      }
    });

    // Release native splash immediately once initial auth check finishes
    ref.listen(currentUserStreamProvider, (_, next) {
      _removeNativeSplashOnce();
    });

    // Keep reminder engine synchronized with active user & request push perms
    ref.listen<String?>(currentUserIdProvider, (prev, next) {
      final engine = ref.read(reminderEngineProvider);
      if (next != null && next.isNotEmpty) {
        engine.startMonitoring(next);
        if (_permissionRequestedUid != next) {
          _permissionRequestedUid = next;
          if (kIsWeb) {
            // Avoid unprompted Notification.requestPermission() on Web page load
            // (Chrome auto-blocks ungestured prompts). Auto-sync when already
            // granted; otherwise the user enables via banner or Settings click.
            if (WebNotificationBridge.permissionStatus == 'granted') {
              unawaited(ref.read(authRepositoryProvider).syncPushToken());
            }
          } else {
            unawaited(
              ref
                  .read(notificationServiceProvider)
                  .requestPermissions()
                  .then((_) => ref.read(authRepositoryProvider).syncPushToken()),
            );
          }
        }
        unawaited(_flushPendingInitialRoute());
      } else {
        _permissionRequestedUid = null;
        engine.stopMonitoring();
      }
    });

    ref.listen<AsyncValue<List<AppNotification>>>(notificationsProvider, (
      _,
      next,
    ) {
      final uid = ref.read(currentUserIdProvider);
      final items = next.asData?.value;
      if (uid != null && uid.isNotEmpty && items != null) {
        unawaited(
          ref
              .read(reminderEngineProvider)
              .handleIncomingServerNotifications(uid, items),
        );
      }
    });

    ref.listen<AsyncValue<List<Visit>>>(visitsProvider, (_, next) {
      final actor = ref.read(currentUserStreamProvider).asData?.value;
      final items = next.asData?.value;
      if (actor != null && items != null) {
        unawaited(
          ref
              .read(reminderEngineProvider)
              .handleIncomingStaffVisits(
                actor,
                items,
                managedTeamMemberIds: ref.read(managedTeamMemberIdsProvider),
              ),
        );
      }
    });

    ref.listen<AsyncValue<List<Followup>>>(followupsProvider, (_, next) {
      final actor = ref.read(currentUserStreamProvider).asData?.value;
      final items = next.asData?.value;
      if (actor != null && items != null) {
        unawaited(
          ref
              .read(reminderEngineProvider)
              .handleIncomingStaffFollowups(
                actor,
                items,
                managedTeamMemberIds: ref.read(managedTeamMemberIdsProvider),
              ),
        );
      }
    });

    ref.listen<AsyncValue<List<Meeting>>>(meetingsProvider, (_, next) {
      final actor = ref.read(currentUserStreamProvider).asData?.value;
      final items = next.asData?.value;
      if (actor != null && items != null) {
        unawaited(
          ref
              .read(reminderEngineProvider)
              .handleIncomingStaffMeetings(
                actor,
                items,
                managedTeamMemberIds: ref.read(managedTeamMemberIdsProvider),
              ),
        );
      }
    });

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: darkMode ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      themeAnimationStyle: AnimationStyle.noAnimation,
      routerConfig: router,
      builder: (context, child) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: _overlayStyle(darkMode),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
