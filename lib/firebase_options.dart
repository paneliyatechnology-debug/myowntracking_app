import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase platform configuration.
/// Android is configured from `android/app/google-services.json` for project
/// `smartmeet-client-manager`. Run `flutterfire configure` if adding Web/iOS.
class DefaultFirebaseOptions {
  static bool get isConfigured =>
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      !currentPlatform.apiKey.startsWith('REPLACE_WITH_');

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('Firebase is not configured for this platform.');
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBjVjh0U_KroPQ0pys2W5JCfA7jaxrFBLg',
    appId: '1:807630639895:web:cc873da3092bddccdddd52',
    messagingSenderId: '807630639895',
    projectId: 'smartmeet-client-manager',
    authDomain: 'smartmeet-client-manager.firebaseapp.com',
    storageBucket: 'smartmeet-client-manager.firebasestorage.app',
    measurementId: 'G-1D3MMM2445',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDllTbLXWbwB9fU-B_8U3yfrEtLc1Yla0k',
    appId: '1:807630639895:android:8f8e03eb3f60900cdddd52',
    messagingSenderId: '807630639895',
    projectId: 'smartmeet-client-manager',
    storageBucket: 'smartmeet-client-manager.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'REPLACE_WITH_IOS_API_KEY',
    appId: 'REPLACE_WITH_IOS_APP_ID',
    messagingSenderId: '807630639895',
    projectId: 'smartmeet-client-manager',
    storageBucket: 'smartmeet-client-manager.firebasestorage.app',
    iosBundleId: 'com.jaydeep.myownfollow.myOwnFollow',
  );
}
