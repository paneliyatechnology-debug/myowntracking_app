import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../data/models/enums.dart';
import '../../data/providers/app_providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../features/admin/presentation/accept_invite_screen.dart';
import '../../features/admin/presentation/activity_logs_screen.dart';
import '../../features/admin/presentation/admin_dashboard_screen.dart';
import '../../features/admin/presentation/employees_screen.dart';
import '../../features/admin/presentation/teams_screen.dart';
import '../../features/admin/presentation/visit_verification_screen.dart';
import '../../features/authentication/presentation/auth_screen.dart';
import '../../features/calendar/presentation/calendar_screen.dart';
import '../../features/clients/presentation/client_detail_screen.dart';
import '../../features/clients/presentation/clients_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/followups/presentation/followups_screen.dart';
import '../../features/meetings/presentation/meeting_detail_screen.dart';
import '../../features/meetings/presentation/meeting_form_screen.dart';
import '../../features/meetings/presentation/meeting_history_screen.dart';
import '../../features/more/presentation/more_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/visits/presentation/instant_visit_screen.dart';
import '../../features/visits/presentation/visit_checkin_screen.dart';
import '../../features/visits/presentation/visit_detail_screen.dart';
import '../../features/visits/presentation/visit_history_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_shell.dart';
import '../widgets/app_background.dart';
import '../widgets/smartmeet_logo.dart';

class _RouterAuthNotifier extends ChangeNotifier {
  _RouterAuthNotifier(this._ref) {
    _sub = _ref.listen(currentUserStreamProvider, (_, _) {
      // GoRouter can miss a refresh that happens during the first redirect,
      // which leaves the app on the launch screen after the native splash.
      scheduleMicrotask(notifyListeners);
    });
    scheduleMicrotask(notifyListeners);
  }

  final Ref _ref;
  late final ProviderSubscription _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

CustomTransitionPage<void> _smoothPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: AppTheme.normalAnim,
    reverseTransitionDuration: AppTheme.fastAnim,
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppTheme.smoothCurve,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.02, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final shellNavigatorKey = GlobalKey<NavigatorState>();
  final refreshNotifier = _RouterAuthNotifier(ref);
  String? pendingDeepLink;

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final userAsync = ref.read(currentUserStreamProvider);
      final loc = state.matchedLocation;
      final fullUri = state.uri.toString();
      final onLaunch = loc == '/launch';
      final onAuth = loc == '/auth';
      if (!onLaunch && !onAuth && fullUri != '/' && fullUri.startsWith('/')) {
        pendingDeepLink = fullUri;
      }
      if (userAsync.isLoading || userAsync.hasError) {
        return onLaunch ? null : '/launch';
      }
      final isLoggedIn = userAsync.asData?.value != null;
      if (!isLoggedIn && !onAuth) return '/auth';
      if (isLoggedIn && (onAuth || onLaunch)) {
        final target = pendingDeepLink;
        pendingDeepLink = null;
        return (target != null && target.isNotEmpty) ? target : '/';
      }
      if (isLoggedIn && pendingDeepLink == fullUri) {
        pendingDeepLink = null;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/launch',
        pageBuilder: (context, state) {
          final authState = ref.read(currentUserStreamProvider);
          return NoTransitionPage(
            key: state.pageKey,
            child: AppBackground(
              child: authState.error is CompanyAccessPending
                  ? _InvitationAccessView(
                      onAccepted: () =>
                          ref.invalidate(currentUserStreamProvider),
                    )
                  : SmartMeetLaunchView(
                      errorMessage: authState.hasError
                          ? authAccessMessage(authState.error!)
                          : null,
                      onRetry: authState.hasError
                          ? () => ref.invalidate(currentUserStreamProvider)
                          : null,
                    ),
            ),
          );
        },
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (context, state) => _smoothPage(state, const AuthScreen()),
      ),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const DashboardScreen(),
            ),
          ),
          GoRoute(
            path: '/calendar',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const CalendarScreen(),
            ),
          ),
          GoRoute(
            path: '/clients',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const ClientsScreen(),
            ),
          ),
          GoRoute(
            path: '/followups',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: FollowupsScreen(
                highlightFollowupId: state.uri.queryParameters['followupId'],
              ),
            ),
          ),
          GoRoute(
            path: '/more',
            pageBuilder: (context, state) =>
                NoTransitionPage(key: state.pageKey, child: const MoreScreen()),
          ),
          GoRoute(
            path: '/history',
            pageBuilder: (context, state) =>
                _smoothPage(state, const MeetingHistoryScreen()),
          ),
          GoRoute(
            path: '/visits',
            pageBuilder: (context, state) =>
                _smoothPage(state, const VisitHistoryScreen()),
          ),
          GoRoute(
            path: '/reports',
            pageBuilder: (context, state) =>
                _smoothPage(state, const ReportsScreen()),
          ),
          GoRoute(
            path: '/notifications',
            pageBuilder: (context, state) =>
                _smoothPage(state, const NotificationsScreen()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) =>
                _smoothPage(state, const SettingsScreen()),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) =>
                _smoothPage(state, const ProfileScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/meetings/new',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          final typeKey = state.uri.queryParameters['type'];
          final dateStr = state.uri.queryParameters['date'];
          final clientId = state.uri.queryParameters['clientId'];
          final duplicateId = state.uri.queryParameters['duplicateId'];
          return _smoothPage(
            state,
            MeetingFormScreen(
              duplicateId: duplicateId,
              initialType: typeKey != null ? EntryType.fromKey(typeKey) : null,
              initialDate: dateStr != null ? DateTime.tryParse(dateStr) : null,
              initialClientId: clientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/meetings/:id',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          MeetingDetailScreen(meetingId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/meetings/:id/edit',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          MeetingFormScreen(meetingId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/clients/:id',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          ClientDetailScreen(clientId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/visits/new',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          InstantVisitScreen(
            initialClientId: state.uri.queryParameters['clientId'],
          ),
        ),
      ),
      GoRoute(
        path: '/visits/checkin/:meetingId',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          VisitCheckInScreen(meetingId: state.pathParameters['meetingId']!),
        ),
      ),
      GoRoute(
        path: '/visits/:visitId',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _smoothPage(
          state,
          VisitDetailScreen(
            visitId: state.pathParameters['visitId']!,
            initialSection: state.uri.queryParameters['section'],
          ),
        ),
      ),
      GoRoute(
        path: '/accept-invite',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const AcceptInviteScreen()),
      ),
      GoRoute(
        path: '/admin',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const AdminDashboardScreen()),
      ),
      GoRoute(
        path: '/admin/employees',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const EmployeesScreen()),
      ),
      GoRoute(
        path: '/admin/teams',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const TeamsScreen()),
      ),
      GoRoute(
        path: '/admin/verification',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const VisitVerificationScreen()),
      ),
      GoRoute(
        path: '/admin/logs',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            _smoothPage(state, const ActivityLogsScreen()),
      ),
    ],
  );

  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });

  return router;
});

class _InvitationAccessView extends StatefulWidget {
  const _InvitationAccessView({required this.onAccepted});
  final VoidCallback onAccepted;
  @override
  State<_InvitationAccessView> createState() => _InvitationAccessViewState();
}

class _InvitationAccessViewState extends State<_InvitationAccessView> {
  final _code = TextEditingController();
  final _ownerName = TextEditingController();
  final _companyName = TextEditingController();
  bool _busy = false;
  bool _ownerApproved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkOwnerApproval();
  }

  Future<void> _checkOwnerApproval() async {
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdTokenResult(
        true,
      );
      if (mounted) {
        setState(
          () => _ownerApproved =
              token?.claims?['smartmeetOwnerProvisioning'] == true,
        );
      }
    } catch (_) {
      // The invitation flow remains available if token refresh is unavailable.
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _ownerName.dispose();
    _companyName.dispose();
    super.dispose();
  }

  Future<void> _createCompany() async {
    if (_busy || !_ownerApproved) return;
    if (_ownerName.text.trim().isEmpty || _companyName.text.trim().isEmpty) {
      setState(() => _error = 'Enter your name and company name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseFunctions.instance
          .httpsCallable('provisionCompanyOwner')
          .call({
            'name': _ownerName.text.trim(),
            'companyName': _companyName.text.trim(),
            'authProvider':
                FirebaseAuth
                    .instance
                    .currentUser
                    ?.providerData
                    .firstOrNull
                    ?.providerId ??
                'email',
          });
      widget.onAccepted();
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() => _error = e.message ?? 'Unable to create company.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Unable to create company. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept() async {
    if (_busy || _code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseFunctions.instance
          .httpsCallable('acceptEmployeeInvitation')
          .call({'inviteToken': _code.text.trim()});
      widget.onAccepted();
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(
          () => _error =
              e.message ?? 'Unable to accept invitation. Please retry.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Unable to accept invitation. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Signed in. Company access is pending.'),
                  const SizedBox(height: 12),
                  const Text(
                    'Enter the invitation code from your company administrator.',
                  ),
                  TextField(
                    controller: _code,
                    decoration: const InputDecoration(
                      labelText: 'Invitation code',
                    ),
                  ),
                  if (_error != null) Text(_error!),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _accept,
                    child: Text(_busy ? 'Please wait…' : 'Accept invitation'),
                  ),
                  if (_ownerApproved) ...[
                    const SizedBox(height: 24),
                    const Text('Approved company owner setup'),
                    TextField(
                      controller: _ownerName,
                      decoration: const InputDecoration(labelText: 'Your name'),
                    ),
                    TextField(
                      controller: _companyName,
                      decoration: const InputDecoration(
                        labelText: 'Company name',
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _createCompany,
                      child: const Text('Create company'),
                    ),
                  ],
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            await FirebaseAuth.instance.signOut();
                            widget.onAccepted();
                          },
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
