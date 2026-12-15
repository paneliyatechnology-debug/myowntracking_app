import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';
import '../../data/models/app_notification.dart';
import '../../data/models/enums.dart';
import '../../data/models/meeting.dart';
import 'firebase_bootstrap.dart';
import 'local_storage_service.dart';
import 'web_notification_bridge.dart';

/// Top-level background/terminated FCM handler required on Android.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await FirebaseBootstrap.initializeIfConfigured();
    // When `message.notification != null`, Android FCM displays the system tray
    // notification automatically in background/terminated states. Only render a
    // local notification here for data-only messages to prevent duplicates.
    if (message.notification == null && message.data.isNotEmpty) {
      final svc = NotificationService();
      await svc.initialize(registerFcmListeners: false);
      final hasVisit = (message.data['visitId']?.toString() ?? '').isNotEmpty;
      final title = message.data['title']?.toString().isNotEmpty == true
          ? message.data['title'].toString()
          : (hasVisit ? 'Approve Visit' : 'SmartMeet Update');
      final body = message.data['body']?.toString().isNotEmpty == true
          ? message.data['body'].toString()
          : (hasVisit
                ? 'Staff submitted a visit. Tap to inspect & approve.'
                : '');
      final notifKey =
          message.data['notificationId']?.toString().isNotEmpty == true
          ? message.data['notificationId'].toString()
          : (message.messageId ?? '${message.hashCode}');
      final explicitChannel = message.data['channelId']?.toString() ?? '';
      final channelId = explicitChannel.isNotEmpty
          ? explicitChannel
          : NotificationService.channelIdForTypeKey(
              message.data['eventType']?.toString() ??
                  message.data['type']?.toString(),
            );
      await svc.showImmediate(
        id: notifKey.hashCode.abs() % 800000 + 50000,
        title: title,
        body: body,
        channelId: channelId,
        payload: NotificationService.payloadFromMessageData(message.data),
      );
    }
  } catch (e) {
    debugPrint('FCM background handler warning: $e');
  }
}

class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _tapController =
      StreamController<String>.broadcast();
  final StreamController<RemoteMessage> _foregroundMessageController =
      StreamController<RemoteMessage>.broadcast();
  final Map<String, DateTime> _recentlyDisplayed = {};

  bool _initialized = false;
  bool _initializing = false;
  bool _fcmListenersWired = false;
  final Completer<void> _initCompleter = Completer<void>();
  String? initialRoutePayload;
  AuthorizationStatus? _lastAuthorizationStatus;
  StreamSubscription<String>? _tokenRefreshSub;
  String? _syncedUserId;

  bool get isPermissionDenied =>
      _lastAuthorizationStatus == AuthorizationStatus.denied;

  Future<void> get initializedFuture =>
      _initializing ? _initCompleter.future : Future.value();

  String? consumeInitialRoutePayload() {
    final p = initialRoutePayload;
    initialRoutePayload = null;
    return p;
  }

  Stream<String> get onNotificationTap => _tapController.stream;

  Stream<RemoteMessage> get onForegroundMessage =>
      _foregroundMessageController.stream;

  void markDisplayed(String key) {
    if (key.isEmpty) return;
    final now = DateTime.now();
    _recentlyDisplayed.removeWhere(
      (_, ts) => now.difference(ts) > const Duration(minutes: 2),
    );
    _recentlyDisplayed[key] = now;
  }

  bool wasRecentlyDisplayed(
    String key, {
    Duration window = const Duration(seconds: 45),
  }) {
    if (key.isEmpty) return false;
    final ts = _recentlyDisplayed[key];
    if (ts == null) return false;
    return DateTime.now().difference(ts) <= window;
  }

  static String channelIdForTypeKey(String? typeKey) {
    final key = (typeKey ?? '').toLowerCase();
    if (key.startsWith('visit_') ||
        key == 'employee_checkin' ||
        key == 'employee_checkout') {
      return AppConstants.androidChannelVisitsId;
    }
    if (key.startsWith('meeting_') ||
        key == 'new_meeting_created' ||
        key == 'new_meeting_assigned' ||
        key == 'rescheduled_meeting' ||
        key == 'cancelled_meeting' ||
        key == 'upcoming_meeting' ||
        key == 'attachment_added' ||
        key == 'calendar_invitation_sent') {
      return AppConstants.androidChannelMeetingsId;
    }
    if (key.startsWith('followup_') ||
        key == 'next_followup_created' ||
        key == 'overdue_reminder') {
      return AppConstants.androidChannelFollowupsId;
    }
    if (key.startsWith('client_') ||
        key == 'team_activity' ||
        key == 'admin_announcement' ||
        key == 'system_notification') {
      return AppConstants.androidChannelSystemId;
    }
    return AppConstants.androidChannelId;
  }

  static String? payloadFromMessageData(Map<String, dynamic> data) {
    final navRoute =
        AppNotification.normalizeRoute(data['navigationRoute']?.toString()) ??
        AppNotification.normalizeRoute(data['deepLink']?.toString());
    if (navRoute != null) {
      return 'route:$navRoute';
    }
    final action = data['action']?.toString() ?? '';
    final eventType =
        data['eventType']?.toString() ?? data['type']?.toString() ?? '';
    final visitId = data['visitId']?.toString() ?? '';
    if (visitId.isNotEmpty) {
      if (eventType == 'visit_selfie_uploaded') {
        return 'route:/visits/$visitId?section=selfie';
      }
      if (eventType == 'visit_checked_in' ||
          eventType == 'visit_location_captured') {
        return 'route:/visits/$visitId?section=location';
      }
      return 'visit:$visitId';
    }
    final meetingId = data['meetingId']?.toString() ?? '';
    if (meetingId.isNotEmpty) return 'meeting:$meetingId';
    final followupId =
        data['followupId']?.toString() ?? data['followUpId']?.toString() ?? '';
    if (followupId.isNotEmpty) return 'followup:$followupId';
    final clientId = data['clientId']?.toString() ?? '';
    if (clientId.isNotEmpty) return 'client:$clientId';
    final title = data['title']?.toString() ?? '';
    if (action == 'open_notifications' ||
        eventType.isNotEmpty ||
        title.isNotEmpty) {
      return 'notifications:';
    }
    return null;
  }

  Future<void> initialize({
    String timezoneName = 'Asia/Kolkata',
    bool registerFcmListeners = true,
  }) async {
    if (_initialized) return;
    if (_initializing) return _initCompleter.future;
    _initializing = true;

    try {
      tz_data.initializeTimeZones();
      setTimezone(timezoneName);

      if (kIsWeb) {
        WebNotificationBridge.listenForServiceWorkerClicks((route) {
          final normalized = route.startsWith('/') ? route : '/$route';
          _tapController.add('route:$normalized');
        });
      } else {
        const androidSettings = AndroidInitializationSettings(
          '@drawable/ic_stat_smartmeet',
        );
        const iosSettings = DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );

        const settings = InitializationSettings(
          android: androidSettings,
          iOS: iosSettings,
        );

        try {
          await _plugin.initialize(
            settings: settings,
            onDidReceiveNotificationResponse: (response) {
              final payload = response.payload;
              if (payload != null && payload.isNotEmpty) {
                _tapController.add(payload);
              }
            },
          );

          await _createAndroidChannels();

          final launchDetails = await _plugin.getNotificationAppLaunchDetails();
          if (launchDetails?.didNotificationLaunchApp == true) {
            final launchPayload = launchDetails?.notificationResponse?.payload;
            if (launchPayload != null && launchPayload.isNotEmpty) {
              initialRoutePayload = launchPayload;
            }
          }
        } catch (e) {
          debugPrint('Local notifications init warning: $e');
        }
      }

      if (registerFcmListeners && FirebaseBootstrap.isFirebaseActive) {
        await _wireFirebaseMessaging();
      }

      _initialized = true;
    } finally {
      _initializing = false;
      if (!_initCompleter.isCompleted) {
        _initCompleter.complete();
      }
    }
  }

  Future<void> _createAndroidChannels() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImpl == null) return;

    const channels = [
      AndroidNotificationChannel(
        AppConstants.androidChannelId,
        AppConstants.androidChannelName,
        description: AppConstants.androidChannelDesc,
        importance: Importance.max,
        enableVibration: true,
        playSound: true,
      ),
      AndroidNotificationChannel(
        AppConstants.androidChannelMeetingsId,
        AppConstants.androidChannelMeetingsName,
        description: AppConstants.androidChannelMeetingsDesc,
        importance: Importance.high,
        enableVibration: true,
        playSound: true,
      ),
      AndroidNotificationChannel(
        AppConstants.androidChannelVisitsId,
        AppConstants.androidChannelVisitsName,
        description: AppConstants.androidChannelVisitsDesc,
        importance: Importance.max,
        enableVibration: true,
        playSound: true,
      ),
      AndroidNotificationChannel(
        AppConstants.androidChannelFollowupsId,
        AppConstants.androidChannelFollowupsName,
        description: AppConstants.androidChannelFollowupsDesc,
        importance: Importance.max,
        enableVibration: true,
        playSound: true,
      ),
      AndroidNotificationChannel(
        AppConstants.androidChannelSystemId,
        AppConstants.androidChannelSystemName,
        description: AppConstants.androidChannelSystemDesc,
        importance: Importance.defaultImportance,
      ),
    ];

    for (final ch in channels) {
      await androidImpl.createNotificationChannel(ch);
    }
  }

  Future<void> _wireFirebaseMessaging() async {
    if (_fcmListenersWired) return;
    try {
      final messaging = FirebaseMessaging.instance;
      _fcmListenersWired = true;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final title =
            message.notification?.title ??
            message.data['title']?.toString() ??
            'SmartMeet Reminder';
        final body =
            message.notification?.body ??
            message.data['body']?.toString() ??
            '';
        final eventIdKey = message.data['eventId']?.toString() ?? '';
        final notifIdKey = message.data['notificationId']?.toString() ?? '';
        final dedupKey = eventIdKey.isNotEmpty
            ? eventIdKey
            : notifIdKey.isNotEmpty
            ? notifIdKey
            : (message.messageId?.isNotEmpty == true
                  ? message.messageId!
                  : '$title|$body|${message.data['type']}|${message.data['meetingId']}|${message.data['visitId']}');
        if (wasRecentlyDisplayed(dedupKey)) return;
        markDisplayed(dedupKey);
        if (eventIdKey.isNotEmpty) {
          markDisplayed(eventIdKey);
        }
        if (notifIdKey.isNotEmpty) {
          markDisplayed(notifIdKey);
        }

        final explicitChannel = message.data['channelId']?.toString() ?? '';
        final resolvedChannelId = explicitChannel.isNotEmpty
            ? explicitChannel
            : channelIdForTypeKey(
                message.data['eventType']?.toString() ??
                    message.data['type']?.toString(),
              );

        if (!_foregroundMessageController.isClosed) {
          _foregroundMessageController.add(message);
        }

        showImmediate(
          id: dedupKey.hashCode.abs() % 800000 + 50000,
          title: title,
          body: body,
          channelId: resolvedChannelId,
          payload: payloadFromMessageData(message.data),
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final payload = payloadFromMessageData(message.data);
        if (payload != null) {
          _tapController.add(payload);
        }
      });

      final initialMsg = await messaging.getInitialMessage();
      if (initialMsg != null) {
        final payload = payloadFromMessageData(initialMsg.data);
        if (payload != null) {
          initialRoutePayload = payload;
        }
      }
    } catch (e) {
      _fcmListenersWired = false;
      debugPrint('FCM foreground wiring warning: $e');
    }
  }

  void setTimezone(String timezoneName) {
    try {
      tz.setLocalLocation(tz.getLocation(timezoneName));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb) {
      try {
        final status = await WebNotificationBridge.requestPermission();
        final granted = status == 'granted';
        _lastAuthorizationStatus = granted
            ? AuthorizationStatus.authorized
            : AuthorizationStatus.denied;
        return granted;
      } catch (_) {
        return false;
      }
    }

    var fcmGranted = true;
    if (FirebaseBootstrap.isFirebaseActive) {
      try {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: false,
        );
        _lastAuthorizationStatus = settings.authorizationStatus;
        fcmGranted =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
      } catch (e) {
        debugPrint('FCM permission request skipped: $e');
      }
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final androidImpl = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await androidImpl?.requestNotificationsPermission();
        await androidImpl?.requestExactAlarmsPermission();
        final localGranted = granted ?? true;
        if (!localGranted) {
          _lastAuthorizationStatus = AuthorizationStatus.denied;
        }
        return fcmGranted && localGranted;
      } catch (e) {
        debugPrint('Android notification permission check skipped: $e');
        return false;
      }
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final iosImpl = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final granted = await iosImpl?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return fcmGranted && (granted ?? true);
      } catch (e) {
        debugPrint('iOS notification permission check skipped: $e');
        return false;
      }
    }

    return fcmGranted;
  }

  String resolveDeviceId(LocalStorageService? storage) {
    final existing = storage
        ?.readMap(AppConstants.prefDeviceId)?['deviceId']
        ?.toString();
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = 'dev_${const Uuid().v4().substring(0, 12)}';
    unawaited(
      storage?.writeMap(AppConstants.prefDeviceId, {'deviceId': generated}),
    );
    return generated;
  }

  Future<String?> getFcmToken() async {
    if (!FirebaseBootstrap.isFirebaseActive) return null;
    if (kIsWeb && WebNotificationBridge.permissionStatus == 'denied') {
      return null;
    }
    Future<String?> fetchToken() => FirebaseMessaging.instance
        // ignore: deprecated_member_use
        .getToken(
          vapidKey: kIsWeb && AppConstants.firebaseWebVapidKey.isNotEmpty
              ? AppConstants.firebaseWebVapidKey
              : null,
        )
        .timeout(const Duration(seconds: 12), onTimeout: () => null);
    try {
      // ignore: deprecated_member_use
      final token = await fetchToken();
      if (token != null && token.trim().isNotEmpty) {
        return token.trim();
      }
    } catch (e) {
      if (kIsWeb && e.toString().toLowerCase().contains('service worker')) {
        await Future<void>.delayed(const Duration(milliseconds: 650));
        try {
          final retryToken = await fetchToken();
          if (retryToken != null && retryToken.trim().isNotEmpty) {
            return retryToken.trim();
          }
        } catch (retryErr) {
          debugPrint('FCM web getToken retry warning: $retryErr');
        }
      }
      debugPrint('FCM getToken warning: $e');
    }
    return null;
  }

  Future<String?> syncFcmTokenForUser({
    required String userId,
    LocalStorageService? storage,
    FirebaseFirestore? firestore,
    String companyId = '',
  }) async {
    if (userId.isEmpty || !FirebaseBootstrap.isFirebaseActive) return null;
    final db = firestore ?? FirebaseFirestore.instance;

    if (_syncedUserId != userId) {
      await _tokenRefreshSub?.cancel();
      _syncedUserId = userId;
      // ignore: deprecated_member_use
      _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((
        newToken,
      ) {
        if (newToken.trim().isNotEmpty) {
          unawaited(
            _upsertDeviceToken(
              userId: userId,
              token: newToken.trim(),
              storage: storage,
              firestore: db,
              companyId: companyId,
            ),
          );
        }
      });
    }

    final token = await getFcmToken();
    if (token != null && token.isNotEmpty) {
      await _upsertDeviceToken(
        userId: userId,
        token: token,
        storage: storage,
        firestore: db,
        companyId: companyId,
      );
      return token;
    }
    return null;
  }

  Future<void> _upsertDeviceToken({
    required String userId,
    required String token,
    LocalStorageService? storage,
    required FirebaseFirestore firestore,
    String companyId = '',
  }) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) return;
    final deviceId = resolveDeviceId(storage);
    final cached = storage?.readMap(AppConstants.prefDeviceId);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final createdAt = cached?['deviceCreatedAt']?.toString().isNotEmpty == true
        ? cached!['deviceCreatedAt'].toString()
        : nowIso;

    unawaited(
      storage?.writeMap(AppConstants.prefDeviceId, {
        'deviceId': deviceId,
        'deviceCreatedAt': createdAt,
        'lastFcmToken': cleanToken,
        'userId': userId,
      }),
    );

    await firestore.collection(AppConstants.colUsers).doc(userId).set({
      'fcmTokens': FieldValue.arrayUnion([cleanToken]),
      'updatedAt': nowIso,
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await firestore
        .collection(AppConstants.colUsers)
        .doc(userId)
        .collection('devices')
        .doc(deviceId)
        .set({
          'deviceId': deviceId,
          'userId': userId,
          if (companyId.isNotEmpty) 'companyId': companyId,
          'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
          'fcmToken': cleanToken,
          'appVersion': AppConstants.appVersion,
          'isActive': true,
          'active': true,
          'permissionGranted': !isPermissionDenied,
          'createdAt': createdAt,
          'updatedAt': nowIso,
          'lastSeenAt': nowIso,
        }, SetOptions(merge: true));
  }

  Future<void> deactivateFcmTokenForUser({
    required String userId,
    LocalStorageService? storage,
    FirebaseFirestore? firestore,
  }) async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    if (_syncedUserId == userId) {
      _syncedUserId = null;
    }
    if (userId.isEmpty || !FirebaseBootstrap.isFirebaseActive) return;
    final db = firestore ?? FirebaseFirestore.instance;
    try {
      final cachedDevice = storage?.readMap(AppConstants.prefDeviceId);
      var token = cachedDevice?['lastFcmToken']?.toString() ?? '';
      if (token.isEmpty) {
        token = (await getFcmToken()) ?? '';
      }
      final deviceId = resolveDeviceId(storage);
      final nowIso = DateTime.now().toUtc().toIso8601String();
      if (token.isNotEmpty) {
        await db.collection(AppConstants.colUsers).doc(userId).set({
          'fcmTokens': FieldValue.arrayRemove([token]),
          'updatedAt': nowIso,
        }, SetOptions(merge: true));
      }
      await db
          .collection(AppConstants.colUsers)
          .doc(userId)
          .collection('devices')
          .doc(deviceId)
          .set({
            'deviceId': deviceId,
            'fcmToken': '',
            'isActive': false,
            'active': false,
            'updatedAt': nowIso,
            'lastSeenAt': nowIso,
            'deactivatedAt': nowIso,
          }, SetOptions(merge: true));
      await storage?.writeMap(AppConstants.prefDeviceId, {
        'deviceId': deviceId,
        if (cachedDevice?['deviceCreatedAt'] != null)
          'deviceCreatedAt': cachedDevice!['deviceCreatedAt'],
      });
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('FCM token deactivation warning: $e');
    }
  }

  Future<void> showImmediate({
    required int id,
    required String title,
    required String body,
    String channelId = AppConstants.androidChannelId,
    String? payload,
  }) async {
    if (!_initialized) return;
    if (kIsWeb) {
      WebNotificationBridge.showNotification(
        title: title,
        body: body,
        tag: payload ?? 'smartmeet_$id',
        payload: payload,
        onTap: (tapPayload) {
          if (!_tapController.isClosed) {
            _tapController.add(tapPayload);
          }
        },
      );
      return;
    }

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _detailsForChannel(channelId),
        payload: payload,
      );
    } catch (e) {
      debugPrint('Failed to show notification: $e');
    }
  }

  Future<void> scheduleReminder({
    required int notificationId,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required String payload,
    String channelId = AppConstants.androidChannelId,
    RepeatFrequency repeatFrequency = RepeatFrequency.never,
  }) async {
    if (!_initialized || kIsWeb) return;

    final now = DateTime.now();
    if (!scheduledAt.isAfter(now)) return;

    try {
      final tzTime = tz.TZDateTime.from(scheduledAt, tz.local);
      DateTimeComponents? matchComponents;
      if (repeatFrequency == RepeatFrequency.daily) {
        matchComponents = DateTimeComponents.time;
      } else if (repeatFrequency == RepeatFrequency.weekly) {
        matchComponents = DateTimeComponents.dayOfWeekAndTime;
      } else if (repeatFrequency == RepeatFrequency.monthly) {
        matchComponents = DateTimeComponents.dayOfMonthAndTime;
      }

      await _plugin.zonedSchedule(
        id: notificationId,
        title: title,
        body: body,
        scheduledDate: tzTime,
        notificationDetails: _detailsForChannel(channelId),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: matchComponents,
        payload: payload,
      );
    } catch (e) {
      debugPrint('Failed to schedule notification #$notificationId: $e');
    }
  }

  Future<void> scheduleMeetingReminders(Meeting meeting) async {
    await cancelMeetingReminders(meeting);
    if (!meeting.reminderEnabled || meeting.status.isClosed) {
      return;
    }

    final channelId = meeting.meetingType.isVisit
        ? AppConstants.androidChannelVisitsId
        : AppConstants.androidChannelId;

    for (final reminder in meeting.reminders) {
      if (reminder.cancelled ||
          reminder.triggered ||
          reminder.channelType == NotificationChannelType.inApp) {
        continue;
      }
      final trigger = reminder.effectiveTriggerTime;
      if (!trigger.isAfter(DateTime.now())) continue;

      final subtitle = meeting.businessName.isNotEmpty
          ? '${meeting.clientName} (${meeting.businessName})'
          : meeting.clientName;

      await scheduleReminder(
        notificationId: reminder.notificationId,
        title: '${meeting.meetingType.label} Reminder: $subtitle',
        body: meeting.purpose.isNotEmpty
            ? '${meeting.purpose} • ${meeting.startTime}'
            : 'Scheduled at ${meeting.startTime}',
        scheduledAt: trigger,
        payload: 'meeting:${meeting.id}',
        channelId: channelId,
        repeatFrequency: reminder.repeatFrequency,
      );
    }
  }

  Future<void> cancelNotification(int id) async {
    if (!_initialized || kIsWeb) return;
    try {
      await _plugin.cancel(id: id);
    } catch (e) {
      debugPrint('Failed to cancel notification #$id: $e');
    }
  }

  Future<void> cancelMeetingReminders(Meeting meeting) async {
    for (final reminder in meeting.reminders) {
      await cancelNotification(reminder.notificationId);
    }
  }

  NotificationDetails _detailsForChannel(String channelId) {
    final (name, desc, imp, pri) = switch (channelId) {
      AppConstants.androidChannelMeetingsId => (
        AppConstants.androidChannelMeetingsName,
        AppConstants.androidChannelMeetingsDesc,
        Importance.high,
        Priority.high,
      ),
      AppConstants.androidChannelVisitsId => (
        AppConstants.androidChannelVisitsName,
        AppConstants.androidChannelVisitsDesc,
        Importance.max,
        Priority.max,
      ),
      AppConstants.androidChannelFollowupsId => (
        AppConstants.androidChannelFollowupsName,
        AppConstants.androidChannelFollowupsDesc,
        Importance.max,
        Priority.max,
      ),
      AppConstants.androidChannelSystemId => (
        AppConstants.androidChannelSystemName,
        AppConstants.androidChannelSystemDesc,
        Importance.defaultImportance,
        Priority.defaultPriority,
      ),
      _ => (
        AppConstants.androidChannelName,
        AppConstants.androidChannelDesc,
        Importance.max,
        Priority.high,
      ),
    };

    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        name,
        channelDescription: desc,
        icon: '@drawable/ic_stat_smartmeet',
        importance: imp,
        priority: pri,
        enableVibration: true,
        playSound: true,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _tapController.close();
    _foregroundMessageController.close();
  }
}
