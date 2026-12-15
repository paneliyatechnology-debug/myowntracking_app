import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/company.dart';
import '../../data/providers/app_providers.dart';

/// Dynamic company-scoped staff assignment selector.
/// Renders only when the active user holds Manager, Admin, or Super Admin
/// assignment permissions; populates exclusively from active company employees.
class AssignToStaffField extends ConsumerWidget {
  const AssignToStaffField({
    super.key,
    required this.selectedUserId,
    required this.onChanged,
    this.label = 'Assign To Staff',
    this.enabled = true,
  });

  final String selectedUserId;
  final ValueChanged<EmployeeRecord?> onChanged;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actor = ref.watch(currentUserStreamProvider).asData?.value;
    final canAssign =
        ref.watch(permissionServiceProvider).canAssignClientsAndFollowups(actor);
    if (!canAssign || actor == null) {
      return const SizedBox.shrink();
    }

    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final managedIds = ref.watch(managedTeamMemberIdsProvider);
    final eligible = employees
        .where(
          (e) =>
              e.isActive &&
              e.companyId == actor.effectiveCompanyId &&
              (actor.role.isAdminOrAbove || managedIds.contains(e.userId)),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final validSelected =
        selectedUserId.isNotEmpty &&
                eligible.any((e) => e.userId == selectedUserId)
            ? selectedUserId
            : '';

    return DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: validSelected,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(LucideIcons.userCheck, size: 18),
        helperText: validSelected.isNotEmpty && validSelected != actor.userId
            ? 'Assigned staff receives a push & in-app notification immediately.'
            : 'Leave on Myself to handle personally, or assign to a staff member.',
      ),
      items: [
        DropdownMenuItem<String>(
          value: '',
          child: Text('Myself (${actor.name})'),
        ),
        for (final emp in eligible)
          if (emp.userId != actor.userId)
            DropdownMenuItem<String>(
              value: emp.userId,
              child: Text(
                '${emp.name} · ${emp.role.label}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: !enabled
          ? null
          : (value) {
              final nextId = value ?? '';
              if (nextId.isEmpty) {
                onChanged(null);
              } else {
                onChanged(
                  eligible.where((e) => e.userId == nextId).firstOrNull,
                );
              }
            },
    );
  }
}
