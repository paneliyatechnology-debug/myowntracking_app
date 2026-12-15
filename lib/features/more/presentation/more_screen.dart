import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../data/providers/app_providers.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final canAccessAdmin =
        ref.watch(permissionServiceProvider).canAccessAdminDashboard(user);
    final canManageEmployees =
        ref.watch(permissionServiceProvider).canManageEmployees(user);
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 108),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppHeader(title: 'More'),
                  const SizedBox(height: 14),
                  AppCard(
                    onTap: () => context.push('/profile'),
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        AppAvatar(
                          name: user?.name ?? 'SmartMeet',
                          radius: 22,
                          isPrimary: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.name ?? 'SmartMeet User',
                                style: theme.textTheme.titleLarge,
                              ),
                              Text(
                                user?.email ?? '',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (user != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${user.effectiveCompanyName}${user.companyCode.isNotEmpty ? " · Code: ${user.companyCode}" : ""} · ${user.role.label}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: AppColors.accentBlue,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Icon(
                          LucideIcons.chevronRight,
                          size: 17,
                          color: AppColors.textMutedLight,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (canAccessAdmin) ...[
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _MoreRow(
                            icon: LucideIcons.shieldCheck,
                            title: user?.role.isAdminOrAbove == true
                                ? 'Admin & Company Console'
                                : 'Team Monitoring Console',
                            onTap: () => context.push('/admin'),
                          ),
                          if (canManageEmployees) ...[
                            const Divider(height: 1, indent: 50),
                            _MoreRow(
                              icon: LucideIcons.userCheck,
                              title: 'Employees & Invitations',
                              onTap: () => context.push('/admin/employees'),
                            ),
                            const Divider(height: 1, indent: 50),
                            _MoreRow(
                              icon: LucideIcons.usersRound,
                              title: 'Teams',
                              onTap: () => context.push('/admin/teams'),
                            ),
                            const Divider(height: 1, indent: 50),
                            _MoreRow(
                              icon: LucideIcons.history,
                              title: 'Activity Logs',
                              onTap: () => context.push('/admin/logs'),
                            ),
                          ],
                          const Divider(height: 1, indent: 50),
                          _MoreRow(
                            icon: LucideIcons.checkSquare,
                            title: 'Visit Verification Queue',
                            onTap: () => context.push('/admin/verification'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _MoreRow(
                          icon: LucideIcons.history,
                          title: 'Meeting History',
                          onTap: () => context.push('/history'),
                        ),
                        const Divider(height: 1, indent: 50),
                        _MoreRow(
                          icon: LucideIcons.mapPin,
                          title: 'Visit History',
                          onTap: () => context.push('/visits'),
                        ),
                        const Divider(height: 1, indent: 50),
                        _MoreRow(
                          icon: LucideIcons.barChart2,
                          title: 'Reports & Analytics',
                          onTap: () => context.push('/reports'),
                        ),
                        const Divider(height: 1, indent: 50),
                        _MoreRow(
                          icon: LucideIcons.keyRound,
                          title: 'Join Company via Invite Code',
                          onTap: () => context.push('/accept-invite'),
                        ),
                        const Divider(height: 1, indent: 50),
                        _MoreRow(
                          icon: LucideIcons.settings,
                          title: 'Settings',
                          onTap: () => context.push('/settings'),
                        ),
                        const Divider(height: 1, indent: 50),
                        _MoreRow(
                          icon: LucideIcons.user,
                          title: 'Profile',
                          onTap: () => context.push('/profile'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Logout',
                    icon: LucideIcons.logOut,
                    variant: AppButtonVariant.danger,
                    fullWidth: true,
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Logout from SmartMeet?',
                        message: 'You can sign back in anytime.',
                        confirmLabel: 'Logout',
                      );
                      if (ok) {
                        await ref.read(authRepositoryProvider).signOut();
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            const Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: AppColors.textMutedLight,
            ),
          ],
        ),
      ),
    );
  }
}
