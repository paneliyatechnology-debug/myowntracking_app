import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';

class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _initialized = false;
  static String? _lastError;
  static Future<bool>? _pending;

  static bool get isFirebaseActive => _initialized;
  static String? get lastError => _lastError;

  static bool get platformSupported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static bool get googleAvailable =>
      _initialized &&
      (kIsWeb || defaultTargetPlatform == TargetPlatform.android);

  static Map<String, Object> get diagnostics => {
    'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
    'platformSupported': platformSupported,
    'firebaseConfigured': DefaultFirebaseOptions.isConfigured,
    'firebaseInitialized': _initialized,
    'emailPasswordAvailable': _initialized,
    'googleAvailable': googleAvailable,
    'googleOAuthConfigured': kIsWeb
        ? DefaultFirebaseOptions.isConfigured
        : defaultTargetPlatform == TargetPlatform.android,
    if (_lastError != null)
      'initializationError': 'Firebase initialization failed',
  };

  static Future<bool> initializeIfConfigured() {
    if (_initialized) return Future.value(true);
    if (!DefaultFirebaseOptions.isConfigured) {
      return Future.value(false);
    }
    return _pending ??= _initialize();
  }

  static Future<bool> _initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      if (!kIsWeb) {
        try {
          FirebaseFirestore.instance.settings = const Settings(
            persistenceEnabled: true,
            cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
          );
        } catch (_) {
          // Firestore settings cannot be changed once started in the isolate.
        }
      }
      _initialized = true;
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = e.toString();
      debugPrint('Firebase initialization skipped: $e');
      return false;
    } finally {
      _pending = null;
    }
  }
}
