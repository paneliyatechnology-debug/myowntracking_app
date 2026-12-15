import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/services/firebase_bootstrap.dart';
import 'firebase_options.dart';
import 'core/services/local_storage_service.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/smartmeet_logo.dart';
import 'data/providers/app_providers.dart';

Future<void> main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    final views = widgetsBinding.platformDispatcher.views;
    if (views.isNotEmpty) {
      final view = views.first;
      final shortestSide =
          view.physicalSize.shortestSide / view.devicePixelRatio;
      if (shortestSide < 600) {
        unawaited(
          SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ]),
        );
      }
    }
  }

  if (!kIsWeb && DefaultFirebaseOptions.isConfigured) {
    try {
      final active = await FirebaseBootstrap.initializeIfConfigured().timeout(
        const Duration(seconds: 10),
      );
      if (active) {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      }
    } catch (_) {}
  }

  runApp(const _StartupApp());
}

class _StartupApp extends StatefulWidget {
  const _StartupApp();
  @override
  State<_StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<_StartupApp> {
  final _clock = Stopwatch()..start();
  late Future<LocalStorageService> _startup;
  final _notifications = NotificationService();

  void _log(String event) {
    if (kDebugMode) {
      debugPrint('[STARTUP] $event ${_clock.elapsedMilliseconds}ms');
    }
  }

  @override
  void initState() {
    super.initState();
    _log('app_started');
    _startup = _initialize();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FlutterNativeSplash.remove();
      _log('first_frame_rendered');
    });
  }

  Future<LocalStorageService> _initialize() async {
    _log('firebase_init_started');
    final storage = LocalStorageService.create();
    final active = FirebaseBootstrap.isFirebaseActive
        ? true
        : await FirebaseBootstrap.initializeIfConfigured().timeout(
            const Duration(seconds: 15),
          );
    // Firebase is optional: an unconfigured platform must still be able to
    // launch the local workspace. This is particularly important for the web
    // build, where placeholder FlutterFire options intentionally mean cloud
    // services are unavailable.
    if (FirebaseBootstrap.platformSupported &&
        DefaultFirebaseOptions.isConfigured &&
        !active) {
      throw StateError(
        'Firebase is unavailable or not configured. Check your connection and configuration.',
      );
    }
    _log('firebase_init_completed');
    final local = await storage.timeout(const Duration(seconds: 10));
    _log('local_storage_completed');
    try {
      await _notifications.initialize().timeout(const Duration(seconds: 5));
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Notification initialization failed: $error');
      }
    }
    return local;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LocalStorageService>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(snapshot.data!),
              notificationServiceProvider.overrideWithValue(_notifications),
            ],
            child: const SmartMeetApp(),
          );
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: SmartMeetLaunchView(
            errorMessage: snapshot.hasError
                ? 'Unable to start SmartMeet. Check your connection and try again.'
                : null,
            onRetry: snapshot.hasError
                ? () => setState(() => _startup = _initialize())
                : null,
          ),
        );
      },
    );
  }
}
