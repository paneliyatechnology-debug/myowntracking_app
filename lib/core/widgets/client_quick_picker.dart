import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/client.dart';
import '../theme/app_colors.dart';

/// Reusable quick-selection dropdown for picking a saved client/visitor,
/// with clear support for unselecting back to manual entry.
class ClientQuickPicker extends StatelessWidget {
  const ClientQuickPicker({
    super.key,
    required this.clients,
    required this.selectedClientId,
    required this.onSelected,
    required this.onCleared,
    this.hintText = 'Quick pick saved client / visitor...',
  });

  final List<Client> clients;
  final String selectedClientId;
  final ValueChanged<Client> onSelected;
  final VoidCallback onCleared;
  final String hintText;

  static const String _noneValue = '__none__';

  @override
  Widget build(BuildContext context) {
    if (clients.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final selectedClient =
        clients.where((c) => c.id == selectedClientId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('client_picker_${selectedClient?.id ?? 'none'}'),
                isExpanded: true,
                initialValue: selectedClient?.id,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: hintText,
                  prefixIcon: const Icon(LucideIcons.users, size: 18),
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: _noneValue,
                    child: Text(
                      '— None (Enter New) —',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...clients.map(
                    (c) => DropdownMenuItem<String>(
                      value: c.id,
                      child: Text(
                        _labelFor(c),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (id) {
                  if (id == null || id == _noneValue) {
                    onCleared();
                    return;
                  }
                  final match = clients.where((c) => c.id == id).firstOrNull;
                  if (match != null) {
                    onSelected(match);
                  }
                },
              ),
            ),
            if (selectedClient != null) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: 'Unselect',
                child: OutlinedButton.icon(
                  onPressed: onCleared,
                  icon: const Icon(LucideIcons.x, size: 15),
                  label: const Text('Clear'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.danger.withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    textStyle: theme.textTheme.labelMedium,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  String _labelFor(Client c) {
    if (c.businessName.isNotEmpty && c.businessName != c.name) {
      return '${c.businessName} · ${c.name}';
    }
    if (c.mobile.isNotEmpty) {
      return '${c.name} · ${c.mobile}';
    }
    return c.name;
  }
}
