import 'package:flutter/services.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_layout.dart';
import '../../../core/config/api_config.dart';
import '../../../core/services/firebase_bootstrap.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/company.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends ConsumerState<EmployeesScreen> {
  final _searchCtrl = TextEditingController();
  int _tabIndex = 0;
  final Set<String> _revoking = {};

  Future<void> _revokeInvitation(EmployeeInvitation invitation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppFormDialog(
        title: 'Revoke invitation?',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke'),
          ),
        ],
        children: [
          Text(
            'The invitation for ${invitation.email} will no longer work.',
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _revoking.add(invitation.id));
    try {
      await FirebaseFunctions.instance.httpsCallable('revokeEmployeeInvitation').call({
        'companyId': invitation.companyId,
        'invitationId': invitation.id,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invitation revoked.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to revoke invitation. Please retry.')));
    } finally {
      if (mounted) setState(() => _revoking.remove(invitation.id));
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCreateEmployeeDialog() async {
    final actor = ref.read(currentUserStreamProvider).asData?.value;
    final perms = ref.read(permissionServiceProvider);
    final teams = ref.read(teamsProvider).asData?.value ?? const [];
    final employees = ref.read(employeesProvider).asData?.value ?? const [];
    if (actor == null || !perms.canManageEmployees(actor)) return;

    final assignableRoles = UserRole.values
        .where((r) => perms.canAssignRole(actor, r))
        .toList();
    if (assignableRoles.isEmpty) return;

    final created = await showDialog<EmployeeProvisionResult?>(
      context: context,
      builder: (_) => _EmployeeFormDialog<EmployeeProvisionResult>(
        title: 'Add Company Employee',
        submitLabel: 'Create & Email',
        includePassword: true,
        assignableRoles: assignableRoles,
        teams: teams,
        employees: employees,
        onSubmit: ({
          required String name,
          required String email,
          required String password,
          required String phone,
          required String designation,
          required UserRole role,
          required String teamId,
          required String managerId,
        }) =>
            ref.read(smartMeetControllerProvider).createEmployeeAccount(
                  email: email,
                  name: name,
                  password: password,
                  phone: phone,
                  designation: designation,
                  role: role,
                  teamId: teamId,
                  managerId: managerId,
                ),
      ),
    );

    if (created != null && mounted) {
      final shareText =
          'SmartMeet Login Credentials\nCompany Code: ${created.companyCode}\nEmail: ${created.employee.email}\nPassword: ${created.temporaryPassword}\nRole: ${created.employee.role.label}';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AppFormDialog(
          title: 'Employee Created',
          fieldSpacing: AppLayout.compactGap,
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: shareText));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Credentials copied')),
                );
              },
              child: const Text('Copy All'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
          children: [
            Text(
              '${created.employee.name} (${created.employee.role.label})',
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
            SelectableText(
              'Company Code: ${created.companyCode}\n'
              'Email: ${created.employee.email}\n'
              'Password: ${created.temporaryPassword}',
              style: Theme.of(ctx).textTheme.bodyLarge,
            ),
            Text(
              created.emailStatusMessage,
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: created.emailSent
                        ? AppColors.sageEmerald
                        : AppColors.mutedSlate,
                  ),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openInviteDialog() async {
    final actor = ref.read(currentUserStreamProvider).asData?.value;
    final perms = ref.read(permissionServiceProvider);
    final teams = ref.read(teamsProvider).asData?.value ?? const [];
    final employees = ref.read(employeesProvider).asData?.value ?? const [];
    if (actor == null || !perms.canManageEmployees(actor)) return;

    final assignableRoles = UserRole.values
        .where((r) => perms.canAssignRole(actor, r))
        .toList();
    if (assignableRoles.isEmpty) return;

    final invited = await showDialog<EmployeeInvitation?>(
      context: context,
      builder: (_) => _EmployeeFormDialog<EmployeeInvitation>(
        title: 'Invite Employee',
        submitLabel: 'Send Invitation',
        includePassword: false,
        assignableRoles: assignableRoles,
        teams: teams,
        employees: employees,
        onSubmit: ({
          required String name,
          required String email,
          required String password,
          required String phone,
          required String designation,
          required UserRole role,
          required String teamId,
          required String managerId,
        }) =>
            ref.read(smartMeetControllerProvider).inviteEmployee(
                  email: email,
                  name: name,
                  phone: phone,
                  designation: designation,
                  role: role,
                  teamId: teamId,
                  managerId: managerId,
                ),
      ),
    );

    if (invited != null && mounted) {
      final hasCreds = (invited.temporaryPassword ?? '').isNotEmpty;
      final copyPayload = hasCreds
          ? 'SmartMeet Login Credentials\nCompany Code: ${invited.companyCode ?? actor.companyCode}\nEmail: ${invited.email}\nPassword: ${invited.temporaryPassword}\nInvite Code: ${invited.plainToken ?? ''}'
          : (invited.plainToken ?? '');
      await showDialog<void>(
        context: context,
        builder: (ctx) => AppFormDialog(
          title: hasCreds ? 'Employee Invited & Created' : 'Invitation Created',
          fieldSpacing: AppLayout.compactGap,
          actions: [
            if (copyPayload.isNotEmpty)
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: copyPayload));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        hasCreds ? 'Credentials copied' : 'Invite code copied',
                      ),
                    ),
                  );
                },
                child: Text(hasCreds ? 'Copy All' : 'Copy Code'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
          children: [
            Text(
              'Invited ${invited.name} (${invited.email}) as ${invited.role.label}.',
            ),
            Text(
              invited.emailDeliveryStatus == 'sent'
                  ? 'Invitation email sent.'
                  : 'Invitation email was not sent. Contact your administrator to check email configuration.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            if (hasCreds)
              SelectableText(
                'Company Code: ${invited.companyCode ?? actor.companyCode}\n'
                'Email: ${invited.email}\n'
                'Password: ${invited.temporaryPassword}\n'
                'Invite Code: ${invited.plainToken ?? ''}',
                style: Theme.of(ctx).textTheme.bodyLarge,
              )
            else if (invited.plainToken != null &&
                invited.plainToken!.isNotEmpty) ...[
              Text(
                'Share this verification code:',
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              SelectableText(
                invited.plainToken!,
                style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                      letterSpacing: 1.2,
                    ),
              ),
            ],
          ],
        ),
      );
    }
  }

  Future<void> _editEmployee(EmployeeRecord emp) async {
    final actor = ref.read(currentUserStreamProvider).asData?.value;
    final perms = ref.read(permissionServiceProvider);
    final teams = ref.read(teamsProvider).asData?.value ?? const [];
    final employees = ref.read(employeesProvider).asData?.value ?? const [];
    if (actor == null || !perms.canEditEmployee(actor, emp)) return;

    final assignableRoles = UserRole.values
        .where((r) => r == emp.role || perms.canAssignRole(actor, r))
        .toList();

    final updated = await showDialog<EmployeeRecord>(
      context: context,
      builder: (_) => _EditEmployeeDialog(
        employee: emp,
        assignableRoles: assignableRoles,
        teams: teams,
        employees: employees,
      ),
    );

    if (updated != null && mounted) {
      await ref.read(smartMeetControllerProvider).updateEmployeeRecord(updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(currentUserStreamProvider).asData?.value;
    final perms = ref.watch(permissionServiceProvider);
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final invitations =
        ref.watch(employeeInvitationsProvider).asData?.value ?? const [];
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];

    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredEmployees = employees.where((e) {
      if (query.isEmpty) return true;
      return e.name.toLowerCase().contains(query) ||
          e.email.toLowerCase().contains(query) ||
          e.designation.toLowerCase().contains(query);
    }).toList();

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Employees & Invitations'),
        actions: [
          if (perms.canManageEmployees(actor))
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppButton(
                label: 'Add Employee',
                icon: LucideIcons.userPlus,
                onPressed: _openCreateEmployeeDialog,
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (actor != null && actor.companyCode.isNotEmpty) ...[
            AppCard(
              child: Row(
                children: [
                  const Icon(LucideIcons.keyRound, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Company Code: ${actor.companyCode}',
                      style: Theme.of(context).textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy Company Code',
                    icon: const Icon(LucideIcons.copy, size: 15),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: actor.companyCode));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Company Code copied')),
                      );
                    },
                  ),
                  TextButton(
                    onPressed: _openInviteDialog,
                    child: const Text('Invite Code'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          AppSearchField(
            controller: _searchCtrl,
            hint: 'Search employee name, email, role...',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (perms.canManageEmployees(actor)) ...[
            SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text('Directory (${employees.length})'),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('Invitations (${invitations.length})'),
                ),
              ],
              selected: {_tabIndex},
              onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
            ),
            const SizedBox(height: 12),
          ],
          if (_tabIndex == 0) ...[
            if (filteredEmployees.isEmpty)
              const AppEmptyState(
                icon: LucideIcons.users,
                title: 'No matching employees',
                subtitle: 'Invite field executives or managers to build your company team.',
              )
            else
              ...filteredEmployees.map((emp) {
                final empVisits = visits
                    .where((v) => v.effectiveEmployeeId == emp.userId)
                    .length;
                final editable = perms.canEditEmployee(actor, emp);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    onTap: editable ? () => _editEmployee(emp) : null,
                    child: Row(
                      children: [
                        AppAvatar(name: emp.name, radius: 21),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                emp.name,
                                style: Theme.of(context).textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${emp.designation} · ${emp.email}',
                                style: Theme.of(context).textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  AppStatusBadge(label: emp.role.label, compact: true),
                                  AppStatusBadge(
                                    label: emp.isActive ? 'Active' : 'Inactive',
                                    emphasized: !emp.isActive,
                                    compact: true,
                                  ),
                                  AppStatusBadge(
                                    label: '$empVisits visits',
                                    compact: true,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (editable)
                          const Icon(LucideIcons.chevronRight, size: 17),
                      ],
                    ),
                  ),
                );
              }),
          ] else ...[
            if (invitations.isEmpty)
              const AppEmptyState(
                icon: LucideIcons.mailPlus,
                title: 'No employee invitations',
                subtitle: 'Tap Invite to create an expiring company join code.',
              )
            else
              ...invitations.map(
                (inv) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${inv.name} (${inv.role.label})',
                                style: Theme.of(context).textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                inv.email,
                                style: Theme.of(context).textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        AppStatusBadge(label: inv.status, compact: true),
                        if (FirebaseBootstrap.isFirebaseActive && !ApiConfig.isRestBackendEnabled && inv.status == 'pending')
                          IconButton(
                            tooltip: 'Revoke invitation',
                            onPressed: _revoking.contains(inv.id) ? null : () => _revokeInvitation(inv),
                            icon: const Icon(LucideIcons.x, size: 18),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _EmployeeFormDialog<T> extends StatefulWidget {
  const _EmployeeFormDialog({
    required this.title,
    required this.submitLabel,
    required this.includePassword,
    required this.assignableRoles,
    required this.teams,
    required this.employees,
    required this.onSubmit,
  });

  final String title;
  final String submitLabel;
  final bool includePassword;
  final List<UserRole> assignableRoles;
  final List<TeamRecord> teams;
  final List<EmployeeRecord> employees;
  final Future<T> Function({
    required String name,
    required String email,
    required String password,
    required String phone,
    required String designation,
    required UserRole role,
    required String teamId,
    required String managerId,
  }) onSubmit;

  @override
  State<_EmployeeFormDialog<T>> createState() => _EmployeeFormDialogState<T>();
}

class _EmployeeFormDialogState<T> extends State<_EmployeeFormDialog<T>> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _designationCtrl = TextEditingController(text: 'Sales Executive');
  UserRole _selectedRole = UserRole.employee;
  String _selectedTeamId = '';
  String _selectedManagerId = '';
  String? _errorMsg;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (!widget.assignableRoles.contains(_selectedRole)) {
      _selectedRole = widget.assignableRoles.first;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _designationCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final managers = widget.employees
        .where((e) => e.role.isManagerOrAbove && e.isActive)
        .toList();
    return AppFormDialog(
      title: widget.title,
      errorMessage: _errorMsg,
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting
              ? null
              : () async {
                  if (_nameCtrl.text.trim().isEmpty ||
                      !_emailCtrl.text.contains('@')) {
                    setState(() => _errorMsg = 'Enter valid name and email.');
                    return;
                  }
                  setState(() {
                    _submitting = true;
                    _errorMsg = null;
                  });
                  try {
                    final res = await widget.onSubmit(
                      name: _nameCtrl.text.trim(),
                      email: _emailCtrl.text.trim(),
                      password: _passwordCtrl.text,
                      phone: _phoneCtrl.text.trim(),
                      designation: _designationCtrl.text.trim(),
                      role: _selectedRole,
                      teamId: _selectedTeamId,
                      managerId: _selectedManagerId,
                    );
                    if (context.mounted) Navigator.pop(context, res);
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        _submitting = false;
                        _errorMsg = e.toString().replaceFirst('Exception: ', '');
                      });
                    }
                  }
                },
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(widget.submitLabel),
        ),
      ],
      children: [
        AppTextField(
          controller: _nameCtrl,
          label: 'Full Name *',
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _emailCtrl,
          label: 'Work Email *',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        if (widget.includePassword)
          AppTextField(
            controller: _passwordCtrl,
            label: 'Password (Optional)',
            hint: 'Auto-generated if left empty',
            textInputAction: TextInputAction.next,
          ),
        AppTextField(
          controller: _phoneCtrl,
          label: 'Mobile Number',
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _designationCtrl,
          label: 'Designation',
          textInputAction: TextInputAction.next,
        ),
        AppDropdownField<UserRole>(
          value: _selectedRole,
          label: 'Assigned Role',
          items: widget.assignableRoles
              .map(
                (r) => DropdownMenuItem(
                  value: r,
                  child: Text(r.label, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (r) {
            if (r != null) setState(() => _selectedRole = r);
          },
        ),
        if (widget.teams.isNotEmpty)
          AppDropdownField<String>(
            value: _selectedTeamId,
            label: 'Team (Optional)',
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('No team', overflow: TextOverflow.ellipsis),
              ),
              ...widget.teams.map(
                (t) => DropdownMenuItem(
                  value: t.id,
                  child: Text(t.name, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (v) => setState(() => _selectedTeamId = v ?? ''),
          ),
        if (managers.isNotEmpty)
          AppDropdownField<String>(
            value: _selectedManagerId,
            label: 'Reporting Manager',
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text(
                  'None / Direct to Admin',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...managers.map(
                (m) => DropdownMenuItem(
                  value: m.userId,
                  child: Text(
                    '${m.name} (${m.role.label})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (v) => setState(() => _selectedManagerId = v ?? ''),
          ),
      ],
    );
  }
}

class _EditEmployeeDialog extends StatefulWidget {
  const _EditEmployeeDialog({
    required this.employee,
    required this.assignableRoles,
    required this.teams,
    required this.employees,
  });

  final EmployeeRecord employee;
  final List<UserRole> assignableRoles;
  final List<TeamRecord> teams;
  final List<EmployeeRecord> employees;

  @override
  State<_EditEmployeeDialog> createState() => _EditEmployeeDialogState();
}

class _EditEmployeeDialogState extends State<_EditEmployeeDialog> {
  late final TextEditingController _designationCtrl;
  late UserRole _role;
  late String _teamId;
  late String _managerId;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    _designationCtrl = TextEditingController(text: widget.employee.designation);
    _role = widget.employee.role;
    _teamId = widget.employee.teamId;
    _managerId = widget.employee.managerId;
    _isActive = widget.employee.isActive;
  }

  @override
  void dispose() {
    _designationCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Manage ${widget.employee.name}',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            widget.employee.copyWith(
              role: _role,
              designation: _designationCtrl.text.trim(),
              teamId: _teamId,
              managerId: _managerId,
              isActive: _isActive,
            ),
          ),
          child: const Text('Save Changes'),
        ),
      ],
      children: [
        AppTextField(
          controller: _designationCtrl,
          label: 'Designation',
        ),
        AppDropdownField<UserRole>(
          value: widget.assignableRoles.contains(_role)
              ? _role
              : widget.assignableRoles.first,
          label: 'Role',
          items: widget.assignableRoles
              .map(
                (r) => DropdownMenuItem(
                  value: r,
                  child: Text(r.label, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _role = v);
          },
        ),
        AppDropdownField<String>(
          value: widget.teams.any((t) => t.id == _teamId) ? _teamId : '',
          label: 'Team',
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Unassigned', overflow: TextOverflow.ellipsis),
            ),
            ...widget.teams.map(
              (t) => DropdownMenuItem(
                value: t.id,
                child: Text(t.name, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
          onChanged: (v) => setState(() => _teamId = v ?? ''),
        ),
        AppDropdownField<String>(
          value: widget.employees.any((e) => e.userId == _managerId)
              ? _managerId
              : '',
          label: 'Reporting Manager',
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('None', overflow: TextOverflow.ellipsis),
            ),
            ...widget.employees
                .where((e) =>
                    e.userId != widget.employee.userId &&
                    e.role.isManagerOrAbove)
                .map(
                  (m) => DropdownMenuItem(
                    value: m.userId,
                    child: Text(m.name, overflow: TextOverflow.ellipsis),
                  ),
                ),
          ],
          onChanged: (v) => setState(() => _managerId = v ?? ''),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _isActive,
          title: const Text('Active Account'),
          onChanged: (v) => setState(() => _isActive = v),
        ),
      ],
    );
  }
}
