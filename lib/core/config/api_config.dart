import 'package:flutter/foundation.dart';
import '../services/local_storage_service.dart';

class ApiConfig {
  ApiConfig._();

  static const String envApiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String envLanBaseUrl = String.fromEnvironment(
    'LAN_API_BASE_URL',
    defaultValue: 'http://192.168.1.112:3000/api/v1',
  );
  static const String envBackendMode =
      String.fromEnvironment('BACKEND_MODE', defaultValue: 'rest');

  static bool get isRestBackendEnabled =>
      envBackendMode.toLowerCase() != 'firebase';

  static String get defaultBaseUrl {
    if (envApiBaseUrl.trim().isNotEmpty) {
      return _normalizeBaseUrl(envApiBaseUrl);
    }
    if (kIsWeb) {
      return 'http://localhost:3000/api/v1';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      final lan = _normalizeBaseUrl(envLanBaseUrl);
      if (lan.isNotEmpty) return lan;
      return 'http://10.0.2.2:3000/api/v1';
    }
    return 'http://localhost:3000/api/v1';
  }

  static bool shouldAutoDiscover(LocalStorageService storage) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    if (envApiBaseUrl.trim().isNotEmpty) {
      return false;
    }
    return true;
  }

  static List<String> get androidAutoCandidates {
    final list = <String>[
      _normalizeBaseUrl(envLanBaseUrl),
      'http://10.0.2.2:3000/api/v1',
      'http://127.0.0.1:3000/api/v1',
    ];
    return list.where((u) => u.isNotEmpty).toSet().toList();
  }

  static String resolveBaseUrl(LocalStorageService storage) {
    return defaultBaseUrl;
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
