import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/visit_verification_service.dart';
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
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/visit_selfie_capture.dart';
import '../../../data/models/client.dart';
import '../../../data/models/company.dart';
import '../../../data/providers/app_providers.dart';

class InstantVisitScreen extends ConsumerStatefulWidget {
  const InstantVisitScreen({super.key, this.initialClientId});

  final String? initialClientId;

  @override
  ConsumerState<InstantVisitScreen> createState() => _InstantVisitScreenState();
}

class _InstantVisitScreenState extends ConsumerState<InstantVisitScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shopNameCtrl = TextEditingController();
  final _personCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _discussionCtrl = TextEditingController();
  final _nextNoteCtrl = TextEditingController();

  String _selectedClientId = '';
  EmployeeRecord? _assignedTo;
  DateTime _scheduledDate = DateTimeUtils.dateOnly(DateTime.now());
  TimeOfDay _scheduledTime = const TimeOfDay(hour: 11, minute: 0);
  Client? _duplicatePhoneMatch;
  bool _hydrated = false;

  CapturedGpsData? _gps;
  bool _capturingGps = false;
  String? _gpsError;

  Uint8List? _compressedSelfie;
  DateTime? _selfieCapturedAt;
  bool _capturingSelfie = false;
  String? _selfieError;

  bool _scheduleNext = false;
  DateTime _nextDate =
      DateTimeUtils.dateOnly(DateTime.now().add(const Duration(days: 2)));
  TimeOfDay _nextTime = const TimeOfDay(hour: 11, minute: 0);

  bool _saving = false;
  double _uploadProgress = 0;
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    Future.microtask(_captureGps);
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    _shopNameCtrl.dispose();
    _personCtrl.dispose();
    _mobileCtrl.dispose();
    _discussionCtrl.dispose();
    _nextNoteCtrl.dispose();
    super.dispose();
  }

  void _hydrateInitialClient() {
    if (_hydrated) return;
    _hydrated = true;
    final initialId = widget.initialClientId;
    if (initialId == null || initialId.isEmpty) return;
    final clients = ref.read(clientsProvider).asData?.value ?? const [];
    final match = clients.where((c) => c.id == initialId).firstOrNull;
    if (match != null) {
      _applyClient(match);
    }
  }

  void _applyClient(Client client) {
    setState(() {
      _selectedClientId = client.id;
      _shopNameCtrl.text =
          client.businessName.isNotEmpty ? client.businessName : client.name;
      _personCtrl.text =
          client.contactPerson.isNotEmpty ? client.contactPerson : client.name;
      _mobileCtrl.text = client.mobile;
      _duplicatePhoneMatch = null;
    });
  }

  void _clearClientSelection() {
    setState(() {
      _selectedClientId = '';
      _shopNameCtrl.clear();
      _personCtrl.clear();
      _mobileCtrl.clear();
      _duplicatePhoneMatch = null;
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

  Future<void> _captureGps() async {
    setState(() {
      _capturingGps = true;
      _gpsError = null;
    });
    try {
      final service = ref.read(visitVerificationServiceProvider);
      final data = await service.captureForegroundLocation();
      if (!mounted) return;
      setState(() {
        _gps = data;
        _capturingGps = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gpsError = e.toString();
        _capturingGps = false;
      });
    }
  }

  Future<void> _captureSelfie() async {
    setState(() {
      _capturingSelfie = true;
      _selfieError = null;
    });
    try {
      final service = ref.read(visitVerificationServiceProvider);
      final raw = await captureVisitSelfie(context, service);
      if (raw == null || raw.isEmpty) {
        if (!mounted) return;
        setState(() {
          _capturingSelfie = false;
          _selfieError = 'Take a live front-camera selfie to log this visit.';
        });
        return;
      }
      final compressed = await service.compressSelfieBytes(raw);
      if (!mounted) return;
      setState(() {
        _compressedSelfie = compressed;
        _selfieCapturedAt = DateTime.now();
        _capturingSelfie = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _selfieError = e.toString();
        _capturingSelfie = false;
      });
    }
  }

  Future<void> _saveVisit(double acceptableMeters, String currentUserId) async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isAssigningToOther(currentUserId)
                ? 'Enter the Shop/Office Name and Visit Purpose/Discussion.'
                : 'Enter the Shop/Office Name and Visit Discussion.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final isAssigning = _isAssigningToOther(currentUserId);
    if (!isAssigning) {
      if (_gps == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Location is required. Tap Capture Location first.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      if (_compressedSelfie == null || _selfieCapturedAt == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Take a live visit selfie before saving.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
    }

    HapticFeedback.mediumImpact();
    setState(() {
      _saving = true;
      _uploadProgress = 0.05;
    });

    try {
      if (isAssigning && _assignedTo != null) {
        final scheduledDt = DateTimeUtils.combineDateAndTime(
          _scheduledDate,
          _scheduledTime,
        );
        await ref.read(smartMeetControllerProvider).assignVisitToStaff(
              selectedClientId: _selectedClientId,
              shopOrOfficeName: _shopNameCtrl.text,
              contactPersonName: _personCtrl.text,
              mobile: _mobileCtrl.text,
              notes: _discussionCtrl.text,
              scheduledDateTime: scheduledDt,
              assignee: _assignedTo!,
            );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Visit assigned to ${_assignedTo!.name} & notification sent'),
          ),
        );
        context.pop();
        return;
      }

      await ref.read(smartMeetControllerProvider).recordInstantVisit(
            selectedClientId: _selectedClientId,
            shopOrOfficeName: _shopNameCtrl.text,
            contactPersonName: _personCtrl.text,
            mobile: _mobileCtrl.text,
            discussion: _discussionCtrl.text,
            compressedSelfieBytes: _compressedSelfie!,
            selfieCapturedAt: _selfieCapturedAt!,
            gps: _gps!,
            acceptableAccuracyMeters: acceptableMeters,
            scheduleNextFollowup: _scheduleNext,
            nextFollowupDate: _scheduleNext ? _nextDate : null,
            nextFollowupTime:
                _scheduleNext ? DateTimeUtils.formatTimeStorage(_nextTime) : '',
            nextFollowupNote: _scheduleNext ? _nextNoteCtrl.text : '',
            onUploadProgress: (p) {
              if (mounted) setState(() => _uploadProgress = p);
            },
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _scheduleNext
                ? 'Visit saved & next follow-up scheduled'
                : 'Visit saved on time',
          ),
        ),
      );
      context.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save visit: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  bool _isAssigningToOther(String currentUserId) =>
      _assignedTo != null &&
      _assignedTo!.userId.isNotEmpty &&
      _assignedTo!.userId != currentUserId;

  @override
  Widget build(BuildContext context) {
    _hydrateInitialClient();
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final acceptableMeters = settings?.acceptableGpsAccuracyMeters ??
        AppConstants.defaultAcceptableGpsAccuracyMeters;
    final currentUid = ref.watch(currentUserIdProvider) ?? '';
    final isAssigning = _isAssigningToOther(currentUid);
    final theme = Theme.of(context);
    final gps = _gps;
    final accuracyPoor = gps != null && gps.accuracyMeters > acceptableMeters;

    return AppScaffold(
      maxWidth: AppLayout.formMaxWidth,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: _saving ? null : () => context.pop(),
        ),
        title: const Text('New Visit'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: AppStatusBadge(
                label:
                    'On-Time · ${DateTimeUtils.formatTimeDisplay(TimeOfDay.fromDateTime(_now), use24Hour: use24h)}',
                foreground: AppColors.accentTeal,
                background: AppColors.accentTealSoft,
                compact: true,
              ),
            ),
          ),
        ],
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
                label: isAssigning
                    ? 'Assign Visit'
                    : (_scheduleNext
                          ? 'Save Visit & Schedule Next'
                          : 'Save Visit'),
                icon: LucideIcons.check,
                loading: _saving,
                fullWidth: true,
                onPressed: _saving
                    ? null
                    : () => _saveVisit(acceptableMeters, currentUid),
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
            // 1. Shop / Office & Visitor
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.store, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '1. Shop / Office Details',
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
                    controller: _shopNameCtrl,
                    label: 'Shop / Office Name *',
                    hint: 'e.g. Patel Electronics or Sunrise Mart',
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        Validators.requiredField(v, 'Shop / Office Name'),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _personCtrl,
                    label: 'Person Met (Optional)',
                    hint: 'e.g. Ramesh Patel',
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
                  const SizedBox(height: 12),
                  AssignToStaffField(
                    selectedUserId: _assignedTo?.userId ?? '',
                    enabled: !_saving,
                    onChanged: (emp) => setState(() => _assignedTo = emp),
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

            // 2. Live Selfie & Auto GPS (or Scheduled Visit Details when assigning)
            if (isAssigning)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.calendarCheck, size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '2. Assigned Schedule (${_assignedTo!.name})',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_assignedTo!.name} will receive an instant notification and capture live GPS + selfie on arrival.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: AppPickerTile(
                            label: 'Visit Date',
                            value: DateTimeUtils.formatDate(
                              _scheduledDate,
                              pattern: datePattern,
                            ),
                            icon: LucideIcons.calendar,
                            onTap: () async {
                              final d = await AppDatePicker.pick(
                                context,
                                initialDate: _scheduledDate,
                              );
                              if (d != null) setState(() => _scheduledDate = d);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppPickerTile(
                            label: 'Scheduled Time',
                            value: DateTimeUtils.formatTimeDisplay(
                              _scheduledTime,
                              use24Hour: use24h,
                            ),
                            icon: LucideIcons.clock,
                            onTap: () async {
                              final t = await AppTimePicker.pick(
                                context,
                                initialTime: _scheduledTime,
                                use24Hour: use24h,
                              );
                              if (t != null) setState(() => _scheduledTime = t);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.camera, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '2. Live Selfie & Location',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      if (_compressedSelfie != null && gps != null)
                        const AppStatusBadge(label: 'Verified Ready', compact: true),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Current time and GPS are captured automatically on the spot.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),

                  // GPS strip
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.brightness == Brightness.dark
                          ? AppColors.surfaceSubtleDark
                          : AppColors.surfaceSubtleLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: _capturingGps
                        ? const Row(
                            children: [
                              SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              SizedBox(width: 10),
                              Text('Detecting current location...'),
                            ],
                          )
                        : _gpsError != null
                            ? Row(
                                children: [
                                  const Icon(LucideIcons.alertTriangle,
                                      size: 16, color: AppColors.danger),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _gpsError!,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _captureGps,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              )
                            : gps != null
                                ? Row(
                                    children: [
                                      Icon(
                                        LucideIcons.mapPin,
                                        size: 16,
                                        color: accuracyPoor
                                            ? AppColors.warning
                                            : AppColors.accentTeal,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          gps.address.isNotEmpty
                                              ? '${gps.address} (±${gps.accuracyMeters.toStringAsFixed(0)}m)'
                                              : '${gps.latitude.toStringAsFixed(5)}, ${gps.longitude.toStringAsFixed(5)} (±${gps.accuracyMeters.toStringAsFixed(0)}m)',
                                          style: theme.textTheme.bodySmall,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Refresh GPS',
                                        icon: const Icon(LucideIcons.refreshCw,
                                            size: 15),
                                        onPressed: _captureGps,
                                      ),
                                    ],
                                  )
                                : AppButton(
                                    label: 'Capture Location',
                                    icon: LucideIcons.mapPin,
                                    variant: AppButtonVariant.secondary,
                                    onPressed: _captureGps,
                                    fullWidth: true,
                                  ),
                  ),
                  const SizedBox(height: 12),

                  // Selfie capture
                  if (_compressedSelfie != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _compressedSelfie!,
                        height: 200,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_selfieCapturedAt != null)
                          Expanded(
                            child: Text(
                              'Captured ${DateTimeUtils.formatDateTime(_selfieCapturedAt!, datePattern: datePattern, use24Hour: use24h)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        AppButton(
                          label: 'Retake Selfie',
                          icon: LucideIcons.rotateCcw,
                          variant: AppButtonVariant.secondary,
                          onPressed: _capturingSelfie ? null : _captureSelfie,
                        ),
                      ],
                    ),
                  ] else ...[
                    if (_selfieError != null) ...[
                      Text(
                        _selfieError!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: AppColors.danger),
                      ),
                      const SizedBox(height: 8),
                    ],
                    AppButton(
                      label: _capturingSelfie
                          ? 'Opening Camera...'
                          : 'Take Live Selfie',
                      icon: LucideIcons.camera,
                      variant: AppButtonVariant.secondary,
                      loading: _capturingSelfie,
                      onPressed: _capturingSelfie ? null : _captureSelfie,
                      fullWidth: true,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 3. Visit Discussion
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.messageSquare, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '3. Visit Discussion',
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _discussionCtrl,
                    label: 'What was discussed? *',
                    hint: 'e.g. Catalog shown, rate shared, owner asked for quote...',
                    maxLines: 4,
                    validator: (v) =>
                        Validators.requiredField(v, 'Visit Discussion'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 4. Optional Re-meeting / Next Schedule
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Re-meeting / Schedule Next?'),
                    subtitle: Text(
                      'Turn on if you need a follow-up visit or call later',
                      style: theme.textTheme.bodySmall,
                    ),
                    value: _scheduleNext,
                    onChanged: (v) => setState(() => _scheduleNext = v),
                  ),
                  if (_scheduleNext) ...[
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final nextDateTile = AppPickerTile(
                          label: 'Next Date',
                          value: DateTimeUtils.formatDate(
                            _nextDate,
                            pattern: datePattern,
                          ),
                          icon: LucideIcons.calendar,
                          onTap: () async {
                            final d = await AppDatePicker.pick(
                              context,
                              initialDate: _nextDate,
                            );
                            if (d != null) setState(() => _nextDate = d);
                          },
                        );
                        final nextTimeTile = AppPickerTile(
                          label: 'Next Time',
                          value: DateTimeUtils.formatTimeDisplay(
                            _nextTime,
                            use24Hour: use24h,
                          ),
                          icon: LucideIcons.clock,
                          onTap: () async {
                            final t = await AppTimePicker.pick(
                              context,
                              initialTime: _nextTime,
                              use24Hour: use24h,
                            );
                            if (t != null) setState(() => _nextTime = t);
                          },
                        );
                        if (constraints.maxWidth < 360) {
                          return Column(
                            children: [
                              nextDateTile,
                              const SizedBox(height: 10),
                              nextTimeTile,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: nextDateTile),
                            const SizedBox(width: 10),
                            Expanded(child: nextTimeTile),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    AppTextField(
                      controller: _nextNoteCtrl,
                      label: 'Next Meeting Note (Optional)',
                      hint: 'e.g. Carry final price quote & sample',
                      maxLines: 2,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Reminder will be set automatically 15 min before.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),

            if (_saving) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saving visit (${(_uploadProgress * 100).round()}%)...',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: _uploadProgress > 0 ? _uploadProgress : null,
                      backgroundColor: AppColors.surfaceSubtleLight,
                      color: AppColors.accentTeal,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
