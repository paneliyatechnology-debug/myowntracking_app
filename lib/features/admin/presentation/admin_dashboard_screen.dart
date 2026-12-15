import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/summary_card.dart';
import '../../../data/models/company.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  String _range = 'today'; // today | week | month | all
  String? _employeeId;
  VisitStatus? _visitStatus;

  Future<void> _openAnnouncementDialog() async {
    final payload = await showDialog<({String title, String body})>(
      context: context,
      builder: (_) => const _AnnouncementDialog(),
    );

    if (payload != null && mounted) {
      try {
        final count = await ref.read(smartMeetControllerProvider).sendAnnouncement(
              title: payload.title,
              body: payload.body,
            );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Announcement sent to $count team member(s)')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Announcement failed: $e')),
          );
        }
      }
    }
  }

  Future<void> _openCompanySettingsDialog(Company? existing) async {
    final user = ref.read(currentUserStreamProvider).asData?.value;
    if (user == null) return;

    final next = await showDialog<Company>(
      context: context,
      builder: (_) => _CompanySettingsDialog(
        existing: existing,
        fallbackCompanyId: user.effectiveCompanyId,
        fallbackCompanyName: user.effectiveCompanyName,
        fallbackCompanyCode: user.companyCode,
        fallbackOwnerUserId: user.userId,
      ),
    );

    if (next != null && mounted) {
      await ref.read(smartMeetControllerProvider).saveCompanySettings(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final perms = ref.watch(permissionServiceProvider);
    final company = ref.watch(currentCompanyProvider).asData?.value;
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final allVisits = ref.watch(visitsProvider).asData?.value ?? const [];
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final followups = ref.watch(followupsProvider).asData?.value ?? const [];
    final unreadNotifications =
        ref.watch(dashboardMetricsProvider).unreadNotificationsCount;

    if (!perms.canAccessAdminDashboard(user)) {
      return AppScaffold(
        appBar: AppBar(title: const Text('Command Center')),
        body: const AppCard(
          child: Text('Manager or Admin privileges are required to view team monitoring.'),
        ),
      );
    }

    final now = DateTime.now();
    final filteredVisits = allVisits.where((v) {
      if (_employeeId != null && v.effectiveEmployeeId != _employeeId) {
        return false;
      }
      if (_visitStatus != null && v.visitStatus != _visitStatus) {
        return false;
      }
      if (_range == 'today' && !DateTimeUtils.isToday(v.checkInTime)) {
        return false;
      }
      if (_range == 'week' &&
          v.checkInTime.isBefore(now.subtract(const Duration(days: 7)))) {
        return false;
      }
      if (_range == 'month' &&
          v.checkInTime.isBefore(now.subtract(const Duration(days: 30)))) {
        return false;
      }
      return true;
    }).toList();

    final todayVisits = allVisits.where((v) => DateTimeUtils.isToday(v.checkInTime)).length;
    final completedVisits =
        filteredVisits.where((v) => v.visitStatus == VisitStatus.completed).length;
    final inProgressVisits =
        filteredVisits.where((v) => v.visitStatus == VisitStatus.checkedIn).toList();
    final followupsDue =
        followups.where((f) => f.status.isActive && (f.isToday || f.isOverdue)).length;

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: Text(user!.role.isAdminOrAbove ? 'Super Admin Console' : 'Team Console'),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.push('/notifications'),
            icon: Badge(
              isLabelVisible: unreadNotifications > 0,
              label: Text('$unreadNotifications'),
              child: const Icon(LucideIcons.bell, size: 19),
            ),
          ),
          if (perms.canSendAnnouncements(user))
            IconButton(
              tooltip: 'Broadcast Announcement',
              icon: const Icon(LucideIcons.megaphone, size: 19),
              onPressed: _openAnnouncementDialog,
            ),
          if (perms.canManageCompanySettings(user))
            IconButton(
              tooltip: 'Company Settings',
              icon: const Icon(LucideIcons.slidersHorizontal, size: 19),
              onPressed: () => _openCompanySettingsDialog(company),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  company?.name ?? user.effectiveCompanyName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${(company?.companyCode.isNotEmpty == true ? company!.companyCode : user.companyCode).isNotEmpty ? "Code: ${company?.companyCode.isNotEmpty == true ? company!.companyCode : user.companyCode} · " : ""}${user.role.label} · ${employees.length} employees · ${clients.length} clients',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AppButton(
                      label: 'Employees',
                      icon: LucideIcons.userCheck,
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/admin/employees'),
                    ),
                    AppButton(
                      label: 'Teams',
                      icon: LucideIcons.users,
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/admin/teams'),
                    ),
                    AppButton(
                      label: 'Verify Visits',
                      icon: LucideIcons.shieldCheck,
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/admin/verification'),
                    ),
                    AppButton(
                      label: 'Audit & Attendance',
                      icon: LucideIcons.activity,
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/admin/logs'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          AppCard(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 460;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'today', label: Text('Today')),
                          ButtonSegment(value: 'week', label: Text('7 Days')),
                          ButtonSegment(value: 'month', label: Text('30 Days')),
                          ButtonSegment(value: 'all', label: Text('All')),
                        ],
                        selected: {_range},
                        onSelectionChanged: (s) =>
                            setState(() => _range = s.first),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flex(
                      direction: narrow ? Axis.vertical : Axis.horizontal,
                      children: [
                        Flexible(
                          flex: narrow ? 0 : 1,
                          child: DropdownButtonFormField<String?>(
                            initialValue: _employeeId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Employee',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Employees', overflow: TextOverflow.ellipsis),
                              ),
                              ...employees.map(
                                (e) => DropdownMenuItem<String?>(
                                  value: e.userId,
                                  child: Text(
                                    e.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _employeeId = v),
                          ),
                        ),
                        SizedBox(width: narrow ? 0 : 10, height: narrow ? 8 : 0),
                        Flexible(
                          flex: narrow ? 0 : 1,
                          child: DropdownButtonFormField<VisitStatus?>(
                            initialValue: _visitStatus,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Visit Status',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<VisitStatus?>(
                                value: null,
                                child: Text('All Statuses', overflow: TextOverflow.ellipsis),
                              ),
                              ...VisitStatus.values.map(
                                (s) => DropdownMenuItem<VisitStatus?>(
                                  value: s,
                                  child: Text(s.label, overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _visitStatus = v),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 700 ? 4 : 2;
              const spacing = 10.0;
              final w = (constraints.maxWidth - spacing * (cols - 1)) / cols;
              final items = [
                ("Today's Visits", todayVisits, LucideIcons.mapPin, AppColors.cobaltBlue),
                ('Completed Visits', completedVisits, LucideIcons.checkCircle2, AppColors.sageEmerald),
                ('In Progress', inProgressVisits.length, LucideIcons.navigation, AppColors.warmAmber),
                ('Follow-ups Due', followupsDue, LucideIcons.bellRing, AppColors.danger),
                ('Total Employees', employees.length, LucideIcons.users, AppColors.cobaltBlue),
                ('Total Clients', clients.length, LucideIcons.building2, AppColors.graphite),
              ];
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: items
                    .map(
                      (i) => SizedBox(
                        width: w,
                        child: SummaryCard(
                          title: i.$1,
                          count: i.$2,
                          icon: i.$3,
                          accentColor: i.$4,
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SizedBox(height: 18),

          AppSectionHeader(
            title: 'Live In-Progress Visits (${inProgressVisits.length})',
          ),
          const SizedBox(height: 8),
          if (inProgressVisits.isEmpty)
            const AppCard(
              child: Text('No employees are currently checked in on a visit.'),
            )
          else
            ...inProgressVisits.map(
              (v) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => context.push('/visits/${v.id}'),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.navigation, size: 18, color: AppColors.warmAmber),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${v.employeeName.isNotEmpty ? v.employeeName : 'Field Exec'} → ${v.clientName}',
                              style: Theme.of(context).textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'Checked in ${DateTimeUtils.formatDateTime(v.checkInTime)} · ±${v.accuracyMeters.toStringAsFixed(0)}m',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      AppStatusBadge(
                        label: v.verificationStatus.label,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 16),
          AppSectionHeader(
            title: 'Recent Visit Monitoring',
            actionLabel: 'Verify Queue',
            onAction: () => context.push('/admin/verification'),
          ),
          const SizedBox(height: 8),
          ...filteredVisits.take(8).map(
                (v) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    onTap: () => context.push('/visits/${v.id}'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${v.clientName}${v.employeeName.isNotEmpty ? ' · ${v.employeeName}' : ''}',
                                style: Theme.of(context).textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DateTimeUtils.formatDateTime(v.checkInTime)} · ${v.formattedDuration}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        AppStatusBadge(
                          label: v.verificationStatus.label,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _AnnouncementDialog extends StatefulWidget {
  const _AnnouncementDialog();

  @override
  State<_AnnouncementDialog> createState() => _AnnouncementDialogState();
}

class _AnnouncementDialogState extends State<_AnnouncementDialog> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Send Company Announcement',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_titleCtrl.text.trim().isEmpty ||
                _bodyCtrl.text.trim().isEmpty) {
              return;
            }
            Navigator.pop(context, (
              title: _titleCtrl.text,
              body: _bodyCtrl.text,
            ));
          },
          child: const Text('Send Push'),
        ),
      ],
      children: [
        AppTextField(
          controller: _titleCtrl,
          label: 'Title *',
          hint: 'Weekly Visit Reminder',
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _bodyCtrl,
          label: 'Message *',
          hint: 'Please check in with live selfie at client locations.',
          maxLines: 3,
        ),
      ],
    );
  }
}

class _CompanySettingsDialog extends StatefulWidget {
  const _CompanySettingsDialog({
    required this.existing,
    required this.fallbackCompanyId,
    required this.fallbackCompanyName,
    required this.fallbackCompanyCode,
    required this.fallbackOwnerUserId,
  });

  final Company? existing;
  final String fallbackCompanyId;
  final String fallbackCompanyName;
  final String fallbackCompanyCode;
  final String fallbackOwnerUserId;

  @override
  State<_CompanySettingsDialog> createState() => _CompanySettingsDialogState();
}

class _CompanySettingsDialogState extends State<_CompanySettingsDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _industryCtrl;
  late final TextEditingController _gpsCtrl;
  late bool _requireCheckoutSelfie;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?.name ?? widget.fallbackCompanyName,
    );
    _industryCtrl = TextEditingController(text: widget.existing?.industry ?? '');
    _gpsCtrl = TextEditingController(
      text: (widget.existing?.acceptableGpsAccuracyMeters ?? 50).toStringAsFixed(0),
    );
    _requireCheckoutSelfie = widget.existing?.requireCheckoutSelfie ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _industryCtrl.dispose();
    _gpsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Company Settings',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_nameCtrl.text.trim().isEmpty) return;
            final now = DateTime.now();
            Navigator.pop(
              context,
              Company(
                id: widget.existing?.id ?? widget.fallbackCompanyId,
                companyCode:
                    widget.existing?.companyCode ?? widget.fallbackCompanyCode,
                name: _nameCtrl.text.trim(),
                ownerUserId:
                    widget.existing?.ownerUserId ?? widget.fallbackOwnerUserId,
                industry: _industryCtrl.text.trim(),
                acceptableGpsAccuracyMeters:
                    (double.tryParse(_gpsCtrl.text.trim()) ?? 50).clamp(5, 500),
                requireCheckoutSelfie: _requireCheckoutSelfie,
                createdAt: widget.existing?.createdAt ?? now,
                updatedAt: now,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
      children: [
        AppTextField(
          controller: _nameCtrl,
          label: 'Company Name *',
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _industryCtrl,
          label: 'Industry',
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _gpsCtrl,
          label: 'Max Verified GPS Accuracy (meters)',
          keyboardType: TextInputType.number,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _requireCheckoutSelfie,
          title: const Text('Require Check-Out Selfie'),
          onChanged: (v) => setState(() => _requireCheckoutSelfie = v),
        ),
      ],
    );
  }
}
