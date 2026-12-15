import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_layout.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/assign_to_staff_field.dart';
import '../../../core/widgets/client_quick_picker.dart';
import '../../../data/models/client.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/meeting.dart';
import '../../../data/providers/app_providers.dart';

class MeetingFormScreen extends ConsumerStatefulWidget {
  const MeetingFormScreen({
    super.key,
    this.meetingId,
    this.duplicateId,
    this.initialType,
    this.initialDate,
    this.initialClientId,
  });

  final String? meetingId;
  final String? duplicateId;
  final EntryType? initialType;
  final DateTime? initialDate;
  final String? initialClientId;

  @override
  ConsumerState<MeetingFormScreen> createState() => _MeetingFormScreenState();
}

class _MeetingFormScreenState extends ConsumerState<MeetingFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  final _clientNameCtrl = TextEditingController();
  final _businessCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _selectedClientId = '';
  String _assignedToUserId = '';
  EntryType _entryType = EntryType.followup;
  DateTime _meetingDate = DateTimeUtils.dateOnly(DateTime.now());
  TimeOfDay _startTime = const TimeOfDay(hour: 11, minute: 0);
  MeetingStatus _status = MeetingStatus.scheduled;

  bool _reminderEnabled = true;
  ReminderOffsetOption _offsetOption = ReminderOffsetOption.min15;
  DateTime _reminderDate = DateTimeUtils.dateOnly(DateTime.now());
  TimeOfDay _reminderTime = const TimeOfDay(hour: 10, minute: 45);

  bool _hydrated = false;
  bool _isSaving = false;
  Meeting? _editingMeeting;
  Client? _duplicatePhoneMatch;

  static const _simpleOffsets = [
    ReminderOffsetOption.atTime,
    ReminderOffsetOption.min15,
    ReminderOffsetOption.hour1,
    ReminderOffsetOption.day1,
  ];

  @override
  void dispose() {
    _clientNameCtrl.dispose();
    _businessCtrl.dispose();
    _mobileCtrl.dispose();
    _purposeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _hydrateOnce() {
    if (_hydrated) return;
    _hydrated = true;

    _entryType = widget.initialType ?? EntryType.followup;
    if (widget.initialDate != null) {
      _meetingDate = DateTimeUtils.dateOnly(widget.initialDate!);
    }

    final meetings = ref.read(meetingsProvider).asData?.value ?? const [];
    final clients = ref.read(clientsProvider).asData?.value ?? const [];

    final sourceId = widget.meetingId ?? widget.duplicateId;
    if (sourceId != null) {
      final found = meetings.where((m) => m.id == sourceId).firstOrNull;
      if (found != null) {
        final isEdit = widget.meetingId != null;
        _editingMeeting = isEdit ? found : null;
        _selectedClientId = found.clientId;
        _assignedToUserId = isEdit ? found.assignedToUserId : '';
        _clientNameCtrl.text = found.clientName;
        _businessCtrl.text = found.businessName;
        _mobileCtrl.text = found.mobile;
        _entryType = found.meetingType;
        _meetingDate = isEdit
            ? DateTimeUtils.dateOnly(found.meetingDate)
            : DateTimeUtils.dateOnly(DateTime.now());
        _startTime = DateTimeUtils.parseTimeString(found.startTime);
        _purposeCtrl.text = found.purpose;
        _notesCtrl.text = found.meetingDescription;
        _status = isEdit ? found.status : MeetingStatus.scheduled;
        _reminderEnabled = found.reminderEnabled;

        if (found.reminders.isNotEmpty) {
          final primary = found.reminders.first;
          _reminderDate = DateTimeUtils.dateOnly(primary.reminderDateTime);
          _reminderTime = TimeOfDay.fromDateTime(primary.reminderDateTime);
          _offsetOption = primary.offsetOption;
        } else {
          _syncReminderFromOffset(_offsetOption);
        }
        return;
      }
    }

    if (widget.initialClientId != null && widget.initialClientId!.isNotEmpty) {
      final client =
          clients.where((c) => c.id == widget.initialClientId).firstOrNull;
      if (client != null) {
        _applyClient(client);
      }
    }

    _syncReminderFromOffset(_offsetOption);
  }

  void _applyClient(Client client) {
    setState(() {
      _selectedClientId = client.id;
      _clientNameCtrl.text = client.name;
      _businessCtrl.text = client.businessName;
      _mobileCtrl.text = client.mobile;
      _duplicatePhoneMatch = null;
    });
  }

  void _clearClientSelection() {
    setState(() {
      _selectedClientId = '';
      _clientNameCtrl.clear();
      _businessCtrl.clear();
      _mobileCtrl.clear();
      _duplicatePhoneMatch = null;
    });
  }

  void _syncReminderFromOffset(ReminderOffsetOption option) {
    setState(() {
      _offsetOption = option;
      if (option != ReminderOffsetOption.custom) {
        final start = DateTimeUtils.combineDateAndTime(_meetingDate, _startTime);
        final remAt = start.subtract(option.offset);
        _reminderDate = DateTimeUtils.dateOnly(remAt);
        _reminderTime = TimeOfDay.fromDateTime(remAt);
      }
    });
  }

  Future<void> _checkDuplicateMobile(String value) async {
    if (_selectedClientId.isNotEmpty) return;
    final match =
        await ref.read(smartMeetControllerProvider).findClientByMobile(value);
    if (mounted) {
      setState(() => _duplicatePhoneMatch = match);
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter Client / Shop Name.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isSaving = true);
    try {
      final now = DateTime.now();
      final primaryReminderAt =
          DateTimeUtils.combineDateAndTime(_reminderDate, _reminderTime);

      final reminders = _reminderEnabled
          ? <ReminderConfig>[
              ReminderConfig(
                id: _editingMeeting?.reminders.firstOrNull?.id ??
                    'rem_${_uuid.v4().substring(0, 8)}',
                notificationId:
                    _editingMeeting?.reminders.firstOrNull?.notificationId ??
                        (now.millisecondsSinceEpoch % 800000) + 1000,
                reminderDateTime: primaryReminderAt,
                offsetOption: _offsetOption,
                repeatFrequency: RepeatFrequency.never,
                channelType: NotificationChannelType.push,
              ),
            ]
          : <ReminderConfig>[];

      final meeting = Meeting(
        id: _editingMeeting?.id ?? 'mtg_${_uuid.v4().substring(0, 10)}',
        userId: _editingMeeting?.userId ?? '',
        assignedToUserId: _assignedToUserId,
        clientId: _selectedClientId,
        clientName: _clientNameCtrl.text.trim(),
        businessName: _businessCtrl.text.trim(),
        mobile: _mobileCtrl.text.trim(),
        email: _editingMeeting?.email ?? '',
        address: _editingMeeting?.address ?? '',
        city: _editingMeeting?.city ?? '',
        contactPerson: _editingMeeting?.contactPerson ?? '',
        meetingType: _entryType,
        meetingDate: _meetingDate,
        startTime: DateTimeUtils.formatTimeStorage(_startTime),
        endTime: _editingMeeting?.endTime ?? '',
        location: _editingMeeting?.location ?? '',
        purpose: _purposeCtrl.text.trim(),
        priority: _editingMeeting?.priority ?? MeetingPriority.medium,
        reminderEnabled: _reminderEnabled,
        reminders: reminders,
        meetingDescription: _notesCtrl.text.trim(),
        followupDescription: _editingMeeting?.followupDescription ?? '',
        nextFollowupRequired: _editingMeeting?.nextFollowupRequired ?? false,
        nextFollowupDate: _editingMeeting?.nextFollowupDate,
        nextFollowupTime: _editingMeeting?.nextFollowupTime ?? '',
        nextFollowupType: _editingMeeting?.nextFollowupType,
        status: _status,
        statusNote: _editingMeeting?.statusNote ?? '',
        attachments: _editingMeeting?.attachments ?? const [],
        sendCalendarInvitation: false,
        calendarEventUid: _editingMeeting?.calendarEventUid ?? '',
        calendarSequence: _editingMeeting?.calendarSequence ?? 0,
        invitationStatus:
            _editingMeeting?.invitationStatus ?? InvitationStatus.notSent,
        activeVisitId: _editingMeeting?.activeVisitId ?? '',
        completedAt: _editingMeeting?.completedAt,
        createdAt: _editingMeeting?.createdAt ?? now,
        updatedAt: now,
      );

      await ref.read(smartMeetControllerProvider).saveMeetingWithWorkflow(
            draft: meeting,
            isEdit: _editingMeeting != null,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _editingMeeting != null
                ? 'Follow-up updated'
                : 'Follow-up scheduled',
          ),
        ),
      );
      context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _hydrateOnce();
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final theme = Theme.of(context);
    final isEdit = widget.meetingId != null;

    return AppScaffold(
      maxWidth: AppLayout.formMaxWidth,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: _isSaving ? null : () => context.pop(),
        ),
        title: Text(
          isEdit
              ? 'Edit ${_entryType.label}'
              : (_entryType == EntryType.followup
                    ? 'New Follow-up'
                    : 'New ${_entryType.label}'),
        ),
      ),
      bottomBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: theme.brightness == Brightness.dark
                ? AppColors.surfaceDark
                : AppColors.surfaceLight,
            border: Border(
              top: BorderSide(
                color: theme.brightness == Brightness.dark
                    ? AppColors.borderDark
                    : AppColors.borderLight,
                width: 0.7,
              ),
            ),
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppLayout.formMaxWidth,
              ),
              child: AppButton(
                label: isEdit
                    ? 'Update'
                    : (_entryType == EntryType.followup
                          ? 'Save Follow-up'
                          : 'Save ${_entryType.label}'),
                icon: LucideIcons.check,
                loading: _isSaving,
                fullWidth: true,
                onPressed: _isSaving ? null : _save,
              ),
            ),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Client / Visitor
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.user, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '1. Client / Visitor',
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (clients.isNotEmpty) ...[
                    ClientQuickPicker(
                      clients: clients,
                      selectedClientId: _selectedClientId,
                      onSelected: _applyClient,
                      onCleared: _clearClientSelection,
                    ),
                    const SizedBox(height: 12),
                  ],
                  AppTextField(
                    controller: _clientNameCtrl,
                    label: 'Client / Visitor Name *',
                    hint: 'e.g. Ramesh Patel',
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        Validators.requiredField(v, 'Client Name'),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _businessCtrl,
                    label: 'Shop / Business Name (Optional)',
                    hint: 'e.g. Patel Electronics',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _mobileCtrl,
                    label: 'Mobile Number (Optional)',
                    hint: '+91 98250 11223',
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    onChanged: _checkDuplicateMobile,
                    validator: Validators.optionalMobileNumber,
                  ),
                  if (_duplicatePhoneMatch != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.warningSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Existing client: ${_duplicatePhoneMatch!.name}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                _applyClient(_duplicatePhoneMatch!),
                            child: const Text('Use'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 2. Schedule & Discussion
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: AppColors.accentBlueSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          LucideIcons.calendar,
                          size: 16,
                          color: AppColors.accentBlue,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '2. Schedule & Purpose',
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentBlueSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _entryType.label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.accentBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AssignToStaffField(
                    selectedUserId: _assignedToUserId,
                    enabled: !_isSaving,
                    onChanged: (emp) => setState(
                      () => _assignedToUserId = emp?.userId ?? '',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Entry Type', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      EntryType.followup,
                      EntryType.meeting,
                      EntryType.shopVisit,
                      EntryType.officeVisit,
                    ]
                        .map(
                          (t) => ChoiceChip(
                            label: Text(t.label),
                            selected: _entryType == t,
                            onSelected: (_) => setState(() => _entryType = t),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.brightness == Brightness.dark
                          ? AppColors.surfaceSubtleDark
                          : AppColors.surfaceSubtleLight,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.brightness == Brightness.dark
                            ? AppColors.borderDark
                            : AppColors.borderLight,
                        width: 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Schedule Date & Time',
                          style: theme.textTheme.labelMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            (label: 'Today', days: 0),
                            (label: 'Tomorrow', days: 1),
                            (label: '+3 Days', days: 3),
                          ].map((preset) {
                            final target = DateTime.now().add(
                              Duration(days: preset.days),
                            );
                            final selected =
                                _meetingDate.year == target.year &&
                                _meetingDate.month == target.month &&
                                _meetingDate.day == target.day;
                            return InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                setState(
                                  () => _meetingDate = DateTime(
                                    target.year,
                                    target.month,
                                    target.day,
                                  ),
                                );
                                if (_offsetOption !=
                                    ReminderOffsetOption.custom) {
                                  _syncReminderFromOffset(_offsetOption);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.accentBlue
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.accentBlue
                                        : (theme.brightness == Brightness.dark
                                              ? AppColors.borderDark
                                              : AppColors.borderLight),
                                  ),
                                ),
                                child: Text(
                                  preset.label,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: selected ? AppColors.white : null,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : null,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final datePicker = AppPickerTile(
                              label: 'Date',
                              value: DateTimeUtils.formatDate(
                                _meetingDate,
                                pattern: datePattern,
                              ),
                              icon: LucideIcons.calendar,
                              onTap: () async {
                                final d = await AppDatePicker.pick(
                                  context,
                                  initialDate: _meetingDate,
                                );
                                if (d != null) {
                                  setState(() => _meetingDate = d);
                                  if (_offsetOption !=
                                      ReminderOffsetOption.custom) {
                                    _syncReminderFromOffset(_offsetOption);
                                  }
                                }
                              },
                            );
                            final timePicker = AppPickerTile(
                              label: 'Time',
                              value: DateTimeUtils.formatTimeDisplay(
                                _startTime,
                                use24Hour: use24h,
                              ),
                              icon: LucideIcons.clock,
                              onTap: () async {
                                final t = await AppTimePicker.pick(
                                  context,
                                  initialTime: _startTime,
                                  use24Hour: use24h,
                                );
                                if (t != null) {
                                  setState(() => _startTime = t);
                                  if (_offsetOption !=
                                      ReminderOffsetOption.custom) {
                                    _syncReminderFromOffset(_offsetOption);
                                  }
                                }
                              },
                            );
                            if (constraints.maxWidth < 360) {
                              return Column(
                                children: [
                                  datePicker,
                                  const SizedBox(height: 10),
                                  timePicker,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: datePicker),
                                const SizedBox(width: 10),
                                Expanded(child: timePicker),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    controller: _purposeCtrl,
                    label: 'Purpose / Agenda',
                    hint: 'e.g. Confirm order, share final quote, payment check',
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _notesCtrl,
                    label: 'Notes (Optional)',
                    hint: 'Key points or items to carry...',
                    maxLines: 3,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 3. Reminder
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Remind me'),
                    subtitle: Text(
                      _reminderEnabled
                          ? '${DateTimeUtils.formatDate(_reminderDate, pattern: 'dd MMM')} · ${DateTimeUtils.formatTimeDisplay(_reminderTime, use24Hour: use24h)}'
                          : 'Off',
                      style: theme.textTheme.bodySmall,
                    ),
                    value: _reminderEnabled,
                    onChanged: (v) => setState(() => _reminderEnabled = v),
                  ),
                  if (_reminderEnabled) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _simpleOffsets
                          .map(
                            (opt) => ChoiceChip(
                              label: Text(opt.label),
                              selected: _offsetOption == opt,
                              onSelected: (_) => _syncReminderFromOffset(opt),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),

            if (isEdit) ...[
              const SizedBox(height: AppLayout.fieldGap),
              AppCard(
                child: AppDropdownField<MeetingStatus>(
                  value: _status,
                  label: 'Status',
                  items: MeetingStatus.values
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.label),
                          ))
                      .toList(),
                  onChanged: (s) {
                    if (s != null) setState(() => _status = s);
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
