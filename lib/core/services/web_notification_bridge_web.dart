import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

class WebNotificationBridge {
  static bool _swListenerRegistered = false;

  static bool get isSupported {
    try {
      return web.Notification.permission.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String get permissionStatus {
    try {
      return web.Notification.permission;
    } catch (_) {
      return 'denied';
    }
  }

  static Future<String> requestPermission() async {
    try {
      final result = await web.Notification.requestPermission().toDart;
      return result.toDart;
    } catch (_) {
      return 'denied';
    }
  }

  static void showNotification({
    required String title,
    required String body,
    String? tag,
    String? payload,
    void Function(String payload)? onTap,
  }) {
    try {
      if (web.Notification.permission != 'granted') return;
      final notif = web.Notification(
        title,
        web.NotificationOptions(
          body: body,
          tag: tag ?? 'smartmeet_reminder',
          icon: '/icons/Icon-192.png',
        ),
      );
      if (payload != null && payload.isNotEmpty && onTap != null) {
        notif.onclick = (web.Event event) {
          event.preventDefault();
          try {
            web.window.focus();
          } catch (_) {}
          try {
            notif.close();
          } catch (_) {}
          onTap(payload);
        }.toJS;
      }
    } catch (_) {}
  }

  static void listenForServiceWorkerClicks(
    void Function(String route) onRoute,
  ) {
    if (_swListenerRegistered) return;
    try {
      final sw = web.window.navigator.serviceWorker;
      sw.addEventListener(
        'message',
        (web.Event rawEvent) {
          try {
            final msgEvent = rawEvent as web.MessageEvent;
            final data = msgEvent.data;
            if (data == null || !data.isA<JSObject>()) return;
            final obj = data as JSObject;
            final typeVal = obj.getProperty<JSAny?>('type'.toJS);
            if (typeVal == null || !typeVal.isA<JSString>()) return;
            if ((typeVal as JSString).toDart != 'smartmeet_notification_click') {
              return;
            }
            final routeVal = obj.getProperty<JSAny?>('route'.toJS);
            if (routeVal != null && routeVal.isA<JSString>()) {
              final route = (routeVal as JSString).toDart.trim();
              if (route.isNotEmpty) {
                onRoute(route);
              }
            }
          } catch (_) {}
        }.toJS,
      );
      _swListenerRegistered = true;
    } catch (_) {}
  }
}
