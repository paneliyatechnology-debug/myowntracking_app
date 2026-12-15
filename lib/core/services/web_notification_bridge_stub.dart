class WebNotificationBridge {
  static bool get isSupported => false;

  static String get permissionStatus => 'unsupported';

  static Future<String> requestPermission() async => 'unsupported';

  static void showNotification({
    required String title,
    required String body,
    String? tag,
    String? payload,
    void Function(String payload)? onTap,
  }) {}

  static void listenForServiceWorkerClicks(void Function(String route) onRoute) {}
}
