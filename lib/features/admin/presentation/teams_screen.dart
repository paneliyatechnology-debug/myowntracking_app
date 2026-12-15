import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../data/models/company.dart';
import '../../../data/providers/app_providers.dart';

class TeamsScreen extends ConsumerWidget {
  const TeamsScreen({super.key});

  Future<void> _openTeamDialog(
    BuildContext context,
    WidgetRef ref, {
    TeamRecord? existing,
  }) async {
    final user = ref.read(currentUserStreamProvider).asData?.value;
    final employees = ref.read(employeesProvider).asData?.value ?? const [];
    if (user == null) return;

    final record = await showDialog<TeamRecord>(
      context: context,
      builder: (_) => _TeamFormDialog(
        user: user,
        employees: employees,
        existing: existing,
      ),
    );
    if (record != null) {
      await ref.read(smartMeetControllerProvider).saveTeamRecord(record);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final canManage = ref.watch(permissionServiceProvider).canManageTeams(user);
    final teams = ref.watch(teamsProvider).asData?.value ?? const [];
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Teams'),
        actions: [
          if (canManage)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppButton(
                label: 'New Team',
                icon: LucideIcons.plus,
                onPressed: () => _openTeamDialog(context, ref),
              ),
            ),
        ],
      ),
      body: teams.isEmpty
          ? AppEmptyState(
              icon: LucideIcons.users,
              title: 'No teams created yet',
              subtitle: 'Group field executives under team leaders and managers.',
              actionLabel: canManage ? 'Create Team' : null,
              onAction: canManage ? () => _openTeamDialog(context, ref) : null,
            )
          : Column(
              children: teams.map((team) {
                final memberNames = employees
                    .where((e) =>
                        e.teamId == team.id || team.memberIds.contains(e.userId))
                    .map((e) => e.name)
                    .toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                team.name,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Manager: ${team.managerName.isNotEmpty ? team.managerName : 'Unassigned'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                memberNames.isEmpty
                                    ? '${team.memberIds.length} member(s)'
                                    : memberNames.join(', '),
                                style: Theme.of(context).textTheme.bodyMedium,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (canManage) ...[
                          IconButton(
                            tooltip: 'Edit team',
                            icon: const Icon(LucideIcons.pencil, size: 17),
                            onPressed: () =>
                                _openTeamDialog(context, ref, existing: team),
                          ),
                          IconButton(
                            tooltip: 'Delete team',
                            icon: const Icon(LucideIcons.trash2, size: 17),
                            onPressed: () => ref
                                .read(smartMeetControllerProvider)
                                .deleteTeamRecord(team.id),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }
}

class _TeamFormDialog extends StatefulWidget {
  const _TeamFormDialog({
    required this.user,
    required this.employees,
    this.existing,
  });

  final dynamic user;
  final List<dynamic> employees;
  final TeamRecord? existing;

  @override
  State<_TeamFormDialog> createState() => _TeamFormDialogState();
}

class _TeamFormDialogState extends State<_TeamFormDialog> {
  late final TextEditingController _nameCtrl;
  String? _managerId;
  late final Set<String> _selectedMembers;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _managerId = widget.existing?.managerId.isNotEmpty == true
        ? widget.existing!.managerId
        : null;
    _selectedMembers = {...(widget.existing?.memberIds ?? const <String>[])};
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final managers = widget.employees
        .where((e) => e.role.isManagerOrAbove == true && e.isActive == true)
        .toList();
    return AppFormDialog(
      title: widget.existing == null ? 'Create Team' : 'Edit Team',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_nameCtrl.text.trim().isEmpty) return;
            final now = DateTime.now();
            final mgrName = widget.employees
                    .where((e) => e.userId == _managerId)
                    .firstOrNull
                    ?.name as String? ??
                '';
            Navigator.pop(
              context,
              TeamRecord(
                id: widget.existing?.id ??
                    'team_${const Uuid().v4().substring(0, 8)}',
                companyId: widget.user.effectiveCompanyId as String,
                name: _nameCtrl.text.trim(),
                managerId: _managerId ?? '',
                managerName: mgrName,
                memberIds: _selectedMembers.toList(),
                createdAt: widget.existing?.createdAt ?? now,
                updatedAt: now,
              ),
            );
          },
          child: const Text('Save Team'),
        ),
      ],
      children: [
        AppTextField(
          controller: _nameCtrl,
          label: 'Team Name *',
          hint: 'e.g. West Retail Team',
        ),
        AppDropdownField<String?>(
          value: _managerId,
          label: 'Team Manager',
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Unassigned', overflow: TextOverflow.ellipsis),
            ),
            ...managers.map(
              (m) => DropdownMenuItem<String?>(
                value: m.userId as String,
                child: Text(
                  '${m.name} (${m.role.label})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: (v) => setState(() => _managerId = v),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Team Members',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            ...widget.employees.map(
              (emp) => CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _selectedMembers.contains(emp.userId),
                title:
                    Text(emp.name as String, overflow: TextOverflow.ellipsis),
                subtitle: Text(emp.role.label as String),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selectedMembers.add(emp.userId as String);
                  } else {
                    _selectedMembers.remove(emp.userId);
                  }
                }),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
