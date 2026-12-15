import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/export_service.dart';
import '../../../core/services/firebase_bootstrap.dart';
import '../../../core/services/web_notification_bridge.dart';
import '../../../core/theme/app_layout.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../data/models/app_settings.dart';
import '../../../data/models/client.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/followup.dart';
import '../../../data/models/meeting.dart';
import '../../../data/providers/app_providers.dart';
import '../../../data/repositories/rest_auth_repository.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(appSettingsProvider);
    final isDarkMode = ref.watch(darkModeProvider);
    final uid = ref.read(currentUserIdProvider) ?? '';
    final now = DateTime.now();
    final settings =
        settingsAsync.asData?.value ??
        AppSettings(id: uid, userId: uid, createdAt: now, updatedAt: now);
    final theme = Theme.of(context);

    Future<void> save(AppSettings updated) async {
      await ref.read(smartMeetRepositoryProvider).saveSettings(updated);
      ref.read(notificationServiceProvider).setTimezone(updated.timezone);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppLayout.formMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _GroupLabel('APPEARANCE & TIME', theme),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        SwitchListTile(
                          secondary: const Icon(LucideIcons.moon, size: 18),
                          title: const Text('Dark Mode'),
                          value: isDarkMode,
                          onChanged: (v) {
                            ref.read(darkModeProvider.notifier).setDarkMode(v);
                            unawaited(save(settings.copyWith(darkMode: v)));
                          },
                        ),
                        const Divider(height: 1, indent: 52),
                        SwitchListTile(
                          secondary: const Icon(LucideIcons.clock, size: 18),
                          title: const Text('24-Hour Time'),
                          value: settings.use24HourTime,
                          onChanged: (v) =>
                              save(settings.copyWith(use24HourTime: v)),
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(LucideIcons.calendar, size: 18),
                          title: const Text('Date Format'),
                          trailing: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: DropdownButton<String>(
                              value: settings.dateFormat,
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              items: const [
                                DropdownMenuItem(
                                  value: 'dd MMM yyyy',
                                  child: Text(
                                    '10 Dec 2026',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'MM/dd/yyyy',
                                  child: Text(
                                    '12/10/2026',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'yyyy-MM-dd',
                                  child: Text(
                                    '2026-12-10',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  save(settings.copyWith(dateFormat: v));
                                }
                              },
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(LucideIcons.globe, size: 18),
                          title: const Text('Timezone'),
                          trailing: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: DropdownButton<String>(
                              value:
                                  AppConstants.commonTimezones.contains(
                                    settings.timezone,
                                  )
                                  ? settings.timezone
                                  : AppConstants.commonTimezones.first,
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              items: AppConstants.commonTimezones
                                  .map(
                                    (tz) => DropdownMenuItem(
                                      value: tz,
                                      child: Text(
                                        tz,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  save(settings.copyWith(timezone: v));
                                }
                              },
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(LucideIcons.mapPin, size: 18),
                          title: const Text('Visit GPS Threshold'),
                          trailing: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: DropdownButton<double>(
                              value:
                                  [25.0, 50.0, 100.0, 150.0].contains(
                                    settings.acceptableGpsAccuracyMeters,
                                  )
                                  ? settings.acceptableGpsAccuracyMeters
                                  : 50.0,
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              items: const [
                                DropdownMenuItem(
                                  value: 25.0,
                                  child: Text('25 m'),
                                ),
                                DropdownMenuItem(
                                  value: 50.0,
                                  child: Text('50 m'),
                                ),
                                DropdownMenuItem(
                                  value: 100.0,
                                  child: Text('100 m'),
                                ),
                                DropdownMenuItem(
                                  value: 150.0,
                                  child: Text('150 m'),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  save(
                                    settings.copyWith(
                                      acceptableGpsAccuracyMeters: v,
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _GroupLabel('NOTIFICATIONS', theme),
                  _NotificationsSettingsCard(uid: uid),
                  const SizedBox(height: 20),
                  _GroupLabel('BACKUP & DATA', theme),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(LucideIcons.download, size: 18),
                          title: const Text('Backup JSON'),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                          ),
                          onTap: () async {
                            final clients =
                                ref.read(clientsProvider).asData?.value ??
                                const [];
                            final meetings =
                                ref.read(meetingsProvider).asData?.value ??
                                const [];
                            final followups =
                                ref.read(followupsProvider).asData?.value ??
                                const [];
                            final out = await ExportService.exportJsonBackup(
                              clients: clients,
                              meetings: meetings,
                              followups: followups,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Saved: $out')),
                              );
                            }
                          },
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(LucideIcons.upload, size: 18),
                          title: const Text('Restore JSON'),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                          ),
                          onTap: () => _restoreJsonBackup(context, ref),
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(
                            LucideIcons.fileSpreadsheet,
                            size: 18,
                          ),
                          title: const Text('Export CSV'),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                          ),
                          onTap: () async {
                            final clients =
                                ref.read(clientsProvider).asData?.value ??
                                const [];
                            final meetings =
                                ref.read(meetingsProvider).asData?.value ??
                                const [];
                            final out =
                                await ExportService.exportClientsAndMeetingsCsv(
                                  clients: clients,
                                  meetings: meetings,
                                );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('CSV exported: $out')),
                              );
                            }
                          },
                        ),
                        const Divider(height: 1, indent: 52),
                        ListTile(
                          leading: const Icon(LucideIcons.fileInput, size: 18),
                          title: const Text('Import CSV'),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 16,
                          ),
                          onTap: () => _importCsv(context, ref),
                        ),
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

  Future<void> _restoreJsonBackup(BuildContext context, WidgetRef ref) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final clients = ((decoded['clients'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Client.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      final meetings = ((decoded['meetings'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Meeting.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      final followups = ((decoded['followups'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Followup.fromMap(Map<String, dynamic>.from(e)))
          .toList();

      final uid = ref.read(currentUserIdProvider) ?? '';
      await ref
          .read(smartMeetRepositoryProvider)
          .restoreBackup(
            userId: uid,
            clients: clients,
            meetings: meetings,
            followups: followups,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restored ${clients.length} clients, ${meetings.length} meetings.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Restore failed: $e')));
      }
    }
  }

  Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final rows = ExportService.parseCsv(utf8.decode(bytes));
      if (rows.length <= 1) return;

      final uid = ref.read(currentUserIdProvider) ?? '';
      final repo = ref.read(smartMeetRepositoryProvider);
      final now = DateTime.now();
      var imported = 0;

      for (final row in rows.skip(1)) {
        if (row.length < 4) continue;
        final kind = row[0].toString().toUpperCase();
        if (kind == 'CLIENT') {
          await repo.saveClient(
            Client(
              id: 'cli_${const Uuid().v4().substring(0, 10)}',
              userId: uid,
              name: row[1].toString(),
              businessName: row[2].toString(),
              mobile: row[3].toString(),
              email: row.length > 4 ? row[4].toString() : '',
              city: row.length > 5 ? row[5].toString() : '',
              createdAt: now,
              updatedAt: now,
            ),
          );
          imported++;
        } else if (kind == 'MEETING') {
          await repo.saveMeeting(
            Meeting(
              id: 'mtg_${const Uuid().v4().substring(0, 10)}',
              userId: uid,
              clientId: '',
              clientName: row[1].toString(),
              businessName: row[2].toString(),
              mobile: row[3].toString(),
              email: row.length > 4 ? row[4].toString() : '',
              city: row.length > 5 ? row[5].toString() : '',
              meetingDate: row.length > 6
                  ? (DateTime.tryParse(row[6].toString()) ?? now)
                  : now,
              startTime: row.length > 7 && row[7].toString().isNotEmpty
                  ? row[7].toString()
                  : '10:00',
              meetingType: EntryType.fromKey(
                row.length > 8 ? row[8].toString() : null,
              ),
              status: MeetingStatus.fromKey(
                row.length > 9 ? row[9].toString() : null,
              ),
              purpose: row.length > 10 ? row[10].toString() : '',
              createdAt: now,
              updatedAt: now,
            ),
          );
          imported++;
        }
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported $imported records from CSV.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('CSV import failed: $e')));
      }
    }
  }
}

class _NotificationsSettingsCard extends ConsumerStatefulWidget {
  const _NotificationsSettingsCard({required this.uid});

  final String uid;

  @override
  ConsumerState<_NotificationsSettingsCard> createState() =>
      _NotificationsSettingsCardState();
}

class _NotificationsSettingsCardState
    extends ConsumerState<_NotificationsSettingsCard> {
  Future<void> _showChromeBlockedDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AppFormDialog(
        title: 'Unblock Browser Notifications',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('OK'),
          ),
        ],
        children: const [
          Text(
            'Chrome currently blocks notifications for this site, so the app cannot show the permission popup automatically.\n\n'
            'To enable Web Push:\n'
            '1. Click the site settings icon to the left of the URL in the Chrome address bar.\n'
            '2. Set "Notifications" to Allow.\n'
            '3. Reload this tab, then click Enable.',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final webStatus = kIsWeb ? WebNotificationBridge.permissionStatus : '';
    final subtitle = kIsWeb
        ? switch (webStatus) {
            'granted' => 'Browser: allowed (Web Push active)',
            'denied' =>
              'Browser: blocked in Chrome — click the site icon next to the URL, set Notifications to Allow, and reload.',
            _ =>
              'Browser: $webStatus (click Enable to allow browser push alerts)',
          }
        : 'Keep battery unrestricted for timely alerts. Reopen app once after Android Force-Stop.';

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(LucideIcons.bellRing, size: 18),
            title: const Text('Permissions'),
            subtitle: Text(subtitle),
            trailing: SizedBox(
              width: 80,
              child: TextButton(
                onPressed: () async {
                  if (kIsWeb &&
                      WebNotificationBridge.permissionStatus == 'denied') {
                    await _showChromeBlockedDialog();
                    if (mounted) setState(() {});
                    return;
                  }
                  final ok = await ref
                      .read(notificationServiceProvider)
                      .requestPermissions();
                  String? token;
                  final authRepo = ref.read(authRepositoryProvider);
                  if (ok && authRepo is RestAuthRepository) {
                    token = await authRepo.syncPushToken();
                  } else if (ok &&
                      FirebaseBootstrap.isFirebaseActive &&
                      widget.uid.isNotEmpty) {
                    token = await ref
                        .read(notificationServiceProvider)
                        .syncFcmTokenForUser(
                          userId: widget.uid,
                          storage: ref.read(localStorageProvider),
                          firestore: FirebaseFirestore.instance,
                        );
                  }
                  if (mounted) setState(() {});
                  if (!context.mounted) return;
                  if (!ok &&
                      kIsWeb &&
                      WebNotificationBridge.permissionStatus == 'denied') {
                    await _showChromeBlockedDialog();
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? (token != null
                                  ? 'Notifications & Push token synced'
                                  : 'Notifications enabled')
                            : 'Notification permission denied. Enable it in browser or device settings to receive push alerts.',
                      ),
                    ),
                  );
                },
                child: const Text('Enable'),
              ),
            ),
          ),
          const Divider(height: 1, indent: 52),
          ListTile(
            leading: const Icon(LucideIcons.bell, size: 18),
            title: const Text('Test Notification'),
            trailing: SizedBox(
              width: 80,
              child: TextButton(
                onPressed: () async {
                  if (kIsWeb &&
                      WebNotificationBridge.permissionStatus != 'granted') {
                    if (WebNotificationBridge.permissionStatus == 'denied') {
                      await _showChromeBlockedDialog();
                      return;
                    }
                    final granted = await ref
                        .read(notificationServiceProvider)
                        .requestPermissions();
                    if (mounted) setState(() {});
                    if (!granted) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Allow browser notifications first to preview Web alerts.',
                            ),
                          ),
                        );
                      }
                      return;
                    }
                  }
                  await ref
                      .read(notificationServiceProvider)
                      .showImmediate(
                        id: 999999,
                        title: 'SmartMeet Reminder',
                        body: 'Notifications are working.',
                      );
                },
                child: const Text('Send'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text, this.theme);

  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 0.7),
      ),
    );
  }
}
