import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/local_storage_service.dart';
import '../../core/services/notification_service.dart';
import '../models/enums.dart';
import '../models/user_profile.dart';

class CompanyAccessPending implements Exception {
  const CompanyAccessPending();
  @override
  String toString() =>
      'Google authentication succeeded. Company access is pending; an invitation is required.';
}

String authAccessMessage(Object error) {
  if (error is FirebaseException && error.plugin == 'cloud_firestore') {
    if (error.code == 'permission-denied') {
      return 'Your account is signed in, but the workspace could not be accessed. Ask an administrator to check Firestore permissions.';
    }
    if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
      return 'Unable to reach the workspace. Check your internet connection and retry.';
    }
    return 'Unable to load your workspace. Please retry or contact an administrator.';
  }
  return error.toString().replaceFirst('Exception: ', '');
}

class GoogleCredentialBundle {
  const GoogleCredentialBundle({
    required this.idToken,
    this.accessToken,
    this.displayName,
    this.email,
    this.photoUrl,
  });

  final String idToken;
  final String? accessToken;
  final String? displayName;
  final String? email;
  final String? photoUrl;
}

abstract class GoogleAuthAdapter {
  Future<GoogleCredentialBundle> signIn({bool selectAccount = false});
  Future<void> signOut();
}

class GoogleSignInAdapter implements GoogleAuthAdapter {
  // This must be the OAuth 2.0 "Web client" from the same Firebase project.
  // Do not use the Android client ID here.  Supplying it is required by the
  // google_sign_in 7.x Android API to obtain a Firebase-compatible ID token.
  static const _webClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '807630639895-o9t43042balot3an3ut8fnsdt4n5mkbq.apps.googleusercontent.com',
  );
  static Future<void>? _initialization;

  Future<void> _ensureInitialized() async {
    if (_webClientId.isEmpty) {
      throw Exception(
        'Google Sign-In is not configured for this build. Set GOOGLE_WEB_CLIENT_ID to the Firebase Web OAuth client ID.',
      );
    }
    await (_initialization ??= GoogleSignIn.instance.initialize(
      serverClientId: _webClientId,
    ));
  }

  @override
  Future<GoogleCredentialBundle> signIn({bool selectAccount = false}) async {
    await _ensureInitialized();
    if (selectAccount) {
      try {
        await GoogleSignIn.instance.disconnect();
      } catch (_) {}
    }

    try {
      final account = await GoogleSignIn.instance.authenticate();
      final tokens = account.authentication;
      final idToken = tokens.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw Exception(
          'Google Sign-In did not return an ID token. Verify SHA-1/SHA-256 and OAuth client ID in Firebase Console.',
        );
      }
      String? accessToken;
      try {
        final authz = await account.authorizationClient.authorizationForScopes(
          const ['email', 'profile'],
        );
        accessToken = authz?.accessToken;
      } catch (_) {}

      return GoogleCredentialBundle(
        idToken: idToken,
        accessToken: accessToken,
        displayName: account.displayName,
        email: account.email,
        photoUrl: account.photoUrl,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw Exception('Google sign-in was cancelled.');
      }
      throw Exception(
        'Google sign-in failed (${e.code.name}): ${e.description}',
      );
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }
}

abstract class AuthRepository {
  Stream<UserProfile?> watchCurrentUser();
  Future<UserProfile?> getCurrentUser();
  Future<UserProfile> signInWithEmail(
    String email,
    String password, {
    String companyCode = '',
  });
  Future<UserProfile> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String phone = '',
    String companyName = '',
  });
  Future<UserProfile> signInWithGoogle({bool selectAccount = false});
  Future<UserProfile> signInDemoWorkspace();
  Future<void> sendPasswordReset(String email);
  Future<UserProfile> updateProfile(UserProfile profile);
  Future<String?> syncPushToken() async => null;
  Future<void> signOut();
}

class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository(this._storage);

  final LocalStorageService _storage;
  final StreamController<UserProfile?> _controller =
      StreamController<UserProfile?>.broadcast();

  UserProfile? _cached;

  @override
  Stream<UserProfile?> watchCurrentUser() async* {
    yield await getCurrentUser();
    yield* _controller.stream;
  }

  @override
  Future<UserProfile?> getCurrentUser() async {
    if (_cached != null) return _cached;
    final map = _storage.readMap(AppConstants.prefUser);
    if (map != null) {
      _cached = UserProfile.fromMap(map);
      return _cached;
    }
    return null;
  }

  @override
  Future<UserProfile> signInWithEmail(
    String email,
    String password, {
    String companyCode = '',
  }) async {
    if (password.trim().length < 6) {
      throw Exception('Password must be at least 6 characters.');
    }
    final existing = _storage.readMap(AppConstants.prefUser);
    if (existing != null) {
      final profile = UserProfile.fromMap(existing);
      if (profile.email.toLowerCase() == email.trim().toLowerCase()) {
        _cached = profile;
        await _storage.ensureDemoCompanySeeded(profile.userId);
        _controller.add(profile);
        return profile;
      }
    }

    final now = DateTime.now();
    final nameGuess = email.split('@').first.replaceAll('.', ' ').trim();
    final displayName = nameGuess.isEmpty
        ? 'SmartMeet User'
        : nameGuess[0].toUpperCase() + nameGuess.substring(1);
    final uid = 'local_${email.trim().toLowerCase().hashCode.abs()}';
    final profile = UserProfile(
      id: uid,
      userId: uid,
      name: displayName,
      email: email.trim(),
      organizationId: 'org_$uid',
      organizationName: '$displayName Workspace',
      orgRole: OrgRole.owner,
      authProvider: 'email',
      createdAt: now,
      updatedAt: now,
    );
    await _storage.writeMap(AppConstants.prefUser, profile.toMap());
    await _storage.ensureDemoCompanySeeded(uid);
    _cached = profile;
    _controller.add(profile);
    return profile;
  }

  @override
  Future<UserProfile> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String phone = '',
    String companyName = '',
  }) async {
    if (password.trim().length < 6) {
      throw Exception('Password must be at least 6 characters.');
    }
    final now = DateTime.now();
    final uid = 'local_${const Uuid().v4().substring(0, 8)}';
    final orgName = companyName.trim().isNotEmpty
        ? companyName.trim()
        : '${name.trim()} Workspace';
    final profile = UserProfile(
      id: uid,
      userId: uid,
      name: name.trim(),
      email: email.trim(),
      phone: phone.trim(),
      companyName: companyName.trim(),
      organizationId: 'org_$uid',
      organizationName: orgName,
      orgRole: OrgRole.owner,
      authProvider: 'email',
      createdAt: now,
      updatedAt: now,
    );
    await _storage.writeMap(AppConstants.prefUser, profile.toMap());
    await _storage.ensureDemoCompanySeeded(uid);
    _cached = profile;
    _controller.add(profile);
    return profile;
  }

  @override
  Future<UserProfile> signInWithGoogle({bool selectAccount = false}) async {
    throw Exception(
      'Live authentication is unavailable on this platform or in this build. Use Local Workspace.',
    );
  }

  @override
  Future<UserProfile> signInDemoWorkspace() async {
    final user = await _storage.ensureDemoUser();
    await _storage.ensureDemoCompanySeeded(user.userId);
    _cached = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    if (email.trim().isEmpty) {
      throw Exception('Please enter your email address.');
    }
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    final updated = profile.copyWith(updatedAt: DateTime.now());
    await _storage.writeMap(AppConstants.prefUser, updated.toMap());
    _cached = updated;
    _controller.add(updated);
    return updated;
  }

  @override
  Future<String?> syncPushToken() async => null;

  @override
  Future<void> signOut() async {
    _cached = null;
    await _storage.writeMap(AppConstants.prefUser, null);
    _controller.add(null);
  }
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(
    this._auth,
    this._firestore, {
    GoogleAuthAdapter? googleAdapter,
    LocalStorageService? storage,
    NotificationService? notificationService,
  }) : _google = googleAdapter ?? GoogleSignInAdapter(),
       // ignore: prefer_initializing_formals
       _storage = storage,
       _notifications = notificationService;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleAuthAdapter _google;
  final LocalStorageService? _storage;
  final NotificationService? _notifications;

  Completer<bool>? _loginValidation;

  @override
  Stream<UserProfile?> watchCurrentUser() async* {
    final auth = StreamIterator<User?>(_auth.authStateChanges());
    try {
      final hasUser = await auth.moveNext().timeout(
        const Duration(seconds: 12),
        onTimeout: () => false,
      );
      if (!hasUser) {
        throw TimeoutException(
          'Unable to restore your session. Check your connection and retry.',
        );
      }
      yield await _profileForAuthUser(auth.current);
      while (await auth.moveNext()) {
        yield await _profileForAuthUser(auth.current);
      }
    } finally {
      await auth.cancel();
    }
  }

  Future<UserProfile?> _profileForAuthUser(User? user) async {
    if (user == null) {
      return null;
    }
    final pending = _loginValidation;
    if (pending != null && !await pending.future) return null;
    if (_auth.currentUser?.uid != user.uid) return null;
    try {
      await FirebaseFunctions.instance
          .httpsCallable('validateCompanySession')
          .call();
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        await _auth.signOut();
        return null;
      }
      rethrow;
    }
    if (_auth.currentUser?.uid != user.uid) return null;
    final profile = await _fetchOrCreateProfile(user).timeout(
      const Duration(seconds: 12),
      onTimeout: () => throw TimeoutException(
        'Unable to load your workspace. Check your connection and retry.',
      ),
    );
    unawaited(
      _syncFcmToken(profile.userId, companyId: profile.effectiveCompanyId),
    );
    return profile;
  }

  @override
  Future<UserProfile?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      await user.reload();
    } catch (e) {
      if (e is FirebaseAuthException &&
          (e.code == 'user-token-expired' ||
              e.code == 'user-disabled' ||
              e.code == 'user-not-found')) {
        await signOut();
        return null;
      }
    }
    return _profileForAuthUser(user);
  }

  @override
  Future<UserProfile> signInWithEmail(
    String email,
    String password, {
    String companyCode = '',
  }) async {
    if (_loginValidation != null) {
      throw Exception('Sign-in is already in progress.');
    }
    final validation = Completer<bool>();
    _loginValidation = validation;
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      try {
        await FirebaseFunctions.instance
            .httpsCallable('validateCompanyLogin')
            .call({'companyCode': companyCode.trim().toUpperCase()});
      } catch (_) {
        await _auth.signOut();
        rethrow;
      }
      validation.complete(true);
      final profile = await _fetchOrCreateProfile(
        cred.user!,
        provider: 'email',
      );
      unawaited(
        _syncFcmToken(profile.userId, companyId: profile.effectiveCompanyId),
      );
      return profile;
    } on FirebaseAuthException catch (e) {
      throw Exception(_friendlyAuthError(e));
    } finally {
      if (!validation.isCompleted) validation.complete(false);
      if (identical(_loginValidation, validation)) _loginValidation = null;
    }
  }

  @override
  Future<UserProfile> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String phone = '',
    String companyName = '',
  }) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = cred.user!;
      await user.updateDisplayName(name.trim());
      final profile = await _fetchOrCreateProfile(user, provider: 'email');
      unawaited(_syncFcmToken(user.uid, companyId: profile.effectiveCompanyId));
      return profile;
    } on FirebaseAuthException catch (e) {
      throw Exception(_friendlyAuthError(e));
    } on FirebaseFunctionsException catch (e) {
      throw Exception(_friendlyFunctionError(e));
    }
  }

  @override
  Future<UserProfile> signInWithGoogle({bool selectAccount = false}) async {
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider();
        if (selectAccount) {
          provider.setCustomParameters({'prompt': 'select_account'});
        }
        final result = await _auth.signInWithPopup(provider);
        final profile = await _fetchOrCreateProfile(
          result.user!,
          provider: 'google',
        );
        unawaited(
          _syncFcmToken(profile.userId, companyId: profile.effectiveCompanyId),
        );
        return profile;
      }
      final bundle = await _google.signIn(selectAccount: selectAccount);
      final credential = GoogleAuthProvider.credential(
        idToken: bundle.idToken,
        accessToken: bundle.accessToken,
      );
      final userCred = await _auth.signInWithCredential(credential);
      final user = userCred.user!;
      final profile = await _fetchOrCreateProfile(
        user,
        provider: 'google',
        fallbackName: bundle.displayName,
        fallbackPhoto: bundle.photoUrl,
      );
      unawaited(
        _syncFcmToken(profile.userId, companyId: profile.effectiveCompanyId),
      );
      return profile;
    } on FirebaseAuthException catch (e) {
      throw Exception(_friendlyAuthError(e));
    }
  }

  @override
  Future<UserProfile> signInDemoWorkspace() async {
    final cred = await _auth.signInAnonymously();
    return _fetchOrCreateProfile(cred.user!, provider: 'demo');
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw Exception(_friendlyAuthError(e));
    }
  }

  @override
  Future<UserProfile> updateProfile(UserProfile profile) async {
    final updated = profile.copyWith(updatedAt: DateTime.now());
    await _firestore.collection(AppConstants.colUsers).doc(updated.userId).set({
      // Roles, organization, and employment status are server-managed.
      'name': updated.name,
      'phone': updated.phone,
      'photoUrl': updated.photoUrl,
      'serverUpdatedAt': FieldValue.serverTimestamp(),
      'updatedAt': updated.updatedAt.toUtc().toIso8601String(),
    }, SetOptions(merge: true));
    await _auth.currentUser?.updateDisplayName(updated.name);
    return updated;
  }

  @override
  Future<void> signOut() async {
    final currentUid = _auth.currentUser?.uid;
    if (currentUid != null) {
      await _revokeCurrentDeviceToken(currentUid);
    }
    await _google.signOut();
    await _auth.signOut();
  }

  Future<UserProfile> _fetchOrCreateProfile(
    User user, {
    String? provider,
    String? fallbackName,
    String? fallbackPhoto,
  }) async {
    final ref = _firestore.collection(AppConstants.colUsers).doc(user.uid);
    if (kDebugMode) {
      debugPrint(
        '[AUTH] profile read path=${ref.path} authenticated=${_auth.currentUser != null} uid=${_auth.currentUser?.uid}',
      );
    }
    late final DocumentSnapshot<Map<String, dynamic>> doc;
    try {
      doc = await ref.get();
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint('[AUTH] profile read path=${ref.path} code=${e.code}');
      }
      rethrow;
    }
    final now = DateTime.now();

    if (doc.exists && doc.data() != null) {
      final existing = UserProfile.fromMap(doc.data()!);
      if (!existing.isActive) {
        throw Exception(
          'This account is disabled. Contact your company administrator.',
        );
      }
      final companyId = existing.companyId.isNotEmpty
          ? existing.companyId
          : existing.organizationId;
      if (companyId.isEmpty) throw const CompanyAccessPending();
      final membership = _firestore
          .collection('organizations')
          .doc(companyId)
          .collection('members')
          .doc(user.uid);
      if (kDebugMode) {
        debugPrint('[AUTH] membership read path=${membership.path}');
      }
      try {
        final member = await membership.get();
        if (kDebugMode) {
          debugPrint('[AUTH] membership present=${member.exists}');
        }
        if (!member.exists) throw const CompanyAccessPending();
      } on FirebaseException catch (e) {
        if (kDebugMode) {
          debugPrint(
            '[AUTH] membership read path=${membership.path} code=${e.code}',
          );
        }
        rethrow;
      }
      final updatedName =
          existing.name.isNotEmpty && existing.name != 'SmartMeet User'
          ? existing.name
          : (user.displayName ?? fallbackName ?? existing.name);
      final updatedPhoto = (user.photoURL?.isNotEmpty == true)
          ? user.photoURL!
          : (fallbackPhoto ?? existing.photoUrl);
      final merged = existing.copyWith(
        name: updatedName,
        email: (user.email?.isNotEmpty == true) ? user.email! : existing.email,
        photoUrl: updatedPhoto,
        authProvider: provider ?? existing.authProvider,
        organizationId: existing.effectiveOrganizationId,
        updatedAt: now,
      );
      try {
        await ref.set({
          'name': merged.name,
          'photoUrl': merged.photoUrl,
          'updatedAt': merged.updatedAt.toUtc().toIso8601String(),
          'serverUpdatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } on FirebaseException catch (e) {
        if (kDebugMode) {
          debugPrint('[AUTH] profile update path=${ref.path} code=${e.code}');
        }
        rethrow;
      }
      return merged;
    }

    throw const CompanyAccessPending();
  }

  // ignore: unused_element
  Future<UserProfile> _provisionCompanyOwner(
    User user, {
    required String name,
    required String companyName,
    required String provider,
    String phone = '',
    String photoUrl = '',
  }) async {
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('provisionCompanyOwner')
          .call<Map<String, dynamic>>({
            'name': name,
            'companyName': companyName,
            'phone': phone,
            'photoUrl': photoUrl,
            'authProvider': provider,
          });
      return UserProfile.fromMap(Map<String, dynamic>.from(result.data));
    } on FirebaseFunctionsException catch (e) {
      throw Exception(_friendlyFunctionError(e));
    }
  }

  // ignore: unused_element
  Future<void> _ensureOrganizationMembership(UserProfile profile) async {
    final compId = profile.effectiveCompanyId;
    final orgRef = _firestore
        .collection(AppConstants.colOrganizations)
        .doc(compId);
    final companyRef = _firestore
        .collection(AppConstants.colCompanies)
        .doc(compId);
    final orgSnap = await orgRef.get();
    final companySnap = await companyRef.get();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final compName = profile.effectiveCompanyName;

    if (!orgSnap.exists) {
      await orgRef.set({
        'id': compId,
        'name': compName,
        'ownerUserId': profile.userId,
        'createdAt': nowIso,
        'updatedAt': nowIso,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (!companySnap.exists) {
      await companyRef.set({
        'id': compId,
        'companyId': compId,
        'name': compName,
        'ownerUserId': profile.userId,
        'industry': '',
        'acceptableGpsAccuracyMeters':
            AppConstants.defaultAcceptableGpsAccuracyMeters,
        'requireCheckoutSelfie': true,
        'createdAt': nowIso,
        'updatedAt': nowIso,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      });
    }

    await orgRef.collection('members').doc(profile.userId).set({
      'id': profile.userId,
      'organizationId': compId,
      'userId': profile.userId,
      'name': profile.name,
      'email': profile.email,
      'photoUrl': profile.photoUrl,
      'role': profile.orgRole.key,
      'createdAt': profile.createdAt.toUtc().toIso8601String(),
      'updatedAt': nowIso,
      'serverUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final empRef = companyRef
        .collection(AppConstants.colEmployees)
        .doc(profile.userId);
    final empSnap = await empRef.get();
    if (!empSnap.exists) {
      await empRef.set({
        'id': profile.userId,
        'companyId': compId,
        'userId': profile.userId,
        'name': profile.name,
        'email': profile.email,
        'phone': profile.phone,
        'designation': profile.roleTitle,
        'photoUrl': profile.photoUrl,
        'role': compId == 'org_${profile.userId}'
            ? UserRole.superAdmin.key
            : profile.role.key,
        'teamId': profile.teamId,
        'managerId': profile.managerId,
        'isActive': profile.isActive,
        'permissions': const <String, bool>{},
        'joinedAt': (profile.joinedAt ?? profile.createdAt)
            .toUtc()
            .toIso8601String(),
        'createdAt': profile.createdAt.toUtc().toIso8601String(),
        'updatedAt': nowIso,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await empRef.set({
        'name': profile.name,
        'photoUrl': profile.photoUrl,
        'phone': profile.phone,
        'updatedAt': nowIso,
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  @override
  Future<String?> syncPushToken() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    final stored = _storage?.readMap(AppConstants.prefUser);
    final companyId = stored?['companyId']?.toString() ?? '';
    await _syncFcmToken(user.uid, companyId: companyId);
    final cached = _storage?.readMap(AppConstants.prefDeviceId);
    return cached?['lastFcmToken']?.toString();
  }

  Future<void> _syncFcmToken(String userId, {String companyId = ''}) async {
    final svc = _notifications ?? NotificationService();
    await svc.syncFcmTokenForUser(
      userId: userId,
      storage: _storage,
      firestore: _firestore,
      companyId: companyId,
    );
  }

  Future<void> _revokeCurrentDeviceToken(String userId) async {
    final svc = _notifications ?? NotificationService();
    await svc.deactivateFcmTokenForUser(
      userId: userId,
      storage: _storage,
      firestore: _firestore,
    );
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Invalid credentials. Please check your account and try again.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'admin-restricted-operation':
        return 'Account creation is disabled by your organization. Ask a company administrator for an invitation.';
      case 'operation-not-allowed':
        return 'This sign-in method is not enabled for this Firebase project.';
      case 'email-already-in-use':
        return 'An account already exists with this email. Please sign in instead.';
      case 'weak-password':
        return 'Choose a stronger password with at least 6 characters.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with this email under a different sign-in method.';
      case 'network-request-failed':
        return 'Network error while contacting Firebase Authentication.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }

  String _friendlyFunctionError(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'permission-denied':
        return 'You do not have permission to perform this action.';
      case 'failed-precondition':
        return e.message ?? 'This account already belongs to a company.';
      case 'unauthenticated':
        return 'Please sign in again and retry.';
      default:
        return e.message ?? 'Unable to finish account setup. Please try again.';
    }
  }
}
