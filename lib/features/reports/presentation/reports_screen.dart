import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/services/export_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/summary_card.dart';
import '../../../data/models/client.dart';
import '../../../data/models/company.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/followup.dart';
import '../../../data/models/meeting.dart';
import '../../../data/models/visit.dart';
import '../../../data/providers/app_providers.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  DateTimeRange _range = DateTimeRange(
    start: DateTimeUtils.dateOnly(
      DateTime.now().subtract(const Duration(days: 30)),
    ),
    end: DateTimeUtils.dateOnly(DateTime.now().add(const Duration(days: 30))),
  );
  String? _selectedEmployeeId;
  bool _exporting = false;

  bool _belongsToUser(String targetUid, String ownerId, String assigneeId) =>
      ownerId == targetUid || assigneeId == targetUid;

  List<EmployeeReportSummary> _buildEmployeeSummaries({
    required List<EmployeeRecord> employees,
    required List<Meeting> meetings,
    required List<Visit> visits,
    required List<Followup> followups,
  }) {
    final ids = <String>{
      for (final e in employees) e.userId,
      for (final v in visits)
        if (v.effectiveEmployeeId.isNotEmpty) v.effectiveEmployeeId,
    };

    final list = ids.map((empId) {
      final emp = employees.where((e) => e.userId == empId).firstOrNull;
      final empVisits =
          visits.where((v) => v.effectiveEmployeeId == empId).toList();
      final linkedIds =
          empVisits.map((v) => v.meetingId).where((id) => id.isNotEmpty).toSet();
      final legacyVisitMeetings = meetings
          .where(
            (m) =>
                m.meetingType.isVisit &&
                !linkedIds.contains(m.id) &&
                _belongsToUser(empId, m.userId, m.assignedToUserId),
          )
          .toList();
      final empFollowups = followups
          .where((f) => _belongsToUser(empId, f.userId, f.assignedToUserId))
          .toList();

      final totalVisits = empVisits.length + legacyVisitMeetings.length;
      final successfulVisits =
          empVisits.where(ExportService.isVisitSuccessful).length +
          legacyVisitMeetings.where((m) => m.status.isCompleted).length;
      final approvedVisits = empVisits
          .where((v) => v.verificationStatus == VisitVerificationStatus.approved)
          .length;
      final doneFollowups = empFollowups
          .where((f) => f.status == FollowupStatus.completed)
          .length;
      final fallbackName = empVisits
          .map((v) => v.employeeName)
          .firstWhere((n) => n.isNotEmpty, orElse: () => 'Staff');

      return EmployeeReportSummary(
        employeeId: empId,
        employeeName: emp?.name.isNotEmpty == true ? emp!.name : fallbackName,
        roleLabel: emp?.role.label ?? 'Employee',
        totalVisits: totalVisits,
        successfulVisits: successfulVisits,
        approvedVisits: approvedVisits,
        followups: empFollowups.length,
        completedFollowups: doneFollowups,
      );
    }).toList();

    list.sort((a, b) => b.totalVisits.compareTo(a.totalVisits));
    return list;
  }

  Future<void> _downloadPdf({
    required BuildContext context,
    required List<Meeting> meetings,
    required List<Visit> visits,
    required List<Followup> followups,
    required List<Client> clients,
    required String rangeLabel,
    required String companyName,
    required bool isAdminReport,
    List<EmployeeReportSummary> employeeSummaries = const [],
    String employeeName = '',
    String employeeRoleLabel = '',
  }) async {
    setState(() => _exporting = true);
    try {
      final res = await ExportService.exportReportPdf(
        meetings: meetings,
        visits: visits,
        followups: followups,
        clients: clients,
        dateRangeLabel: rangeLabel,
        companyName: companyName,
        isAdminReport: isAdminReport,
        employeeSummaries: employeeSummaries,
        employeeName: employeeName,
        employeeRoleLabel: employeeRoleLabel,
        reportTitle: employeeName.isNotEmpty
            ? 'Employee Visiting Report'
            : (isAdminReport
                  ? 'Company Visiting & Staff Report'
                  : 'My Visiting Report'),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('PDF ready: $res')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    final company = ref.watch(currentCompanyProvider).asData?.value;
    final permissions = ref.watch(permissionServiceProvider);
    final rawMeetings = ref.watch(meetingsProvider).asData?.value ?? const [];
    final rawVisits = ref.watch(visitsProvider).asData?.value ?? const [];
    final rawFollowups = ref.watch(followupsProvider).asData?.value ?? const [];
    final rawClients = ref.watch(clientsProvider).asData?.value ?? const [];
    final employees = ref.watch(employeesProvider).asData?.value ?? const [];
    final teams = ref.watch(teamsProvider).asData?.value ?? const [];
    final theme = Theme.of(context);

    final isAdminOrManager = user == null || user.role.isManagerOrAbove;
    final isCompanyAdmin = user == null || permissions.canViewAllCompanyData(user);
    final uid = user?.userId ?? '';
    final companyName = company?.name ?? user?.effectiveCompanyName ?? '';

    final visibleEmployees = isAdminOrManager
        ? employees
        : employees.where((e) => e.userId == uid).toList();

    // Base role-scoped collections: employees strictly see only their own data.
    final roleMeetings = isAdminOrManager
        ? rawMeetings
        : rawMeetings
              .where((m) => _belongsToUser(uid, m.userId, m.assignedToUserId))
              .toList();
    final roleVisits = isAdminOrManager
        ? rawVisits
        : rawVisits
              .where((v) => _belongsToUser(uid, v.effectiveEmployeeId, v.userId))
              .toList();
    final roleFollowups = isAdminOrManager
        ? rawFollowups
        : rawFollowups
              .where((f) => _belongsToUser(uid, f.userId, f.assignedToUserId))
              .toList();
    final roleClients = isAdminOrManager
        ? rawClients
        : rawClients
              .where((c) => _belongsToUser(uid, c.userId, c.assignedToUserId))
              .toList();

    bool inRange(DateTime dt) {
      final d = DateTimeUtils.dateOnly(dt);
      return !d.isBefore(_range.start) && !d.isAfter(_range.end);
    }

    final rangeMeetings = roleMeetings.where((m) => inRange(m.meetingDate)).toList();
    final rangeVisits = roleVisits.where((v) => inRange(v.checkInTime)).toList();
    final rangeFollowups =
        roleFollowups.where((f) => inRange(f.followupDate)).toList();

    final employeeSummaries = isAdminOrManager
        ? _buildEmployeeSummaries(
            employees: visibleEmployees,
            meetings: rangeMeetings,
            visits: rangeVisits,
            followups: rangeFollowups,
          )
        : const <EmployeeReportSummary>[];

    final activeFilterEmpId = isAdminOrManager ? _selectedEmployeeId : null;
    final selectedEmpSummary = activeFilterEmpId == null
        ? null
        : employeeSummaries
              .where((e) => e.employeeId == activeFilterEmpId)
              .firstOrNull;

    final meetings = activeFilterEmpId == null
        ? rangeMeetings
        : rangeMeetings
              .where(
                (m) => _belongsToUser(
                  activeFilterEmpId,
                  m.userId,
                  m.assignedToUserId,
                ),
              )
              .toList();
    final visits = activeFilterEmpId == null
        ? rangeVisits
        : rangeVisits
              .where(
                (v) => _belongsToUser(
                  activeFilterEmpId,
                  v.effectiveEmployeeId,
                  v.userId,
                ),
              )
              .toList()
      ..sort((a, b) => b.checkInTime.compareTo(a.checkInTime));
    final followups = activeFilterEmpId == null
        ? rangeFollowups
        : rangeFollowups
              .where(
                (f) => _belongsToUser(
                  activeFilterEmpId,
                  f.userId,
                  f.assignedToUserId,
                ),
              )
              .toList();

    final chartMeetings = activeFilterEmpId == null
        ? roleMeetings
        : roleMeetings
              .where(
                (m) => _belongsToUser(
                  activeFilterEmpId,
                  m.userId,
                  m.assignedToUserId,
                ),
              )
              .toList();

    final linkedVisitMeetingIds =
        visits.map((v) => v.meetingId).where((id) => id.isNotEmpty).toSet();
    final legacyVisitMeetings = meetings
        .where(
          (m) =>
              m.meetingType.isVisit && !linkedVisitMeetingIds.contains(m.id),
        )
        .toList();

    final totalVisits = visits.length + legacyVisitMeetings.length;
    final successfulVisits =
        visits.where(ExportService.isVisitSuccessful).length +
        legacyVisitMeetings.where((m) => m.status.isCompleted).length;
    final approvedVisits = visits
        .where((v) => v.verificationStatus == VisitVerificationStatus.approved)
        .length;
    final successRate = totalVisits == 0
        ? 0
        : ((successfulVisits / totalVisits) * 100).round();
    final totalFollowups = followups.length;
    final successfulFollowups =
        followups.where((f) => f.status == FollowupStatus.completed).length;
    final totalMeetings = meetings.where((m) => !m.meetingType.isVisit).length;

    final durations =
        visits.map((v) => v.durationSeconds).where((s) => s > 0).toList();
    final avgVisitMinutes = durations.isEmpty
        ? 0
        : (durations.reduce((a, b) => a + b) / durations.length / 60).round();

    final scopeLabel = !isAdminOrManager
        ? 'My Visiting Report'
        : (selectedEmpSummary != null
              ? 'Employee: ${selectedEmpSummary.employeeName}'
              : (isCompanyAdmin
                    ? 'Company Admin (${visibleEmployees.length} staff)'
                    : 'Team Scope (${visibleEmployees.length} staff)'));

    final clientCounts = <String, int>{};
    for (final v in visits) {
      final label = v.businessName.isNotEmpty
          ? '${v.clientName} · ${v.businessName}'
          : v.clientName;
      clientCounts[label] = (clientCounts[label] ?? 0) + 1;
    }
    for (final m in meetings.where((m) => !linkedVisitMeetingIds.contains(m.id))) {
      final label = m.businessName.isNotEmpty
          ? '${m.clientName} · ${m.businessName}'
          : m.clientName;
      clientCounts[label] = (clientCounts[label] ?? 0) + 1;
    }
    final topClients = clientCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final rangeLabel =
        '${DateTimeUtils.formatDate(_range.start, pattern: 'dd MMM')} – ${DateTimeUtils.formatDate(_range.end, pattern: 'dd MMM yyyy')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports & Analytics'),
        actions: [
          if (!isAdminOrManager)
            TextButton.icon(
              onPressed: _exporting
                  ? null
                  : () => _downloadPdf(
                        context: context,
                        meetings: meetings,
                        visits: visits,
                        followups: followups,
                        clients: roleClients,
                        rangeLabel: rangeLabel,
                        companyName: companyName,
                        isAdminReport: false,
                        employeeName: user.name,
                        employeeRoleLabel: user.role.label,
                      ),
              icon: const Icon(LucideIcons.fileDown, size: 17),
              label: Text(_exporting ? 'Exporting...' : 'PDF'),
            )
          else
            PopupMenuButton<String>(
              enabled: !_exporting,
              onSelected: (v) async {
                if (v == 'pdf') {
                  await _downloadPdf(
                    context: context,
                    meetings: meetings,
                    visits: visits,
                    followups: followups,
                    clients: roleClients,
                    rangeLabel: rangeLabel,
                    companyName: companyName,
                    isAdminReport: selectedEmpSummary == null,
                    employeeSummaries: selectedEmpSummary == null
                        ? employeeSummaries
                        : const [],
                    employeeName: selectedEmpSummary?.employeeName ?? '',
                    employeeRoleLabel: selectedEmpSummary?.roleLabel ?? '',
                  );
                } else {
                  setState(() => _exporting = true);
                  try {
                    final res = await ExportService.exportReportExcel(
                      meetings: meetings,
                      followups: followups,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Excel ready: $res')),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Export failed: $e')),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => _exporting = false);
                  }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'pdf',
                  child: Text(
                    selectedEmpSummary != null
                        ? 'Employee Report (PDF)'
                        : 'All-Employees Report (PDF)',
                  ),
                ),
                const PopupMenuItem(
                  value: 'excel',
                  child: Text('Export Excel (.xlsx)'),
                ),
              ],
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    const Icon(LucideIcons.download, size: 17),
                    const SizedBox(width: 6),
                    Text(_exporting ? 'Exporting...' : 'Export'),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                            initialDateRange: _range,
                          );
                          if (picked != null) setState(() => _range = picked);
                        },
                        icon: const Icon(LucideIcons.calendarRange, size: 16),
                        label: Text(rangeLabel),
                      ),
                      Chip(
                        avatar: const Icon(LucideIcons.shield, size: 14),
                        label: Text(scopeLabel),
                      ),
                    ],
                  ),
                  if (isAdminOrManager && employeeSummaries.length > 1) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All Employees'),
                            selected: _selectedEmployeeId == null,
                            onSelected: (_) =>
                                setState(() => _selectedEmployeeId = null),
                          ),
                          ...employeeSummaries.map(
                            (emp) => Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: ChoiceChip(
                                label: Text(emp.employeeName),
                                selected: _selectedEmployeeId == emp.employeeId,
                                onSelected: (_) => setState(() {
                                  _selectedEmployeeId =
                                      _selectedEmployeeId == emp.employeeId
                                          ? null
                                          : emp.employeeId;
                                }),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final cols = w >= 920 ? 4 : (w >= 580 ? 3 : 2);
                      const spacing = 10.0;
                      final cardWidth = (w - spacing * (cols - 1)) / cols;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: isAdminOrManager ? 'Total Visits' : 'My Visits',
                              count: totalVisits,
                              icon: LucideIcons.mapPin,
                              accentColor: AppColors.primary,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Successful Visits',
                              count: successfulVisits,
                              icon: LucideIcons.checkCheck,
                              accentColor: AppColors.success,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Approved Visits',
                              count: approvedVisits,
                              icon: LucideIcons.shieldCheck,
                              accentColor: AppColors.sageEmerald,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Success Rate %',
                              count: successRate,
                              icon: LucideIcons.trendingUp,
                              accentColor: AppColors.cobaltBlue,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Follow-ups',
                              count: totalFollowups,
                              icon: LucideIcons.repeat,
                              accentColor: AppColors.warning,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Done Follow-ups',
                              count: successfulFollowups,
                              icon: LucideIcons.checkCircle2,
                              accentColor: AppColors.success,
                            ),
                          ),
                          if (isAdminOrManager)
                            SizedBox(
                              width: cardWidth,
                              child: SummaryCard(
                                title: 'Meetings',
                                count: totalMeetings,
                                icon: LucideIcons.calendar,
                              ),
                            ),
                          SizedBox(
                            width: cardWidth,
                            child: SummaryCard(
                              title: 'Avg Visit (min)',
                              count: avgVisitMinutes,
                              icon: LucideIcons.timer,
                              accentColor: AppColors.cobaltBlue,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 820;
                      final weekly = _WeeklyChart(meetings: chartMeetings);
                      final monthly = _MonthlyChart(meetings: chartMeetings);
                      if (!isWide) {
                        return Column(
                          children: [
                            weekly,
                            const SizedBox(height: 12),
                            monthly,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: weekly),
                          const SizedBox(width: 12),
                          Expanded(child: monthly),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  if (isAdminOrManager && employeeSummaries.isNotEmpty) ...[
                    const AppSectionHeader(title: 'Employee-Wise Report'),
                    const SizedBox(height: 8),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: List.generate(employeeSummaries.length, (i) {
                          final emp = employeeSummaries[i];
                          final selected =
                              _selectedEmployeeId == emp.employeeId;
                          return Column(
                            children: [
                              InkWell(
                                onTap: () => setState(() {
                                  _selectedEmployeeId =
                                      selected ? null : emp.employeeId;
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              emp.employeeName,
                                              style: theme.textTheme.bodyLarge
                                                  ?.copyWith(
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${emp.roleLabel} · Visits: ${emp.totalVisits} · Success: ${emp.successfulVisits} (${emp.successRatePercent}%) · Approved: ${emp.approvedVisits} · Follow-ups: ${emp.followups}',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                color: selected
                                                    ? AppColors.primary
                                                    : null,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                              maxLines: 2,
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip:
                                            'Download ${emp.employeeName} PDF',
                                        onPressed: _exporting
                                            ? null
                                            : () {
                                                final empMeetings = rangeMeetings
                                                    .where(
                                                      (m) => _belongsToUser(
                                                        emp.employeeId,
                                                        m.userId,
                                                        m.assignedToUserId,
                                                      ),
                                                    )
                                                    .toList();
                                                final empVisits = rangeVisits
                                                    .where(
                                                      (v) => _belongsToUser(
                                                        emp.employeeId,
                                                        v.effectiveEmployeeId,
                                                        v.userId,
                                                      ),
                                                    )
                                                    .toList();
                                                final empFollowups =
                                                    rangeFollowups
                                                        .where(
                                                          (f) => _belongsToUser(
                                                            emp.employeeId,
                                                            f.userId,
                                                            f.assignedToUserId,
                                                          ),
                                                        )
                                                        .toList();
                                                _downloadPdf(
                                                  context: context,
                                                  meetings: empMeetings,
                                                  visits: empVisits,
                                                  followups: empFollowups,
                                                  clients: roleClients,
                                                  rangeLabel: rangeLabel,
                                                  companyName: companyName,
                                                  isAdminReport: false,
                                                  employeeName:
                                                      emp.employeeName,
                                                  employeeRoleLabel:
                                                      emp.roleLabel,
                                                );
                                              },
                                        icon: const Icon(
                                          LucideIcons.fileDown,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (i < employeeSummaries.length - 1)
                                const Divider(height: 1),
                            ],
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (isAdminOrManager && teams.isNotEmpty) ...[
                    const AppSectionHeader(title: 'Team Breakdown'),
                    const SizedBox(height: 8),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: List.generate(teams.length, (i) {
                          final t = teams[i];
                          final tVisits = visits
                              .where(
                                (v) =>
                                    v.teamId == t.id ||
                                    t.memberIds.contains(v.effectiveEmployeeId),
                              )
                              .length;
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        t.name,
                                        style: theme.textTheme.bodyLarge,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      '${t.memberIds.length} staff · $tVisits visits',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              if (i < teams.length - 1)
                                const Divider(height: 1),
                            ],
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  AppSectionHeader(
                    title: isAdminOrManager ? 'Recent Visits' : 'My Visit Log',
                  ),
                  const SizedBox(height: 8),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: visits.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              'No visits recorded in this date range.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          )
                        : Column(
                            children:
                                List.generate(visits.take(15).length, (i) {
                              final v = visits[i];
                              final shopLabel = v.businessName.isNotEmpty
                                  ? v.businessName
                                  : v.clientName;
                              final outcome =
                                  ExportService.formatVisitOutcome(v);
                              return Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                shopLabel,
                                                style:
                                                    theme.textTheme.bodyLarge,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${DateTimeUtils.formatDateTime(v.checkInTime)}${isAdminOrManager && v.employeeName.isNotEmpty ? ' · ${v.employeeName}' : ''}${v.notes.trim().isNotEmpty ? ' · ${v.notes.trim()}' : ''}',
                                                style:
                                                    theme.textTheme.bodySmall,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          outcome,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: ExportService.isVisitSuccessful(
                                                    v)
                                                ? AppColors.success
                                                : AppColors.warning,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (i < visits.take(15).length - 1)
                                    const Divider(height: 1),
                                ],
                              );
                            }),
                          ),
                  ),
                  const SizedBox(height: 18),
                  const AppSectionHeader(title: 'Client Breakdown'),
                  const SizedBox(height: 8),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: topClients.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              'No activity in this date range.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          )
                        : Column(
                            children:
                                List.generate(topClients.take(10).length, (i) {
                              final entry = topClients[i];
                              return Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            entry.key,
                                            style: theme.textTheme.bodyLarge,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Text(
                                          '${entry.value}',
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (i < topClients.take(10).length - 1)
                                    const Divider(height: 1),
                                ],
                              );
                            }),
                          ),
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

class _WeeklyChart extends StatelessWidget {
  const _WeeklyChart({required this.meetings});

  final List<Meeting> meetings;

  @override
  Widget build(BuildContext context) {
    final now = DateTimeUtils.dateOnly(DateTime.now());
    final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
    final counts = List.generate(7, (i) {
      final d = startOfWeek.add(Duration(days: i));
      return meetings
          .where((m) => DateTimeUtils.isSameDay(m.meetingDate, d))
          .length;
    });
    final maxY =
        (counts.fold<int>(0, (a, b) => a > b ? a : b) + 2).toDouble();
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Weekly Activity',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: BarChart(
              BarChartData(
                maxY: maxY < 4 ? 4 : maxY,
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(drawVerticalLine: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      interval: 1,
                      getTitlesWidget: (v, _) => Text(
                        '${v.toInt()}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, _) {
                        final idx = v.toInt();
                        if (idx < 0 || idx >= labels.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(labels[idx],
                              style: const TextStyle(fontSize: 11)),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: List.generate(
                  7,
                  (i) => BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: counts[i].toDouble(),
                        color: AppColors.charcoal,
                        width: 16,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyChart extends StatelessWidget {
  const _MonthlyChart({required this.meetings});

  final List<Meeting> meetings;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final months = List.generate(
      6,
      (i) => DateTime(now.year, now.month - (5 - i), 1),
    );
    final counts = months.map((m) {
      return meetings
          .where((item) =>
              item.meetingDate.year == m.year &&
              item.meetingDate.month == m.month)
          .length;
    }).toList();
    final maxY =
        (counts.fold<int>(0, (a, b) => a > b ? a : b) + 2).toDouble();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Monthly Activity',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: BarChart(
              BarChartData(
                maxY: maxY < 4 ? 4 : maxY,
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(drawVerticalLine: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      interval: 1,
                      getTitlesWidget: (v, _) => Text(
                        '${v.toInt()}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, _) {
                        final idx = v.toInt();
                        if (idx < 0 || idx >= months.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            DateFormat('MMM').format(months[idx]),
                            style: const TextStyle(fontSize: 11),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: List.generate(
                  months.length,
                  (i) => BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: counts[i].toDouble(),
                        color: AppColors.charcoal.withValues(alpha: 0.55),
                        width: 18,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
