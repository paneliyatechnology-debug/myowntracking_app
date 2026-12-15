import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_time_utils.dart';
import '../../../core/services/rest_api_client.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/visit.dart';
import '../../../data/providers/app_providers.dart';

class VisitVerificationScreen extends ConsumerStatefulWidget {
  const VisitVerificationScreen({super.key});

  @override
  ConsumerState<VisitVerificationScreen> createState() =>
      _VisitVerificationScreenState();
}

class _VisitVerificationScreenState
    extends ConsumerState<VisitVerificationScreen> {
  String _filter = 'all'; // all | pending | flagged | approved | rejected

  Future<void> _quickReview(Visit visit, VisitVerificationStatus status) async {
    try {
      await ref
          .read(smartMeetControllerProvider)
          .reviewVisitRecord(visit: visit, status: status);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${visit.clientName} marked ${status.label}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Review failed: ${apiErrorMessage(e, fallback: 'Unable to review this visit. Please try again.')}',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(currentUserStreamProvider).asData?.value;
    final canApprove = ref
        .watch(permissionServiceProvider)
        .canApproveVisits(actor);
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];

    final filtered = visits.where((v) {
      switch (_filter) {
        case 'pending':
          return v.verificationStatus ==
                  VisitVerificationStatus.pendingReview ||
              v.verificationStatus == VisitVerificationStatus.verified;
        case 'flagged':
          return v.verificationStatus == VisitVerificationStatus.poorAccuracy ||
              v.verificationStatus == VisitVerificationStatus.selfieMissing ||
              v.verificationStatus ==
                  VisitVerificationStatus.locationPermissionDenied ||
              v.verificationStatus == VisitVerificationStatus.failed;
        case 'approved':
          return v.verificationStatus == VisitVerificationStatus.approved;
        case 'rejected':
          return v.verificationStatus == VisitVerificationStatus.rejected;
        default:
          return true;
      }
    }).toList();

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Visit Verification Queue'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('All')),
                ButtonSegment(value: 'pending', label: Text('Needs Review')),
                ButtonSegment(value: 'flagged', label: Text('Flagged')),
                ButtonSegment(value: 'approved', label: Text('Approved')),
                ButtonSegment(value: 'rejected', label: Text('Rejected')),
              ],
              selected: {_filter},
              onSelectionChanged: (s) => setState(() => _filter = s.first),
            ),
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            const AppEmptyState(
              icon: LucideIcons.shieldCheck,
              title: 'No visits in this queue',
              subtitle: 'Verified employee visit evidence will appear here for review.',
            )
          else
            ...filtered.map(
              (v) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  onTap: () => context.push('/visits/${v.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${v.clientName}${v.employeeName.isNotEmpty ? ' · ${v.employeeName}' : ''}',
                              style: Theme.of(context).textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          AppStatusBadge(
                            label: v.verificationStatus.label,
                            emphasized:
                                v.verificationStatus ==
                                    VisitVerificationStatus.poorAccuracy ||
                                v.verificationStatus ==
                                    VisitVerificationStatus.rejected,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Check-In: ${DateTimeUtils.formatDateTime(v.checkInTime)} · ±${v.accuracyMeters.toStringAsFixed(0)}m · ${v.formattedDuration}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (v.reverseGeocodedAddress.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          v.reverseGeocodedAddress,
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (canApprove) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: AppButton(
                                label: 'Approve',
                                icon: LucideIcons.check,
                                onPressed: () => _quickReview(
                                  v,
                                  VisitVerificationStatus.approved,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: AppButton(
                                label: 'Reject',
                                icon: LucideIcons.x,
                                variant: AppButtonVariant.secondary,
                                onPressed: () => _quickReview(
                                  v,
                                  VisitVerificationStatus.rejected,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
