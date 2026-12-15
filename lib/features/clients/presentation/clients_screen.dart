import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../data/providers/app_providers.dart';
import 'client_form_dialog.dart';

class ClientsScreen extends ConsumerStatefulWidget {
  const ClientsScreen({super.key});

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends ConsumerState<ClientsScreen> {
  final _searchCtrl = TextEditingController();
  String _selectedCity = 'All';
  String _businessFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clientsAsync = ref.watch(clientsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 108),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppHeader(
                    title: 'Clients',
                    actions: [
                      AppButton(
                        label: 'Add Client',
                        icon: LucideIcons.plus,
                        onPressed: () => showClientFormDialog(context, ref),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  clientsAsync.when(
                    loading: () => const AppLoadingState(),
                    error: (e, _) => Text('Error loading clients: $e'),
                    data: (clients) {
                      final cities = {
                        'All',
                        ...clients
                            .map((c) => c.city.trim())
                            .where((c) => c.isNotEmpty),
                      }.toList();
                      final businesses = {
                        'All',
                        ...clients
                            .map((c) => c.businessName.trim())
                            .where((b) => b.isNotEmpty),
                      }.toList();

                      final query = _searchCtrl.text.trim().toLowerCase();
                      final filtered = clients.where((c) {
                        if (_selectedCity != 'All' &&
                            c.city.trim() != _selectedCity) {
                          return false;
                        }
                        if (_businessFilter != 'All' &&
                            c.businessName.trim() != _businessFilter) {
                          return false;
                        }
                        if (query.isEmpty) return true;
                        return c.name.toLowerCase().contains(query) ||
                            c.businessName.toLowerCase().contains(query) ||
                            c.mobile.toLowerCase().contains(query) ||
                            c.city.toLowerCase().contains(query);
                      }).toList();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppSearchField(
                            controller: _searchCtrl,
                            hint: 'Search name, business, mobile...',
                            onChanged: (_) => setState(() {}),
                          ),
                          if (cities.length > 1 || businesses.length > 1) ...[
                            const SizedBox(height: 10),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  if (cities.length > 1)
                                    PopupMenuButton<String>(
                                      onSelected: (v) =>
                                          setState(() => _selectedCity = v),
                                      itemBuilder: (_) => cities
                                          .map((c) => PopupMenuItem(
                                                value: c,
                                                child: Text(c),
                                              ))
                                          .toList(),
                                      child: _FilterPill(
                                        label: _selectedCity == 'All'
                                            ? 'City'
                                            : _selectedCity,
                                        active: _selectedCity != 'All',
                                      ),
                                    ),
                                  if (cities.length > 1 &&
                                      businesses.length > 1)
                                    const SizedBox(width: 8),
                                  if (businesses.length > 1)
                                    PopupMenuButton<String>(
                                      onSelected: (v) =>
                                          setState(() => _businessFilter = v),
                                      itemBuilder: (_) => businesses
                                          .map((b) => PopupMenuItem(
                                                value: b,
                                                child: Text(b),
                                              ))
                                          .toList(),
                                      child: _FilterPill(
                                        label: _businessFilter == 'All'
                                            ? 'Business'
                                            : _businessFilter,
                                        active: _businessFilter != 'All',
                                      ),
                                    ),
                                  if (_selectedCity != 'All' ||
                                      _businessFilter != 'All') ...[
                                    const SizedBox(width: 8),
                                    TextButton(
                                      onPressed: () => setState(() {
                                        _selectedCity = 'All';
                                        _businessFilter = 'All';
                                      }),
                                      child: const Text('Clear'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          if (filtered.isEmpty)
                            AppEmptyState(
                              icon: LucideIcons.users,
                              title: 'No clients found',
                              subtitle:
                                  'Add a client or adjust your search filter.',
                              actionLabel: 'Add Client',
                              onAction: () =>
                                  showClientFormDialog(context, ref),
                            )
                          else
                            AppCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                children:
                                    List.generate(filtered.length, (index) {
                                  final client = filtered[index];
                                  return Column(
                                    children: [
                                      InkWell(
                                        onTap: () => context
                                            .push('/clients/${client.id}'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 12,
                                          ),
                                          child: Row(
                                            children: [
                                              AppAvatar(
                                                name: client.name,
                                                radius: 19,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      client.name,
                                                      style: theme
                                                          .textTheme.titleMedium,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                    if (client.businessName
                                                        .isNotEmpty) ...[
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        client.businessName,
                                                        style: theme
                                                            .textTheme.bodySmall,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                client.mobile,
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                              const SizedBox(width: 6),
                                              const Icon(
                                                LucideIcons.chevronRight,
                                                size: 16,
                                                color: AppColors.textMutedLight,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (index < filtered.length - 1)
                                        const Divider(height: 1, indent: 64),
                                    ],
                                  );
                                }),
                              ),
                            ),
                        ],
                      );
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = active
        ? (isDark ? AppColors.white : AppColors.charcoal)
        : (isDark ? AppColors.surfaceDark : AppColors.white);
    final fg = active
        ? (isDark ? AppColors.charcoal : AppColors.white)
        : (isDark ? AppColors.white : AppColors.charcoal);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            LucideIcons.chevronDown,
            size: 14,
            color: fg,
          ),
        ],
      ),
    );
  }
}
