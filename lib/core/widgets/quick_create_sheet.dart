import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/enums.dart';
import 'app_bottom_sheet.dart';

Future<void> showQuickCreateSheet(
  BuildContext context, {
  DateTime? preselectedDate,
}) async {
  HapticFeedback.lightImpact();
  final dateQuery = preselectedDate != null
      ? '&date=${preselectedDate.toIso8601String()}'
      : '';

  await AppBottomSheet.show<void>(
    context,
    title: 'New Entry',
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetOption(
          icon: LucideIcons.mapPin,
          title: 'New Visit',
          subtitle: 'Instant shop or office visit with live selfie',
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.pop(context);
            router.push('/visits/new');
          },
        ),
        const SizedBox(height: 8),
        AppSheetOption(
          icon: LucideIcons.repeat,
          title: 'New Follow-up',
          subtitle: 'Schedule a follow-up or re-meeting',
          onTap: () {
            final router = GoRouter.of(context);
            Navigator.pop(context);
            router.push('/meetings/new?type=${EntryType.followup.key}$dateQuery');
          },
        ),
      ],
    ),
  );
}
