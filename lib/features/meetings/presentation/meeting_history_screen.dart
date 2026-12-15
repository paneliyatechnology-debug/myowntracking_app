import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/communication_service.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/meeting_card.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';

class MeetingHistoryScreen extends ConsumerStatefulWidget {
  const MeetingHistoryScreen({super.key});

  @override
  ConsumerState<MeetingHistoryScreen> createState() =>
      _MeetingHistoryScreenState();
}

class _MeetingHistoryScreenState extends ConsumerState<MeetingHistoryScreen> {
  final _searchCtrl = TextEditingController();
  DateTimeRange? _dateRange;
  String _selectedClientId = 'All';
  String _selectedEmployeeId = 'All';
  MeetingStatus? _statusFilter;
  EntryType? _typeFilter;
  int _visibleCount = AppConstants.historyPageSize;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _dateRange != null ||
      _selectedClientId != 'All' ||
      _selectedEmployeeId != 'All' ||
      _statusFilter != null ||
      _typeFilter != null ||
      _searchCtrl.text.trim().isNotEmpty;

  void _clearAllFilters() {
    setState(() {
      _searchCtrl.clear();
      _dateRange = null;
      _selectedClientId = 'All';
      _selectedEmployeeId = 'All';
      _statusFilter = null;
      _typeFilter = null;
      _visibleCount = AppConstants.historyPageSize;
    });
  }

  Future<void> _openFilterSheet() async {
    final clients = ref.read(clientsProvider).asData?.value ?? const [];
    final employees = ref.read(employeesProvider).asData?.value ?? const [];
    final actor = ref.read(currentUserStreamProvider).asData?.value;
    final showEmpFilter =
        ref.read(permissionServiceProvider).canAccessAdminDashboard(actor) &&
            employees.isNotEmpty;

    var clientId = _selectedClientId;
    var empId = _selectedEmployeeId;
    var status = _statusFilter;
    var type = _typeFilter;
    var range = _dateRange;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            18 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Filter History',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setSheetState(() {
                        clientId = 'All';
                        empId = 'All';
                        status = null;
                        type = null;
                        range = null;
                      }),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDateRangePicker(
                      context: ctx,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      initialDateRange: range,
                    );
                    if (picked != null) setSheetState(() => range = picked);
                  },
                  icon: const Icon(LucideIcons.calendarRange, size: 16),
                  label: Text(
                    range == null
                        ? 'Select Date Range'
                        : '${DateTimeUtils.formatDate(range!.start, pattern: 'dd MMM')} – ${DateTimeUtils.formatDate(range!.end, pattern: 'dd MMM yyyy')}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: clients.any((c) => c.id == clientId)
                      ? clientId
                      : 'All',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Client'),
                  items: [
                    const DropdownMenuItem(
                      value: 'All',
                      child: Text('All Clients', overflow: TextOverflow.ellipsis),
                    ),
                    ...clients.map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => clientId = v ?? 'All'),
                ),
                if (showEmpFilter) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: employees.any((e) => e.userId == empId)
                        ? empId
                        : 'All',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Employee'),
                    items: [
                      const DropdownMenuItem(
                        value: 'All',
                        child: Text(
                          'All Employees',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...employees.map(
                        (e) => DropdownMenuItem(
                          value: e.userId,
                          child: Text(e.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) => setSheetState(() => empId = v ?? 'All'),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<MeetingStatus?>(
                  initialValue: status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Any Status', overflow: TextOverflow.ellipsis),
                    ),
                    ...MeetingStatus.values.map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => status = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<EntryType?>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Entry Type'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Any Type', overflow: TextOverflow.ellipsis),
                    ),
                    ...EntryType.values.map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.label, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => type = v),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Apply Filters'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (applied == true && mounted) {
      setState(() {
        _selectedClientId = clientId;
        _selectedEmployeeId = empId;
        _statusFilter = status;
        _typeFilter = type;
        _dateRange = range;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meetings = ref.watch(meetingsProvider).asData?.value ?? const [];
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';

    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('History'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'All'),
              Tab(text: 'Visits'),
              Tab(text: 'Completed'),
              Tab(text: 'Cancelled'),
              Tab(text: 'Rescheduled'),
              Tab(text: 'Missed'),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppSearchField(
                            controller: _searchCtrl,
                            hint: 'Search meetings, clients, notes...',
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Filter Options',
                          onPressed: _openFilterSheet,
                          icon: const Icon(LucideIcons.slidersHorizontal, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            avatar: const Icon(LucideIcons.calendarRange, size: 14),
                            label: Text(
                              _dateRange == null
                                  ? 'Date Range'
                                  : '${DateTimeUtils.formatDate(_dateRange!.start, pattern: 'dd MMM')} - ${DateTimeUtils.formatDate(_dateRange!.end, pattern: 'dd MMM')}',
                            ),
                            onPressed: () async {
                              final picked = await showDateRangePicker(
                                context: context,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2035),
                                initialDateRange: _dateRange,
                              );
                              if (picked != null) {
                                setState(() => _dateRange = picked);
                              }
                            },
                          ),
                          if (_selectedClientId != 'All') ...[
                            const SizedBox(width: 6),
                            InputChip(
                              label: Text(
                                clients
                                        .where((c) => c.id == _selectedClientId)
                                        .firstOrNull
                                        ?.name ??
                                    'Client',
                              ),
                              onDeleted: () =>
                                  setState(() => _selectedClientId = 'All'),
                            ),
                          ],
                          if (_selectedEmployeeId != 'All') ...[
                            const SizedBox(width: 6),
                            InputChip(
                              label: Text(
                                employees
                                        .where((e) =>
                                            e.userId == _selectedEmployeeId)
                                        .firstOrNull
                                        ?.name ??
                                    'Employee',
                              ),
                              onDeleted: () =>
                                  setState(() => _selectedEmployeeId = 'All'),
                            ),
                          ],
                          if (_statusFilter != null) ...[
                            const SizedBox(width: 6),
                            InputChip(
                              label: Text(_statusFilter!.label),
                              onDeleted: () =>
                                  setState(() => _statusFilter = null),
                            ),
                          ],
                          if (_typeFilter != null) ...[
                            const SizedBox(width: 6),
                            InputChip(
                              label: Text(_typeFilter!.label),
                              onDeleted: () =>
                                  setState(() => _typeFilter = null),
                            ),
                          ],
                          if (_hasActiveFilters) ...[
                            const SizedBox(width: 6),
                            TextButton(
                              onPressed: _clearAllFilters,
                              child: const Text('Clear All'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: List.generate(6, (tabIndex) {
                    final q = _searchCtrl.text.trim().toLowerCase();
                    final filtered = meetings.where((m) {
                      if (tabIndex == 1 && !m.meetingType.isVisit) return false;
                      if (tabIndex == 2 && !m.status.isCompleted) return false;
                      if (tabIndex == 3 && !m.status.isCancelled) return false;
                      if (tabIndex == 4 &&
                          m.status != MeetingStatus.rescheduled) {
                        return false;
                      }
                      if (tabIndex == 5 &&
                          !(m.meetingType.isVisit &&
                              (m.status.isMissed || m.isOverdue))) {
                        return false;
                      }

                      if (_dateRange != null) {
                        final d = DateTimeUtils.dateOnly(m.meetingDate);
                        if (d.isBefore(
                                DateTimeUtils.dateOnly(_dateRange!.start)) ||
                            d.isAfter(
                                DateTimeUtils.dateOnly(_dateRange!.end))) {
                          return false;
                        }
                      }
                      if (_selectedClientId != 'All' &&
                          m.clientId != _selectedClientId) {
                        return false;
                      }
                      if (_selectedEmployeeId != 'All' &&
                          m.userId != _selectedEmployeeId &&
                          m.assignedToUserId != _selectedEmployeeId) {
                        return false;
                      }
                      if (_statusFilter != null && m.status != _statusFilter) {
                        return false;
                      }
                      if (_typeFilter != null && m.meetingType != _typeFilter) {
                        return false;
                      }

                      if (q.isEmpty) return true;
                      return m.clientName.toLowerCase().contains(q) ||
                          m.businessName.toLowerCase().contains(q) ||
                          m.purpose.toLowerCase().contains(q) ||
                          m.meetingDescription.toLowerCase().contains(q);
                    }).toList()
                      ..sort(
                          (a, b) => b.startDateTime.compareTo(a.startDateTime));

                    if (filtered.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: AppEmptyState(
                          icon: LucideIcons.history,
                          title: 'No matching entries',
                          subtitle: 'Try adjusting your search or filters.',
                          actionLabel: _hasActiveFilters ? 'Clear Filters' : null,
                          onAction: _hasActiveFilters ? _clearAllFilters : null,
                        ),
                      );
                    }

                    final pageItems = filtered.take(_visibleCount).toList();
                    final hasMore = filtered.length > pageItems.length;

                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                      itemCount: pageItems.length + (hasMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == pageItems.length) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: OutlinedButton(
                                onPressed: () => setState(() {
                                  _visibleCount += AppConstants.historyPageSize;
                                }),
                                child: Text(
                                  'Load More (${filtered.length - pageItems.length})',
                                ),
                              ),
                            ),
                          );
                        }
                        final m = pageItems[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MeetingCard(
                            meeting: m,
                            use24Hour: use24h,
                            datePattern: datePattern,
                            showDate: true,
                            onTap: () => context.push('/meetings/${m.id}'),
                            onCallTap: () => CommunicationService.callClient(
                              context,
                              m.mobile,
                            ),
                          ),
                        );
                      },
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
