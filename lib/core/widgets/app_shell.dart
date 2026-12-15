import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers/app_providers.dart';
import '../constants/app_constants.dart';
import '../services/web_notification_bridge.dart';
import '../theme/app_colors.dart';
import 'app_background.dart';
import 'app_buttons.dart';
import 'quick_create_sheet.dart';
import 'smartmeet_logo.dart';

class AppNavDestination {
  const AppNavDestination({
    required this.label,
    required this.icon,
    required this.path,
  });

  final String label;
  final IconData icon;
  final String path;
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  static const tabs = [
    AppNavDestination(label: 'Home', icon: LucideIcons.home, path: '/'),
    AppNavDestination(
      label: 'Calendar',
      icon: LucideIcons.calendar,
      path: '/calendar',
    ),
    AppNavDestination(
      label: 'Clients',
      icon: LucideIcons.users,
      path: '/clients',
    ),
    AppNavDestination(
      label: 'Follow-ups',
      icon: LucideIcons.repeat,
      path: '/followups',
    ),
    AppNavDestination(
      label: 'More',
      icon: LucideIcons.layoutGrid,
      path: '/more',
    ),
  ];

  static const secondaryItems = [
    AppNavDestination(
      label: 'History',
      icon: LucideIcons.history,
      path: '/history',
    ),
    AppNavDestination(
      label: 'Reports & Analytics',
      icon: LucideIcons.barChart2,
      path: '/reports',
    ),
    AppNavDestination(
      label: 'Notifications',
      icon: LucideIcons.bell,
      path: '/notifications',
    ),
    AppNavDestination(
      label: 'Settings',
      icon: LucideIcons.settings,
      path: '/settings',
    ),
    AppNavDestination(
      label: 'Profile',
      icon: LucideIcons.user,
      path: '/profile',
    ),
  ];

  int _selectedIndexForLocation(String location) {
    if (location == '/') return 0;
    if (location.startsWith('/calendar')) return 1;
    if (location.startsWith('/clients')) return 2;
    if (location.startsWith('/followups')) return 3;
    return 4;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isTablet = width >= 768 && width < 1024;
    final metrics = ref.watch(dashboardMetricsProvider);
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final permissions = ref.watch(permissionServiceProvider);
    final selectedIndex = _selectedIndexForLocation(location);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final wrappedChild = kIsWeb
        ? Column(
            children: [
              const _WebPushPermissionBanner(),
              Expanded(child: child),
            ],
          )
        : child;

    if (isDesktop) {
      return Scaffold(
        body: AppBackground(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSidebar(
                location: location,
                unreadCount: metrics.unreadNotificationsCount,
                overdueFollowups: metrics.overdueFollowups.length,
                showAdmin: permissions.canAccessAdminDashboard(user),
                showManagement: permissions.canManageEmployees(user),
                onQuickCreate: () => showQuickCreateSheet(context),
              ),
              Expanded(child: wrappedChild),
            ],
          ),
        ),
      );
    }

    if (isTablet) {
      return Scaffold(
        body: AppBackground(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 82,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.white,
                  border: Border(
                    right: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      width: 0.7,
                    ),
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 14),
                      FloatingActionButton.small(
                        heroTag: 'rail_fab',
                        elevation: 2,
                        backgroundColor: AppColors.accentBlue,
                        foregroundColor: AppColors.white,
                        onPressed: () => showQuickCreateSheet(context),
                        child: const Icon(LucideIcons.plus, size: 18),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: NavigationRail(
                          backgroundColor: Colors.transparent,
                          selectedIndex: selectedIndex,
                          indicatorColor: isDark
                              ? AppColors.surfaceSubtleDark
                              : AppColors.accentBlueSoft,
                          selectedIconTheme: const IconThemeData(
                            color: AppColors.accentBlue,
                          ),
                          selectedLabelTextStyle: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentBlue,
                          ),
                          onDestinationSelected: (i) {
                            HapticFeedback.selectionClick();
                            context.go(tabs[i].path);
                          },
                          labelType: NavigationRailLabelType.all,
                          destinations: tabs
                              .map(
                                (t) => NavigationRailDestination(
                                  icon: Icon(t.icon, size: 20),
                                  label: Text(
                                    t.label,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: wrappedChild),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: AppBackground(child: wrappedChild),
      floatingActionButton: FloatingActionButton(
        elevation: 3,
        highlightElevation: 5,
        backgroundColor: AppColors.accentBlue,
        foregroundColor: AppColors.white,
        shape: const CircleBorder(),
        tooltip: 'New Entry',
        onPressed: () => showQuickCreateSheet(context),
        child: const Icon(LucideIcons.plus, size: 22),
      ),
      bottomNavigationBar: AppBottomNavigation(
        selectedIndex: selectedIndex,
        overdueFollowups: metrics.overdueFollowups.length,
        onSelected: (i) {
          HapticFeedback.selectionClick();
          context.go(tabs[i].path);
        },
      ),
    );
  }
}

class AppBottomNavigation extends StatelessWidget {
  const AppBottomNavigation({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.overdueFollowups = 0,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final int overdueFollowups;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.surfaceDark : AppColors.white;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final activeFg = isDark ? AppColors.warmIvory : AppColors.accentBlue;
    final inactiveFg = isDark
        ? AppColors.textMutedDark
        : AppColors.textMutedLight;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: bg.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: border, width: 0.8),
            boxShadow: isDark ? null : AppColors.floatingShadows,
          ),
          child: Row(
            children: List.generate(AppShell.tabs.length, (i) {
              final tab = AppShell.tabs[i];
              final selected = i == selectedIndex;
              final badgeCount = i == 3 ? overdueFollowups : 0;

              return Expanded(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: tab.label,
                  child: InkWell(
                    onTap: () => onSelected(i),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: selected
                            ? (isDark
                                  ? AppColors.surfaceSubtleDark
                                  : AppColors.accentBlueSoft)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Badge(
                            isLabelVisible: badgeCount > 0,
                            label: Text(
                              '$badgeCount',
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            backgroundColor: AppColors.accentAmber,
                            child: Icon(
                              tab.icon,
                              size: 19,
                              color: selected ? activeFg : inactiveFg,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            tab.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: selected ? activeFg : inactiveFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    required this.location,
    required this.unreadCount,
    required this.overdueFollowups,
    required this.onQuickCreate,
    this.showAdmin = false,
    this.showManagement = false,
  });

  final String location;
  final int unreadCount;
  final int overdueFollowups;
  final VoidCallback onQuickCreate;
  final bool showAdmin;
  final bool showManagement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.white,
        border: Border(
          right: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
            width: 0.7,
          ),
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    const SmartMeetLogo(size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        AppConstants.appName,
                        style: theme.textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppButton(
                label: 'Quick Create',
                icon: LucideIcons.plus,
                fullWidth: true,
                onPressed: onQuickCreate,
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'WORKSPACE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ...[
                AppShell.tabs[0],
                AppShell.tabs[1],
                AppShell.tabs[2],
                AppShell.tabs[3],
              ].map(
                (item) => _SidebarItem(
                  item: item,
                  selected: item.path == '/'
                      ? location == '/'
                      : location.startsWith(item.path),
                  badgeCount: item.path == '/followups' ? overdueFollowups : 0,
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'INSIGHTS & SYSTEM',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ...AppShell.secondaryItems.map(
                (item) => _SidebarItem(
                  item: item,
                  selected: location.startsWith(item.path),
                  badgeCount: item.path == '/notifications' ? unreadCount : 0,
                ),
              ),
              _SidebarItem(
                item: AppShell.tabs[4],
                selected: location == '/more',
              ),
              if (showAdmin) ...[
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'COMPANY',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const _SidebarItem(
                  item: AppNavDestination(
                    label: 'Admin Console',
                    icon: LucideIcons.shieldCheck,
                    path: '/admin',
                  ),
                  selected: false,
                  push: true,
                ),
                if (showManagement) ...[
                  const _SidebarItem(
                    item: AppNavDestination(
                      label: 'Employees',
                      icon: LucideIcons.users,
                      path: '/admin/employees',
                    ),
                    selected: false,
                    push: true,
                  ),
                  const _SidebarItem(
                    item: AppNavDestination(
                      label: 'Teams',
                      icon: LucideIcons.usersRound,
                      path: '/admin/teams',
                    ),
                    selected: false,
                    push: true,
                  ),
                  const _SidebarItem(
                    item: AppNavDestination(
                      label: 'Activity Logs',
                      icon: LucideIcons.history,
                      path: '/admin/logs',
                    ),
                    selected: false,
                    push: true,
                  ),
                ],
                const _SidebarItem(
                  item: AppNavDestination(
                    label: 'Visit Verification',
                    icon: LucideIcons.checkSquare,
                    path: '/admin/verification',
                  ),
                  selected: false,
                  push: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.item,
    required this.selected,
    this.badgeCount = 0,
    this.push = false,
  });

  final AppNavDestination item;
  final bool selected;
  final int badgeCount;
  final bool push;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeBg = isDark
        ? AppColors.surfaceSubtleDark
        : AppColors.accentBlueSoft;
    final activeFg = isDark ? AppColors.warmIvory : AppColors.accentBlue;
    final inactiveFg = isDark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            if (push) {
              context.push(item.path);
            } else {
              context.go(item.path);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 17,
                  color: selected ? activeFg : inactiveFg,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: selected ? activeFg : inactiveFg,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: activeFg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: TextStyle(
                        color: isDark ? AppColors.charcoal : AppColors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WebPushPermissionBanner extends ConsumerStatefulWidget {
  const _WebPushPermissionBanner();

  @override
  ConsumerState<_WebPushPermissionBanner> createState() =>
      _WebPushPermissionBannerState();
}

class _WebPushPermissionBannerState
    extends ConsumerState<_WebPushPermissionBanner> {
  bool _dismissed = false;
  bool _requesting = false;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _dismissed || !WebNotificationBridge.isSupported) {
      return const SizedBox.shrink();
    }
    final perm = WebNotificationBridge.permissionStatus;
    if (perm == 'granted' || perm == 'unsupported') {
      return const SizedBox.shrink();
    }
    final isDenied = perm == 'denied';

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDenied
          ? (isDark ? const Color(0xFF3A2416) : const Color(0xFFFFF4E5))
          : (isDark ? AppColors.surfaceSubtleDark : AppColors.accentBlueSoft),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              isDenied ? LucideIcons.bellOff : LucideIcons.bellRing,
              size: 16,
              color: isDenied ? const Color(0xFFB45309) : AppColors.accentBlue,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isDenied
                    ? 'Browser notifications are blocked. Click the site settings icon next to the URL, set Notifications to Allow, then reload.'
                    : 'Enable browser notifications to get instant push alerts when visits or meetings are updated.',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (!isDenied)
              FilledButton(
                onPressed: _requesting
                    ? null
                    : () async {
                        setState(() => _requesting = true);
                        final granted = await ref
                            .read(notificationServiceProvider)
                            .requestPermissions();
                        String? token;
                        if (granted) {
                          token = await ref
                              .read(authRepositoryProvider)
                              .syncPushToken();
                        }
                        if (!mounted || !context.mounted) return;
                        setState(() {
                          _requesting = false;
                          if (granted) _dismissed = true;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              granted
                                  ? (token != null
                                        ? 'Browser push notifications enabled.'
                                        : 'Browser notifications enabled. Checking push registration...')
                                  : 'Notification permission blocked in browser.',
                            ),
                          ),
                        );
                      },
                child: Text(_requesting ? 'Enabling...' : 'Enable'),
              ),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: () => setState(() => _dismissed = true),
              icon: const Icon(LucideIcons.x, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}
