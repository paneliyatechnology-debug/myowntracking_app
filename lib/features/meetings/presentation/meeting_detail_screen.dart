import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/services/communication_service.dart';
import '../../../core/services/ics_generator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/utils/file_download_helper.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/calendar_invitation.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/meeting.dart';
import '../../../data/models/user_profile.dart';
import '../../../data/providers/app_providers.dart';

class MeetingDetailScreen extends ConsumerWidget {
  const MeetingDetailScreen({super.key, required this.meetingId});

  final String meetingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meetingsAsync = ref.watch(meetingsProvider);
    final meetings = meetingsAsync.asData?.value ?? const [];
    final meeting = meetings.where((m) => m.id == meetingId).firstOrNull;
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];
    final linkedVisit =
        visits.where((v) => v.meetingId == meetingId).firstOrNull;
    final invitations =
        ref.watch(calendarInvitationsProvider).asData?.value ?? const [];
    final linkedInv =
        invitations.where((i) => i.meetingId == meetingId).firstOrNull;
    final logsAsync = ref.watch(meetingLogsProvider(meetingId));
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final theme = Theme.of(context);

    if (meeting == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Meeting')),
        body: meetingsAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.calendarX, size: 36),
                    const SizedBox(height: 10),
                    const Text('Meeting not found.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => context.go('/'),
                      child: const Text('Go Home'),
                    ),
                  ],
                ),
              ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(meeting.meetingType.label),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Minimal Hero Card
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    meeting.clientName,
                                    style: theme.textTheme.headlineMedium,
                                  ),
                                  if (meeting.businessName.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      meeting.businessName,
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            AppStatusBadge.meetingStatus(meeting.status),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const Icon(LucideIcons.calendar,
                                size: 15, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              DateTimeUtils.formatDate(
                                meeting.meetingDate,
                                pattern: datePattern,
                              ),
                              style: theme.textTheme.bodyLarge,
                            ),
                            const SizedBox(width: 14),
                            const Icon(LucideIcons.clock,
                                size: 15, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              '${DateTimeUtils.formatTimeStringDisplay(meeting.startTime, use24Hour: use24h)}${meeting.endTime.isNotEmpty ? ' – ${DateTimeUtils.formatTimeStringDisplay(meeting.endTime, use24Hour: use24h)}' : ''}',
                              style: theme.textTheme.bodyLarge,
                            ),
                          ],
                        ),
                        if (meeting.purpose.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            meeting.purpose,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                        const Divider(height: 24),

                        // Simple Action Bar: Call | WhatsApp | Edit | More
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ActionButton(
                              icon: LucideIcons.phone,
                              label: 'Call',
                              onTap: () => CommunicationService.callClient(
                                  context, meeting.mobile),
                            ),
                            _ActionButton(
                              icon: LucideIcons.messageCircle,
                              label: 'WhatsApp',
                              onTap: () => CommunicationService.openWhatsApp(
                                context,
                                meeting.mobile,
                                message:
                                    'Hi ${meeting.clientName}, regarding our ${meeting.meetingType.label.toLowerCase()} on ${DateTimeUtils.formatDate(meeting.meetingDate)}.',
                              ),
                            ),
                            _ActionButton(
                              icon: LucideIcons.pencil,
                              label: 'Edit',
                              onTap: () => context
                                  .push('/meetings/${meeting.id}/edit'),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (v) async {
                                switch (v) {
                                  case 'reschedule':
                                    await showDialog<void>(
                                      context: context,
                                      builder: (_) => _RescheduleMeetingDialog(
                                          ref: ref, meeting: meeting),
                                    );
                                    break;
                                  case 'duplicate':
                                    context.push(
                                        '/meetings/new?duplicateId=${meeting.id}');
                                    break;
                                  case 'email':
                                    await CommunicationService.sendEmail(
                                      context,
                                      meeting.email,
                                      subject: meeting.purpose,
                                    );
                                    break;
                                  case 'copy':
                                    await CommunicationService.copyClientDetails(
                                      context,
                                      clientName: meeting.clientName,
                                      businessName: meeting.businessName,
                                      mobile: meeting.mobile,
                                      email: meeting.email,
                                      address: meeting.address,
                                      city: meeting.city,
                                    );
                                    break;
                                  case 'client':
                                    if (meeting.clientId.isNotEmpty) {
                                      context.push(
                                          '/clients/${meeting.clientId}');
                                    }
                                    break;
                                  case 'delete':
                                    final ok = await showConfirmDialog(
                                      context,
                                      title:
                                          'Delete ${meeting.meetingType.label}?',
                                      message:
                                          'Scheduled reminders for ${meeting.clientName} will be cancelled.',
                                      confirmLabel: 'Delete',
                                      isDestructive: true,
                                    );
                                    if (ok) {
                                      await ref
                                          .read(smartMeetControllerProvider)
                                          .deleteMeeting(meeting);
                                      if (context.mounted) context.pop();
                                    }
                                    break;
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'reschedule',
                                  child: Text('Reschedule'),
                                ),
                                const PopupMenuItem(
                                  value: 'duplicate',
                                  child: Text('Duplicate'),
                                ),
                                if (meeting.email.isNotEmpty)
                                  const PopupMenuItem(
                                    value: 'email',
                                    child: Text('Send Email'),
                                  ),
                                const PopupMenuItem(
                                  value: 'copy',
                                  child: Text('Copy Details'),
                                ),
                                if (meeting.clientId.isNotEmpty)
                                  const PopupMenuItem(
                                    value: 'client',
                                    child: Text('Open Client'),
                                  ),
                                const PopupMenuDivider(),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                              child: const _ActionButtonView(
                                icon: LucideIcons.moreHorizontal,
                                label: 'More',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Verified Visit Check-In / Status Action
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(LucideIcons.mapPin, size: 17),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                linkedVisit == null
                                    ? 'Visit Verification'
                                    : linkedVisit.visitStatus ==
                                            VisitStatus.checkedIn
                                        ? 'Visit Checked In'
                                        : 'Visit Verified & Completed',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (linkedVisit != null)
                              AppStatusBadge(
                                label: linkedVisit.verificationStatus.label,
                                compact: true,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          linkedVisit == null
                              ? 'Capture GPS location and a live selfie when you arrive at the client site.'
                              : 'Checked in ${DateTimeUtils.formatDateTime(linkedVisit.checkInTime)} · ±${linkedVisit.accuracyMeters.toStringAsFixed(0)}m',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        AppButton(
                          label: linkedVisit == null
                              ? 'Start Visit'
                              : linkedVisit.visitStatus == VisitStatus.checkedIn
                                  ? 'View Check-In / Check Out'
                                  : 'View Visit Evidence',
                          icon: linkedVisit == null
                              ? LucideIcons.camera
                              : LucideIcons.shieldCheck,
                          onPressed: () {
                            if (linkedVisit == null ||
                                linkedVisit.visitStatus ==
                                    VisitStatus.checkedIn) {
                              context.push('/visits/checkin/${meeting.id}');
                            } else {
                              context.push('/visits/${linkedVisit.id}');
                            }
                          },
                          fullWidth: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Calendar Invitation Section (only shown when relevant)
                  if (meeting.sendCalendarInvitation ||
                      linkedInv != null ||
                      meeting.email.isNotEmpty) ...[
                    _CalendarInvitationCard(
                      meeting: meeting,
                      invitation: linkedInv,
                      timezoneName: settings?.timezone ?? 'Asia/Kolkata',
                      onDownloadIcs: () => _downloadIcs(
                        context,
                        ref,
                        meeting,
                        settings?.timezone ?? 'Asia/Kolkata',
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Update Status
                  const AppSectionHeader(title: 'Update Status'),
                  const SizedBox(height: 8),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: MeetingStatus.values
                              .map(
                                (status) => ChoiceChip(
                                  label: Text(status.label),
                                  selected: meeting.status == status,
                                  onSelected: (_) => _changeStatus(
                                      context, ref, meeting, status),
                                ),
                              )
                              .toList(),
                        ),
                        if (meeting.statusNote.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Note: ${meeting.statusNote}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Notes & Next Follow-up
                  const AppSectionHeader(title: 'Notes'),
                  const SizedBox(height: 8),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Discussion', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(
                          meeting.meetingDescription.isNotEmpty
                              ? meeting.meetingDescription
                              : 'No discussion notes recorded.',
                          style: theme.textTheme.bodyLarge,
                        ),
                        const Divider(height: 22),
                        Text('Next Follow-up',
                            style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(
                          meeting.followupDescription.isNotEmpty
                              ? meeting.followupDescription
                              : 'No follow-up notes added.',
                          style: theme.textTheme.bodyLarge,
                        ),
                        if (meeting.nextFollowupRequired &&
                            meeting.nextFollowupDate != null) ...[
                          const SizedBox(height: 8),
                          AppStatusBadge(
                            label:
                                'Next: ${DateTimeUtils.formatDate(meeting.nextFollowupDate!, pattern: datePattern)} ${DateTimeUtils.formatTimeStringDisplay(meeting.nextFollowupTime, use24Hour: use24h)}',
                            foreground: AppColors.warning,
                            background: AppColors.warningSoft,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Reminders
                  const AppSectionHeader(title: 'Reminders'),
                  const SizedBox(height: 8),
                  AppCard(
                    child: !meeting.reminderEnabled || meeting.reminders.isEmpty
                        ? Text(
                            'No active reminders configured.',
                            style: theme.textTheme.bodyMedium,
                          )
                        : Column(
                            children: List.generate(meeting.reminders.length,
                                (idx) {
                              final r = meeting.reminders[idx];
                              return Column(
                                children: [
                                  Row(
                                    children: [
                                      const Icon(LucideIcons.bell,
                                          size: 16, color: AppColors.primary),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              DateTimeUtils.formatDateTime(
                                                r.effectiveTriggerTime,
                                                datePattern: datePattern,
                                                use24Hour: use24h,
                                              ),
                                              style:
                                                  theme.textTheme.titleMedium,
                                            ),
                                            Text(
                                              '${r.offsetOption.label} · ${r.repeatFrequency.label}',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        onSelected: (action) async {
                                          if (action.startsWith('snooze_')) {
                                            final mins = int.parse(
                                                action.split('_').last);
                                            await ref
                                                .read(reminderEngineProvider)
                                                .snoozeReminder(
                                                  meeting: meeting,
                                                  reminderId: r.id,
                                                  duration:
                                                      Duration(minutes: mins),
                                                );
                                          } else if (action == 'reschedule') {
                                            await _rescheduleSingleReminder(
                                                context, ref, meeting, r.id);
                                          }
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'snooze_5',
                                            child: Text('Snooze 5 min'),
                                          ),
                                          PopupMenuItem(
                                            value: 'snooze_15',
                                            child: Text('Snooze 15 min'),
                                          ),
                                          PopupMenuItem(
                                            value: 'snooze_60',
                                            child: Text('Snooze 1 hour'),
                                          ),
                                          PopupMenuItem(
                                            value: 'reschedule',
                                            child: Text('Reschedule'),
                                          ),
                                        ],
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                              LucideIcons.moreHorizontal,
                                              size: 17),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (idx < meeting.reminders.length - 1)
                                    const Divider(height: 18),
                                ],
                              );
                            }),
                          ),
                  ),
                  const SizedBox(height: 16),

                  // Status Timeline
                  const AppSectionHeader(title: 'Status Timeline'),
                  const SizedBox(height: 8),
                  AppCard(
                    child: logsAsync.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => Text('Unable to load timeline: $e'),
                      data: (logs) {
                        if (logs.isEmpty) {
                          return Text(
                            'No activity recorded yet.',
                            style: theme.textTheme.bodyMedium,
                          );
                        }
                        return Column(
                          children: List.generate(logs.length, (i) {
                            final log = logs[i];
                            final isLast = i == logs.length - 1;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Column(
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(top: 4),
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: AppColors.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    if (!isLast)
                                      Container(
                                        width: 1.2,
                                        height: 36,
                                        color: AppColors.borderLight,
                                      ),
                                  ],
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                        bottom: isLast ? 0 : 12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(log.actionTitle,
                                            style: theme.textTheme.titleMedium),
                                        if (log.note.isNotEmpty) ...[
                                          const SizedBox(height: 1),
                                          Text(log.note,
                                              style:
                                                  theme.textTheme.bodyMedium),
                                        ],
                                        const SizedBox(height: 2),
                                        Text(
                                          DateTimeUtils.formatDateTime(
                                            log.createdAt,
                                            datePattern: datePattern,
                                            use24Hour: use24h,
                                          ),
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Secondary Info inside Expandable Sections
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Theme(
                      data: theme.copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        title: Text(
                          'Attachments & Location Details',
                          style: theme.textTheme.titleMedium,
                        ),
                        subtitle: Text(
                          '${meeting.attachments.length} files · ${meeting.location.isNotEmpty ? meeting.location : 'No location'}',
                          style: theme.textTheme.bodySmall,
                        ),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        children: [
                          if (meeting.location.isNotEmpty ||
                              meeting.address.isNotEmpty ||
                              meeting.city.isNotEmpty) ...[
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                [
                                  meeting.location,
                                  meeting.address,
                                  meeting.city,
                                ].where((e) => e.isNotEmpty).join(' · '),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _pickPhotoAttachment(context, ref, meeting),
                                icon:
                                    const Icon(LucideIcons.imagePlus, size: 15),
                                label: const Text('Photo'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _pickFileAttachment(context, ref, meeting),
                                icon:
                                    const Icon(LucideIcons.paperclip, size: 15),
                                label: const Text('File / Audio'),
                              ),
                            ],
                          ),
                          if (meeting.attachments.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: meeting.attachments
                                    .map((a) => Chip(label: Text(a.name)))
                                    .toList(),
                              ),
                            ),
                          ],
                        ],
                      ),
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

  Future<void> _changeStatus(
    BuildContext context,
    WidgetRef ref,
    Meeting meeting,
    MeetingStatus newStatus,
  ) async {
    HapticFeedback.selectionClick();
    final note = await showStatusNoteDialog(
      context,
      statusLabel: newStatus.label,
    );
    if (note == null) return;

    await ref.read(smartMeetControllerProvider).updateMeetingStatus(
          meeting: meeting,
          newStatus: newStatus,
          note: note,
        );

    if (!context.mounted) return;
    if (newStatus == MeetingStatus.notAvailable ||
        newStatus == MeetingStatus.completed) {
      final createFollowup = await showConfirmDialog(
        context,
        title: newStatus == MeetingStatus.notAvailable
            ? 'Client Not Available'
            : 'Meeting Completed',
        message: 'Create a follow-up reminder for ${meeting.clientName}?',
        confirmLabel: 'Create Follow-up',
      );
      if (createFollowup && context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => _QuickFollowupDialog(ref: ref, meeting: meeting),
        );
      }
    }
  }

  Future<void> _rescheduleSingleReminder(
    BuildContext context,
    WidgetRef ref,
    Meeting meeting,
    String reminderId,
  ) async {
    final date = await AppDatePicker.pick(context, initialDate: DateTime.now());
    if (date == null || !context.mounted) return;
    final time = await AppTimePicker.pick(context, initialTime: TimeOfDay.now());
    if (time == null) return;
    await ref.read(reminderEngineProvider).rescheduleReminder(
          meeting: meeting,
          reminderId: reminderId,
          newDateTime: DateTimeUtils.combineDateAndTime(date, time),
        );
  }

  Future<void> _pickPhotoAttachment(
    BuildContext context,
    WidgetRef ref,
    Meeting meeting,
  ) async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      final bytes = await image.readAsBytes();
      final url = await ref.read(smartMeetRepositoryProvider).uploadAttachmentBytes(
            userId: meeting.userId,
            meetingId: meeting.id,
            fileName: image.name,
            bytes: bytes,
          );
      final updated = meeting.copyWith(
        attachments: [
          ...meeting.attachments,
          AttachmentItem(
            id: const Uuid().v4(),
            name: image.name,
            type: 'image',
            localPath: image.path,
            downloadUrl: url,
            sizeBytes: bytes.length,
            addedAt: DateTime.now(),
          ),
        ],
        updatedAt: DateTime.now(),
      );
      await ref.read(smartMeetRepositoryProvider).saveMeeting(updated);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach photo: $e')),
        );
      }
    }
  }

  Future<void> _pickFileAttachment(
    BuildContext context,
    WidgetRef ref,
    Meeting meeting,
  ) async {
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final ext = (file.extension ?? '').toLowerCase();
      final isAudio = ['mp3', 'wav', 'm4a', 'aac', 'ogg'].contains(ext);
      final bytes = await file.readAsBytes();
      final url = await ref.read(smartMeetRepositoryProvider).uploadAttachmentBytes(
            userId: meeting.userId,
            meetingId: meeting.id,
            fileName: file.name,
            bytes: bytes,
          );
      final updated = meeting.copyWith(
        attachments: [
          ...meeting.attachments,
          AttachmentItem(
            id: const Uuid().v4(),
            name: file.name,
            type: isAudio ? 'voice_note' : 'document',
            localPath: file.path,
            downloadUrl: url,
            sizeBytes: bytes.length,
            addedAt: DateTime.now(),
          ),
        ],
        updatedAt: DateTime.now(),
      );
      await ref.read(smartMeetRepositoryProvider).saveMeeting(updated);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach file: $e')),
        );
      }
    }
  }

  Future<void> _downloadIcs(
    BuildContext context,
    WidgetRef ref,
    Meeting meeting,
    String timezoneName,
  ) async {
    final now = DateTime.now();
    final organizer = ref.read(currentUserStreamProvider).asData?.value ??
        UserProfile(
          id: meeting.userId,
          userId: meeting.userId,
          name: 'SmartMeet Organizer',
          email: '',
          createdAt: now,
          updatedAt: now,
        );
    final ics = IcsGenerator.generateMeetingIcs(
      meeting: meeting,
      organizerName: organizer.name,
      organizerEmail: organizer.email,
      timezoneName: timezoneName,
      isCancelled: meeting.status == MeetingStatus.cancelled,
    );
    await FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(utf8.encode(ics)),
      filename: 'smartmeet_${meeting.id}.ics',
      mimeType: 'text/calendar',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Calendar .ics invite exported')),
      );
    }
  }
}

class _CalendarInvitationCard extends ConsumerStatefulWidget {
  const _CalendarInvitationCard({
    required this.meeting,
    required this.invitation,
    required this.timezoneName,
    required this.onDownloadIcs,
  });

  final Meeting meeting;
  final CalendarInvitation? invitation;
  final String timezoneName;
  final VoidCallback onDownloadIcs;

  @override
  ConsumerState<_CalendarInvitationCard> createState() =>
      _CalendarInvitationCardState();
}

class _CalendarInvitationCardState
    extends ConsumerState<_CalendarInvitationCard> {
  bool _sending = false;

  Future<void> _sendOrRetry() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final now = DateTime.now();
      final m = widget.meeting;
      final organizer = ref.read(currentUserStreamProvider).asData?.value ??
          UserProfile(
            id: m.userId,
            userId: m.userId,
            name: 'SmartMeet Organizer',
            email: '',
            createdAt: now,
            updatedAt: now,
          );
      final isUpdate = m.calendarEventUid.isNotEmpty &&
          (m.invitationStatus == InvitationStatus.sent ||
              m.invitationStatus == InvitationStatus.delivered ||
              m.invitationStatus == InvitationStatus.accepted);
      final res = await ref.read(calendarInvitationServiceProvider).sendOrUpdate(
            meeting: m.copyWith(sendCalendarInvitation: true),
            organizer: organizer,
            timezoneName: widget.timezoneName,
            isUpdate: isUpdate,
          );
      if (!mounted) return;
      final msg = res.invitation.status == InvitationStatus.sent
          ? 'Calendar invitation sent to ${m.email}'
          : (res.invitation.errorMessage ??
              'Invitation status: ${res.invitation.status.label}');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.meeting;
    final status =
        _sending ? InvitationStatus.sending : m.invitationStatus;
    final err = widget.invitation?.errorMessage;

    final (fg, bg) = switch (status) {
      InvitationStatus.sent ||
      InvitationStatus.delivered ||
      InvitationStatus.accepted =>
        (AppColors.sageEmerald, AppColors.sageEmeraldSoft),
      InvitationStatus.sending =>
        (AppColors.cobaltBlue, AppColors.cobaltBlueSoft),
      InvitationStatus.failed ||
      InvitationStatus.declined =>
        (AppColors.warmAmber, AppColors.warmAmberSoft),
      InvitationStatus.notSent =>
        (AppColors.mutedSlate, AppColors.lightGray),
    };

    final btnLabel = _sending
        ? 'Sending...'
        : status == InvitationStatus.failed
            ? 'Retry Invitation'
            : status == InvitationStatus.notSent
                ? 'Send Invitation'
                : 'Resend Update';

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.mail, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Calendar Invitation',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              AppStatusBadge(
                label: status.label,
                foreground: fg,
                background: bg,
                showDot: true,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            m.email.isNotEmpty
                ? 'Recipient: ${m.email} (Rev ${m.calendarSequence})'
                : 'Add a client email address by editing this meeting to send .ics calendar invitations.',
            style: theme.textTheme.bodySmall,
          ),
          if (status == InvitationStatus.failed &&
              err != null &&
              err.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              err,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.warmAmber,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (m.email.isNotEmpty) ...[
                Expanded(
                  child: AppButton(
                    label: btnLabel,
                    icon: status == InvitationStatus.failed
                        ? LucideIcons.refreshCw
                        : LucideIcons.send,
                    variant: status == InvitationStatus.failed
                        ? AppButtonVariant.danger
                        : AppButtonVariant.secondary,
                    loading: _sending,
                    onPressed: _sending ? null : _sendOrRetry,
                    fullWidth: true,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: AppButton(
                  label: 'Download .ics',
                  icon: LucideIcons.calendarPlus,
                  variant: AppButtonVariant.subtle,
                  onPressed: widget.onDownloadIcs,
                  fullWidth: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: _ActionButtonView(icon: icon, label: label),
      ),
    );
  }
}

class _ActionButtonView extends StatelessWidget {
  const _ActionButtonView({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? AppColors.white : AppColors.charcoal;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isDark ? AppColors.surfaceSubtleDark : AppColors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.8,
            ),
          ),
          child: Icon(icon, size: 17, color: fg),
        ),
        const SizedBox(height: 5),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _QuickFollowupDialog extends StatefulWidget {
  const _QuickFollowupDialog({required this.ref, required this.meeting});

  final WidgetRef ref;
  final Meeting meeting;

  @override
  State<_QuickFollowupDialog> createState() => _QuickFollowupDialogState();
}

class _QuickFollowupDialogState extends State<_QuickFollowupDialog> {
  late DateTime _date;
  TimeOfDay _time = const TimeOfDay(hour: 11, minute: 0);
  late final TextEditingController _descCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _date = DateTimeUtils.dateOnly(DateTime.now().add(const Duration(days: 1)));
    _descCtrl = TextEditingController(
      text: widget.meeting.status == MeetingStatus.notAvailable
          ? 'Client was not available. Follow up tomorrow.'
          : 'Follow-up after ${widget.meeting.purpose}',
    );
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Schedule Follow-up',
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  await widget.ref
                      .read(smartMeetControllerProvider)
                      .createFollowup(
                        meetingId: widget.meeting.id,
                        clientId: widget.meeting.clientId,
                        clientName: widget.meeting.clientName,
                        businessName: widget.meeting.businessName,
                        mobile: widget.meeting.mobile,
                        date: _date,
                        time: DateTimeUtils.formatTimeStorage(_time),
                        description: _descCtrl.text.trim(),
                        relatedTitle: widget.meeting.purpose,
                      );
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('Create Follow-up'),
        ),
      ],
      children: [
        AppPickerTile(
          label: 'Date',
          value: DateTimeUtils.formatDate(_date),
          icon: LucideIcons.calendar,
          onTap: () async {
            final d = await AppDatePicker.pick(context, initialDate: _date);
            if (d != null) setState(() => _date = d);
          },
        ),
        AppPickerTile(
          label: 'Time',
          value: DateTimeUtils.formatTimeDisplay(_time),
          icon: LucideIcons.clock,
          onTap: () async {
            final t = await AppTimePicker.pick(context, initialTime: _time);
            if (t != null) setState(() => _time = t);
          },
        ),
        AppTextField(
          controller: _descCtrl,
          label: 'Notes',
          maxLines: 3,
        ),
      ],
    );
  }
}

class _RescheduleMeetingDialog extends StatefulWidget {
  const _RescheduleMeetingDialog({required this.ref, required this.meeting});

  final WidgetRef ref;
  final Meeting meeting;

  @override
  State<_RescheduleMeetingDialog> createState() =>
      _RescheduleMeetingDialogState();
}

class _RescheduleMeetingDialogState extends State<_RescheduleMeetingDialog> {
  late DateTime _date;
  late TimeOfDay _time;
  final TextEditingController _reasonCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _date = DateTimeUtils.dateOnly(widget.meeting.meetingDate);
    _time = DateTimeUtils.parseTimeString(widget.meeting.startTime);
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Reschedule Meeting',
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  await widget.ref
                      .read(smartMeetControllerProvider)
                      .rescheduleMeeting(
                        meeting: widget.meeting,
                        newDate: _date,
                        newStartTime: DateTimeUtils.formatTimeStorage(_time),
                        reason: _reasonCtrl.text.trim(),
                      );
                  if (context.mounted) Navigator.pop(context);
                },
          child: const Text('Reschedule'),
        ),
      ],
      children: [
        AppPickerTile(
          label: 'New Date',
          value: DateTimeUtils.formatDate(_date),
          icon: LucideIcons.calendar,
          onTap: () async {
            final d = await AppDatePicker.pick(context, initialDate: _date);
            if (d != null) setState(() => _date = d);
          },
        ),
        AppPickerTile(
          label: 'New Time',
          value: DateTimeUtils.formatTimeDisplay(_time),
          icon: LucideIcons.clock,
          onTap: () async {
            final t = await AppTimePicker.pick(context, initialTime: _time);
            if (t != null) setState(() => _time = t);
          },
        ),
        AppTextField(
          controller: _reasonCtrl,
          label: 'Reason (Optional)',
        ),
      ],
    );
  }
}
