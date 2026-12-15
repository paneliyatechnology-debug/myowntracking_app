import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/services/export_service.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

enum _VisitTimeFilter { all, today, week, month }

class VisitHistoryScreen extends ConsumerStatefulWidget {
  const VisitHistoryScreen({super.key});

  @override
  ConsumerState<VisitHistoryScreen> createState() => _VisitHistoryScreenState();
}

class _VisitHistoryScreenState extends ConsumerState<VisitHistoryScreen> {
  final _searchCtrl = TextEditingController();
  _VisitTimeFilter _timeFilter = _VisitTimeFilter.all;
  VisitStatus? _statusFilter;
  VisitVerificationStatus? _verificationFilter;
  String? _clientFilter;
  String? _employeeFilter;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _timeFilter != _VisitTimeFilter.all ||
      _statusFilter != null ||
      _verificationFilter != null ||
      _clientFilter != null ||
      _employeeFilter != null ||
      _searchCtrl.text.trim().isNotEmpty;

  void _clearAll() {
    setState(() {
      _searchCtrl.clear();
      _timeFilter = _VisitTimeFilter.all;
      _statusFilter = null;
      _verificationFilter = null;
      _clientFilter = null;
      _employeeFilter = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(currentUserStreamProvider).asData?.value;
    final canSeeStaffFilter =
        ref.watch(permissionServiceProvider).canAccessAdminDashboard(actor);
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final now = DateTime.now();
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = visits.where((v) {
      if (_statusFilter != null && v.visitStatus != _statusFilter) {
        return false;
      }
      if (_verificationFilter != null &&
          v.verificationStatus != _verificationFilter) {
        return false;
      }
      if (_clientFilter != null && v.clientId != _clientFilter) {
        return false;
      }
      if (_employeeFilter != null &&
          v.effectiveEmployeeId != _employeeFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final match = v.clientName.toLowerCase().contains(q) ||
            v.businessName.toLowerCase().contains(q) ||
            v.employeeName.toLowerCase().contains(q) ||
            v.reverseGeocodedAddress.toLowerCase().contains(q);
        if (!match) return false;
      }
      switch (_timeFilter) {
        case _VisitTimeFilter.today:
          return DateTimeUtils.isToday(v.checkInTime);
        case _VisitTimeFilter.week:
          final diff = now.difference(v.checkInTime).inDays;
          return diff <= 7;
        case _VisitTimeFilter.month:
          return v.checkInTime.year == now.year &&
              v.checkInTime.month == now.month;
        case _VisitTimeFilter.all:
          return true;
      }
    }).toList();

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Visit History'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.download, size: 19),
            onSelected: (value) async {
              if (value == 'pdf') {
                await ExportService.exportVisitVerificationReportPdf(
                  visits: filtered,
                  filterLabel: _timeFilter.name.toUpperCase(),
                );
              } else {
                await ExportService.exportVisitsCsv(visits: filtered);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'pdf',
                child: Text('Verification Report (PDF)'),
              ),
              PopupMenuItem(value: 'csv', child: Text('Export Visits (CSV)')),
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            controller: _searchCtrl,
            hint: 'Search client, business, employee...',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [
                  (_VisitTimeFilter.all, 'All'),
                  (_VisitTimeFilter.today, 'Today'),
                  (_VisitTimeFilter.week, 'This Week'),
                  (_VisitTimeFilter.month, 'This Month'),
                ]) ...[
                  ChoiceChip(
                    label: Text(item.$2),
                    selected: _timeFilter == item.$1,
                    onSelected: (_) => setState(() => _timeFilter = item.$1),
                  ),
                  const SizedBox(width: 8),
                ],
                ChoiceChip(
                  label: const Text('Checked In'),
                  selected: _statusFilter == VisitStatus.checkedIn,
                  onSelected: (v) => setState(
                    () => _statusFilter = v ? VisitStatus.checkedIn : null,
                  ),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Completed'),
                  selected: _statusFilter == VisitStatus.completed,
                  onSelected: (v) => setState(
                    () => _statusFilter = v ? VisitStatus.completed : null,
                  ),
                ),
                if (_hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _clearAll,
                    child: const Text('Clear All'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 460;
              return Flex(
                direction: stack ? Axis.vertical : Axis.horizontal,
                children: [
                  if (clients.isNotEmpty)
                    Flexible(
                      flex: stack ? 0 : 1,
                      child: DropdownButtonFormField<String?>(
                        initialValue: clients.any((c) => c.id == _clientFilter)
                            ? _clientFilter
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter by Client',
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'All Clients',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...clients.map(
                            (c) => DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _clientFilter = v),
                      ),
                    ),
                  if (clients.isNotEmpty)
                    SizedBox(width: stack ? 0 : 10, height: stack ? 8 : 0),
                  if (canSeeStaffFilter && employees.isNotEmpty) ...[
                    Flexible(
                      flex: stack ? 0 : 1,
                      child: DropdownButtonFormField<String?>(
                        initialValue:
                            employees.any((e) => e.userId == _employeeFilter)
                                ? _employeeFilter
                                : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter by Employee',
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'All Employees',
                              overflow: TextOverflow.ellipsis,
                            ),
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
                        onChanged: (v) => setState(() => _employeeFilter = v),
                      ),
                    ),
                    SizedBox(width: stack ? 0 : 10, height: stack ? 8 : 0),
                  ],
                  Flexible(
                    flex: stack ? 0 : 1,
                    child: DropdownButtonFormField<VisitVerificationStatus?>(
                      initialValue: _verificationFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Verification',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<VisitVerificationStatus?>(
                          value: null,
                          child: Text(
                            'All Verification',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...VisitVerificationStatus.values.map(
                          (vs) => DropdownMenuItem<VisitVerificationStatus?>(
                            value: vs,
                            child: Text(
                              vs.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _verificationFilter = v),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            AppEmptyState(
              icon: LucideIcons.mapPin,
              title: 'No Verified Visits Yet',
              subtitle:
                  'Tap Start Visit inside a scheduled client visit or meeting to check in with GPS and live selfie.',
              actionLabel: _hasActiveFilters ? 'Clear Filters' : 'Back to Schedule',
              onAction: _hasActiveFilters ? _clearAll : () => context.go('/'),
            )
          else
            ...filtered.map(
              (visit) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  onTap: () => context.push('/visits/${visit.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              visit.clientName,
                              style: Theme.of(context).textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppStatusBadge(
                            label: visit.visitStatus.label,
                            compact: true,
                          ),
                        ],
                      ),
                      if (visit.businessName.isNotEmpty ||
                          visit.employeeName.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (visit.businessName.isNotEmpty) visit.businessName,
                            if (visit.employeeName.isNotEmpty)
                              'By ${visit.employeeName}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodyMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        '${DateTimeUtils.formatDate(visit.checkInTime)} · In ${DateTimeUtils.formatDateTime(visit.checkInTime).split(',').last.trim()}${visit.checkOutTime != null ? ' · Out ${DateTimeUtils.formatDateTime(visit.checkOutTime!).split(',').last.trim()}' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(LucideIcons.shieldCheck, size: 13),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${visit.verificationStatus.label} · ±${visit.accuracyMeters.toStringAsFixed(0)}m · ${visit.formattedDuration}',
                              style: Theme.of(context).textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (filtered.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppButton(
              label: 'Export Verification Report',
              icon: LucideIcons.fileText,
              variant: AppButtonVariant.secondary,
              onPressed: () => ExportService.exportVisitVerificationReportPdf(
                visits: filtered,
                filterLabel: _timeFilter.name.toUpperCase(),
              ),
              fullWidth: true,
            ),
          ],
        ],
      ),
    );
  }
}
