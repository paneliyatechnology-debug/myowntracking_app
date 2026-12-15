import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/services/communication_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/meeting_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/providers/app_providers.dart';
import 'client_form_dialog.dart';

class ClientDetailScreen extends ConsumerStatefulWidget {
  const ClientDetailScreen({super.key, required this.clientId});

  final String clientId;

  @override
  ConsumerState<ClientDetailScreen> createState() => _ClientDetailScreenState();
}

class _ClientDetailScreenState extends ConsumerState<ClientDetailScreen> {
  int _tab = 0; // 0: History, 1: Follow-ups, 2: Contact Details

  @override
  Widget build(BuildContext context) {
    final clients = ref.watch(clientsProvider).asData?.value ?? const [];
    final client = clients.where((c) => c.id == widget.clientId).firstOrNull;
    final meetings = (ref.watch(meetingsProvider).asData?.value ?? const [])
        .where((m) => m.clientId == widget.clientId)
        .toList()
      ..sort((a, b) => b.startDateTime.compareTo(a.startDateTime));
    final followups = (ref.watch(followupsProvider).asData?.value ?? const [])
        .where((f) => f.clientId == widget.clientId)
        .toList();
    final visits = (ref.watch(visitsProvider).asData?.value ?? const [])
        .where((v) => v.clientId == widget.clientId)
        .toList();
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final use24h = settings?.use24HourTime ?? false;
    final datePattern = settings?.dateFormat ?? 'dd MMM yyyy';
    final theme = Theme.of(context);

    if (client == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Client')),
        body: const Center(child: Text('Client not found.')),
      );
    }

    final visitsCount = meetings.where((m) => m.meetingType.isVisit).length;
    final meetingsCount = meetings.where((m) => !m.meetingType.isVisit).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Client'),
        actions: [
          IconButton(
            tooltip: 'Edit Client',
            icon: const Icon(LucideIcons.pencil, size: 18),
            onPressed: () =>
                showClientFormDialog(context, ref, existing: client),
          ),
          IconButton(
            tooltip: 'Delete Client',
            icon: const Icon(LucideIcons.trash2,
                size: 18, color: AppColors.danger),
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: 'Delete ${client.name}?',
                message: 'Are you sure you want to delete this client?',
                confirmLabel: 'Delete',
                isDestructive: true,
              );
              if (ok) {
                await ref
                    .read(smartMeetRepositoryProvider)
                    .deleteClient(client.userId, client.id);
                if (context.mounted) context.pop();
              }
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Contact Header Card
                  AppCard(
                    child: Column(
                      children: [
                        AppAvatar(name: client.name, radius: 28, isPrimary: true),
                        const SizedBox(height: 10),
                        Text(
                          client.name,
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        if (client.businessName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            client.businessName,
                            style: theme.textTheme.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          client.mobile,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (client.mobile.isNotEmpty) ...[
                              AppIconButton(
                                icon: LucideIcons.phone,
                                tooltip: 'Call',
                                onPressed: () =>
                                    CommunicationService.callClient(
                                        context, client.mobile),
                              ),
                              AppIconButton(
                                icon: LucideIcons.messageCircle,
                                tooltip: 'WhatsApp',
                                onPressed: () =>
                                    CommunicationService.openWhatsApp(
                                        context, client.mobile),
                              ),
                            ],
                            if (client.email.isNotEmpty)
                              AppIconButton(
                                icon: LucideIcons.mail,
                                tooltip: 'Email',
                                onPressed: () => CommunicationService.sendEmail(
                                    context, client.email),
                              ),
                            AppButton(
                              label: 'New Visit',
                              icon: LucideIcons.mapPin,
                              onPressed: () => context.push(
                                '/visits/new?clientId=${client.id}',
                              ),
                            ),
                            AppButton(
                              label: 'Follow-up',
                              icon: LucideIcons.repeat,
                              variant: AppButtonVariant.secondary,
                              onPressed: () => context.push(
                                '/meetings/new?type=${EntryType.followup.key}&clientId=${client.id}',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Segmented Tabs
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 0,
                        label: Text('Meetings (${meetings.length})'),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text('Visits (${visits.length})'),
                      ),
                      ButtonSegment(
                        value: 2,
                        label: Text('Follow-ups (${followups.length})'),
                      ),
                      const ButtonSegment(
                        value: 3,
                        label: Text('Details'),
                      ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (set) =>
                        setState(() => _tab = set.first),
                  ),
                  const SizedBox(height: 14),

                  if (_tab == 0)
                    meetings.isEmpty
                        ? AppEmptyState(
                            icon: LucideIcons.calendar,
                            title: 'No meetings yet',
                            subtitle:
                                'Schedule your first meeting with ${client.name}.',
                            actionLabel: 'Schedule Follow-up',
                            onAction: () => context.push(
                              '/meetings/new?type=${EntryType.followup.key}&clientId=${client.id}',
                            ),
                          )
                        : Column(
                            children: meetings
                                .map(
                                  (m) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: MeetingCard(
                                      meeting: m,
                                      use24Hour: use24h,
                                      datePattern: datePattern,
                                      showDate: true,
                                      onTap: () =>
                                          context.push('/meetings/${m.id}'),
                                      onCallTap: () =>
                                          CommunicationService.callClient(
                                              context, m.mobile),
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                  else if (_tab == 1)
                    visits.isEmpty
                        ? const AppEmptyState(
                            icon: LucideIcons.mapPin,
                            title: 'No verified visits yet',
                            subtitle:
                                'Start Visit check-ins with GPS and selfie appear here.',
                          )
                        : Column(
                            children: visits
                                .map(
                                  (v) => AppCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    onTap: () => context.push('/visits/${v.id}'),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                DateTimeUtils.formatDateTime(
                                                    v.checkInTime),
                                                style:
                                                    theme.textTheme.titleMedium,
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                v.reverseGeocodedAddress
                                                        .isNotEmpty
                                                    ? v.reverseGeocodedAddress
                                                    : '${v.latitude.toStringAsFixed(4)}, ${v.longitude.toStringAsFixed(4)} (±${v.accuracyMeters.toStringAsFixed(0)}m)',
                                                style:
                                                    theme.textTheme.bodySmall,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                        AppStatusBadge(
                                          label: v.visitStatus.label,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                  else if (_tab == 2)
                    followups.isEmpty
                        ? const AppEmptyState(
                            icon: LucideIcons.repeat,
                            title: 'No follow-ups',
                            subtitle:
                                'Upcoming and completed follow-ups appear here.',
                          )
                        : Column(
                            children: followups
                                .map(
                                  (f) => AppCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    onTap: f.meetingId.isNotEmpty
                                        ? () => context
                                            .push('/meetings/${f.meetingId}')
                                        : null,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                f.description.isNotEmpty
                                                    ? f.description
                                                    : f.followupType.label,
                                                style:
                                                    theme.textTheme.titleMedium,
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                '${DateTimeUtils.formatDate(f.followupDate, pattern: datePattern)} · ${DateTimeUtils.formatTimeStringDisplay(f.followupTime, use24Hour: use24h)}',
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        AppStatusBadge.followupStatus(
                                          f.status,
                                          isOverdue: f.isOverdue,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                  else
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _DetailRow('Mobile', client.mobile),
                          if (client.email.isNotEmpty) ...[
                            const Divider(height: 1),
                            _DetailRow('Email', client.email),
                          ],
                          if (client.address.isNotEmpty ||
                              client.city.isNotEmpty) ...[
                            const Divider(height: 1),
                            _DetailRow(
                              'Address',
                              [client.address, client.city]
                                  .where((e) => e.isNotEmpty)
                                  .join(', '),
                            ),
                          ],
                          if (client.contactPerson.isNotEmpty) ...[
                            const Divider(height: 1),
                            _DetailRow('Contact Person', client.contactPerson),
                          ],
                          const Divider(height: 1),
                          _DetailRow('Meetings / Visits',
                              '$meetingsCount meetings · $visitsCount visits'),
                          if (client.notes.isNotEmpty) ...[
                            const Divider(height: 1),
                            _DetailRow('Notes', client.notes),
                          ],
                        ],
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

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: Text(value, style: theme.textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}
