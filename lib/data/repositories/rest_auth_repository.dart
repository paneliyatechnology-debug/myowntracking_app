import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/firebase_bootstrap.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/rest_api_client.dart';
import '../models/enums.dart';
import '../models/user_profile.dart';
import 'auth_repository.dart';

class RestAuthRepository implements AuthRepository {
  RestAuthRepository(
    this._api,
    this._storage, {
    GoogleAuthAdapter? googleAdapter,
  }) : _google = googleAdapter ?? GoogleSignInAdapter();

  final RestApiClient _api;
  final LocalStorageService _storage;
  final GoogleAuthAdapter _google;

  final StreamController<UserProfile?> _controller =
      StreamController<UserProfile?>.broadcast();
  StreamSubscription<String>? _tokenRefreshSub;
  UserProfile? _cached;

  bool get _isDemoMode =>
      _storage.readMap(AppConstants.prefAuthMode)?['mode'] == 'demo';

  static UserProfile profileFromBackendJson(Map<String, dynamic> raw) {
    final now = DateTime.now();
    final role = UserRole.fromKey(raw['role']?.toString());
    final compId = raw['companyId']?.toString() ?? '';
    final compName = raw['companyName']?.toString() ?? '';
    final compCode = raw['companyCode']?.toString() ?? '';
    final uid = raw['id']?.toString() ?? raw['userId']?.toString() ?? '';

    return UserProfile(
      id: uid,
      userId: uid,
      name: raw['fullName']?.toString() ?? raw['name']?.toString() ?? 'SmartMeet User',
      email: raw['email']?.toString() ?? '',
      phone: raw['phone']?.toString() ?? '',
      companyName: compName,
      companyCode: compCode,
      roleTitle: raw['jobTitle']?.toString() ?? role.label,
      photoUrl: raw['avatarUrl']?.toString() ?? '',
      companyId: compId.isNotEmpty ? compId : (uid.isNotEmpty ? 'org_$uid' : ''),
      organizationId: compId.isNotEmpty ? compId : (uid.isNotEmpty ? 'org_$uid' : ''),
      organizationName: compName,
      role: role,
      orgRole: role.toOrgRole(),
      teamId: raw['teamId']?.toString() ?? '',
      managerId: raw['managerId']?.toString() ?? '',
      isActive: raw['isActive'] != false,
      authProvider: raw['googleSub'] != null ? 'google' : 'email',
      joinedAt: raw['joinedAt'] != null
          ? DateTime.tryParse(raw['joinedAt'].toString())?.toLocal()
          : null,
      createdAt: (DateTime.tryParse(raw['createdAt']?.toString() ?? '') ?? now)
          .toLocal(),
      updatedAt: (DateTime.tryParse(raw['updatedAt']?.toString() ?? '') ?? now)
          .toLocal(),
    );
  }

  Future<void> handleSessionExpired() async {
    if (_isDemoMode) return;
    _cached = null;
    await _storage.writeMap(AppConstants.prefUser, null);
    await _api.clearTokens();
    _controller.add(null);
  }

  Future<void> publishUpdatedProfile(UserProfile profile) async {
    _cached = profile;
    await _storage.writeMap(AppConstants.prefUser, profile.toMap());
    _controller.add(profile);
  }

  @override
  Stream<UserProfile?> watchCurrentUser() async* {
    yield await getCurrentUser();
    yield* _controller.stream;
  }

  @override
  Future<UserProfile?> getCurrentUser() async {
    final storedMap = _storage.readMap(AppConstants.prefUser);
    final storedUid = storedMap?['userId']?.toString() ?? '';
    if (_isDemoMode ||
        (storedUid.startsWith('local_') &&
            (_api.accessToken == null || _api.accessToken!.isEmpty))) {
      _cached = storedMap != null ? UserProfile.fromMap(storedMap) : null;
      return _cached;
    }

    final token = _api.accessToken;
    if (token == null || token.isEmpty) {
      final cachedMap = _storage.readMap(AppConstants.prefUser);
      if (cachedMap != null && _api.refreshToken != null) {
        _cached = UserProfile.fromMap(cachedMap);
      } else {
        _cached = null;
        return null;
      }
    }

    try {
      final raw = await _api.get('/users/me');
      if (raw is Map<String, dynamic>) {
        final profile = profileFromBackendJson(raw);
        await publishUpdatedProfile(profile);
        _listenForTokenRefresh();
        unawaited(_syncFcmToken());
        return profile;
      }
    } on RestApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        await handleSessionExpired();
        return null;
      }
    } catch (_) {
      // Allow cached user when backend is temporarily unreachable.
      final map = _storage.readMap(AppConstants.prefUser);
      if (map != null) {
        _cached = UserProfile.fromMap(map);
        return _cached;
      }
    }
    return _cached;
  }

  @override
  Future<UserProfile> signInWithEmail(
    String email,
    String password, {
    String companyCode = '',
  }) async {
    final res = await _api.post(
      '/auth/login',
      authenticated: false,
      body: {
        'companyCode': companyCode.trim().toUpperCase(),
        'email': email.trim(),
        'password': password,
        'deviceName': defaultTargetPlatform.name,
      },
    );
    return _completeAuthResponse(Map<String, dynamic>.from(res as Map));
  }

  Future<UserProfile> claimInvite({
    required String inviteToken,
    required String password,
    String fullName = '',
  }) async {
    final res = await _api.post(
      '/auth/claim-invite',
      authenticated: false,
      body: {
        'inviteToken': inviteToken.trim().toUpperCase(),
        'password': password,
        if (fullName.trim().isNotEmpty) 'fullName': fullName.trim(),
        'deviceName': defaultTargetPlatform.name,
      },
    );
    return _completeAuthResponse(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<UserProfile> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String phone = '',
    String companyName = '',
  }) async {
    final res = await _api.post(
      '/auth/register',
      authenticated: false,
      body: {
        'email': email.trim(),
        'password': password,
        'fullName': name.trim(),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (companyName.trim().isNotEmpty) 'companyName': companyName.trim(),
        'timezone': 'Asia/Kolkata',
      },
    );
    return _completeAuthResponse(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<UserProfile> signInWithGoogle({bool selectAccount = false}) async {
    final bundle = await _google.signIn(selectAccount: selectAccount);
    final res = await _api.post(
      '/auth/google',
      authenticated: false,
      body: {
        'idToken': bundle.idToken,
        if (bundle.displayName != null) 'fullName': bundle.displayName,
        if (bundle.photoUrl != null) 'avatarUrl': bundle.photoUrl,
        'timezone': 'Asia/Kolkata',
        'deviceName': defaultTargetPlatform.name,
      },
    );
    return _completeAuthResponse(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<UserProfile> signInDemoWorkspace() async {
    await _storage.writeMap(AppConstants.prefAuthMode, {'mode': 'demo'});
    final user = await _storage.ensureDemoUser();
    await _storage.ensureDemoCompanySeeded(user.userId);
    _cached = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    throw Exception(
      'Password recovery via NestJS requires an active admin reset or signed-in Change Password in Settings.',
    );
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    if (_isDemoMode) {
      final updated = profile.copyWith(updatedAt: DateTime.now());
      await publishUpdatedProfile(updated);
      return updated;
    }
    final res = await _api.patch(
      '/users/me',
      body: {
        'fullName': profile.name.trim(),
        if (profile.phone.trim().isNotEmpty) 'phone': profile.phone.trim(),
        if (profile.companyName.trim().isNotEmpty)
          'companyName': profile.companyName.trim(),
        if (profile.roleTitle.trim().isNotEmpty)
          'jobTitle': profile.roleTitle.trim(),
        if (profile.photoUrl.trim().isNotEmpty)
          'avatarUrl': profile.photoUrl.trim(),
      },
    );
    final updated = profileFromBackendJson(Map<String, dynamic>.from(res as Map));
    await publishUpdatedProfile(updated);
    return updated;
  }

  @override
  Future<void> signOut() async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    if (!_isDemoMode) {
      await _unregisterFcmToken();
      try {
        await _api.post(
          '/auth/logout',
          body: {'refreshToken': _api.refreshToken},
        );
      } catch (_) {}
      await _google.signOut();
      await _api.clearTokens();
    }
    _cached = null;
    await _storage.writeMap(AppConstants.prefAuthMode, null);
    await _storage.writeMap(AppConstants.prefUser, null);
    _controller.add(null);
  }

  Future<UserProfile> _completeAuthResponse(Map<String, dynamic> data) async {
    await _storage.writeMap(AppConstants.prefAuthMode, {'mode': 'rest'});
    await _api.saveTokens(
      access: data['accessToken']?.toString() ?? '',
      refresh: data['refreshToken']?.toString() ?? '',
    );
    final userMap = Map<String, dynamic>.from(data['user'] as Map);
    final profile = profileFromBackendJson(userMap);
    await publishUpdatedProfile(profile);
    _listenForTokenRefresh();
    unawaited(_syncFcmToken());
    return profile;
  }

  void _listenForTokenRefresh() {
    if (!FirebaseBootstrap.isFirebaseActive) return;
    _tokenRefreshSub?.cancel();
    // ignore: deprecated_member_use
    _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((
      newToken,
    ) {
      if (newToken.isNotEmpty) {
        unawaited(_registerTokenOnBackend(newToken));
      }
    });
  }

  @override
  Future<String?> syncPushToken() async {
    await FirebaseBootstrap.initializeIfConfigured();
    if (!FirebaseBootstrap.isFirebaseActive) return null;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (kIsWeb &&
          settings.authorizationStatus == AuthorizationStatus.denied) {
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
      // Firebase Admin sendEachForMulticast requires the FCM registration token
      // from getToken() rather than register()'s Installation ID.
      // ignore: deprecated_member_use
      String? token;
      try {
        token = await fetchToken();
      } catch (e) {
        if (kIsWeb && e.toString().toLowerCase().contains('service worker')) {
          await Future<void>.delayed(const Duration(milliseconds: 650));
          token = await fetchToken();
        } else {
          rethrow;
        }
      }
      if (token != null && token.isNotEmpty) {
        await _registerTokenOnBackend(token);
        return token;
      }
    } catch (e) {
      debugPrint('REST FCM registration skipped: $e');
    }
    return null;
  }

  Future<void> _syncFcmToken() => syncPushToken();

  Future<String> _getOrCreateDeviceId() async {
    final cached = _storage.readMap(AppConstants.prefDeviceId);
    final existing = cached?['deviceId']?.toString().trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await _storage.writeMap(AppConstants.prefDeviceId, {
      ...?cached,
      'deviceId': created,
    });
    return created;
  }

  Future<void> _registerTokenOnBackend(String token) async {
    try {
      final deviceId = await _getOrCreateDeviceId();
      await _api.post(
        '/devices/register',
        body: {
          'fcmToken': token,
          'deviceId': deviceId,
          'platform': kIsWeb
              ? 'WEB'
              : (defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID'),
          'deviceName': kIsWeb
              ? 'Web (${defaultTargetPlatform.name})'
              : defaultTargetPlatform.name,
          'appVersion': AppConstants.appVersion,
        },
      );
      await _storage.writeMap(AppConstants.prefDeviceId, {
        'deviceId': deviceId,
        'lastFcmToken': token,
        'syncedAt': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      debugPrint('Device FCM sync warning: $e');
    }
  }

  Future<void> _unregisterFcmToken() async {
    if (!FirebaseBootstrap.isFirebaseActive) return;
    try {
      final cached = _storage.readMap(AppConstants.prefDeviceId);
      final deviceId = cached?['deviceId']?.toString();
      var token = cached?['lastFcmToken']?.toString() ?? '';
      if (token.isEmpty) {
        try {
          // ignore: deprecated_member_use
          token = (await FirebaseMessaging.instance.getToken()) ?? '';
        } catch (_) {}
      }
      if (token.isNotEmpty) {
        await _api.post('/devices/unregister', body: {'fcmToken': token});
      }
      await _storage.writeMap(
        AppConstants.prefDeviceId,
        deviceId != null && deviceId.isNotEmpty ? {'deviceId': deviceId} : null,
      );
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}
