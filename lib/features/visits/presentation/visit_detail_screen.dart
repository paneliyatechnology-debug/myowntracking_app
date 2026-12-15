import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/visit_verification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/date_time_utils.dart';
import '../../../core/services/rest_api_client.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/visit_selfie_capture.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/visit.dart';
import '../../../data/providers/app_providers.dart';

class VisitDetailScreen extends ConsumerStatefulWidget {
  const VisitDetailScreen({
    super.key,
    required this.visitId,
    this.initialSection,
  });

  final String visitId;
  final String? initialSection;

  @override
  ConsumerState<VisitDetailScreen> createState() => _VisitDetailScreenState();
}

class _VisitDetailScreenState extends ConsumerState<VisitDetailScreen> {
  final _selfieSectionKey = GlobalKey();
  final _locationSectionKey = GlobalKey();
  bool _scrolledToInitialSection = false;
  Uint8List? _storageSelfieBytes;
  Uint8List? _checkOutSelfieBytes;
  bool _loadingPhoto = false;
  bool _checkingIn = false;
  bool _checkingOut = false;
  bool _reviewing = false;
  String? _loadedPath;
  String? _loadedCheckOutPath;

  Future<void> _loadPrivateSelfie(Visit visit) async {
    if (_loadedPath == visit.selfieStoragePath) return;
    _loadedPath = visit.selfieStoragePath;
    if (visit.selfieStoragePath.isEmpty) return;

    setState(() => _loadingPhoto = true);
    final bytes = await ref
        .read(smartMeetRepositoryProvider)
        .loadPrivateStorageBytes(visit.selfieStoragePath);
    if (!mounted) return;
    setState(() {
      _storageSelfieBytes = bytes;
      _loadingPhoto = false;
    });
  }

  Future<void> _loadCheckOutSelfie(Visit visit) async {
    final path = visit.checkOutSelfieStoragePath ?? '';
    if (_loadedCheckOutPath == path) return;
    _loadedCheckOutPath = path;
    if (path.isEmpty) return;

    final bytes = await ref
        .read(smartMeetRepositoryProvider)
        .loadPrivateStorageBytes(path);
    if (!mounted) return;
    setState(() => _checkOutSelfieBytes = bytes);
  }

  Future<void> _checkInScheduledVisit(Visit visit) async {
    setState(() => _checkingIn = true);
    try {
      final verificationSvc = ref.read(visitVerificationServiceProvider);
      final gps = await verificationSvc.captureForegroundLocation();
      if (!mounted) return;
      final rawSelfie = await captureVisitSelfie(context, verificationSvc);
      if (rawSelfie == null || rawSelfie.isEmpty) {
        if (mounted) {
          setState(() => _checkingIn = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Live selfie is required to check in.'),
            ),
          );
        }
        return;
      }
      final compressedSelfie = await verificationSvc.compressSelfieBytes(
        rawSelfie,
      );
      final company = ref.read(currentCompanyProvider).asData?.value;
      final acceptableMeters =
          company?.acceptableGpsAccuracyMeters ??
          AppConstants.defaultAcceptableGpsAccuracyMeters;
      await ref
          .read(smartMeetControllerProvider)
          .completeScheduledVisitCheckIn(
            visit: visit,
            compressedSelfieBytes: compressedSelfie,
            selfieCapturedAt: DateTime.now(),
            gps: gps,
            acceptableAccuracyMeters: acceptableMeters,
          );
      if (!mounted) return;
      setState(() => _checkingIn = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Checked in successfully')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _checkingIn = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Check-in failed: $e')));
    }
  }

  Future<void> _checkOut(Visit visit) async {
    setState(() => _checkingOut = true);
    try {
      final verificationSvc = ref.read(visitVerificationServiceProvider);
      final gps = await verificationSvc.captureForegroundLocation();

      final company = ref.read(currentCompanyProvider).asData?.value;
      final requireSelfie = company?.requireCheckoutSelfie ?? false;
      Uint8List? compressedSelfie;
      DateTime? selfieAt;

      if (!mounted) return;
      final rawSelfie = await captureVisitSelfie(context, verificationSvc);
      if (rawSelfie != null && rawSelfie.isNotEmpty) {
        compressedSelfie = await verificationSvc.compressSelfieBytes(rawSelfie);
        selfieAt = DateTime.now();
      } else if (requireSelfie && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No check-out selfie taken — visit verification marked Selfie Missing.',
            ),
          ),
        );
      }

      final meetings = ref.read(meetingsProvider).asData?.value ?? const [];
      final linkedMeeting = meetings
          .where((m) => m.id == visit.meetingId)
          .firstOrNull;
      await ref
          .read(smartMeetControllerProvider)
          .completeVisitCheckOut(
            visit: visit,
            linkedMeeting: linkedMeeting,
            checkOutGps: gps,
            checkOutSelfieBytes: compressedSelfie,
            checkOutSelfieCapturedAt: selfieAt,
          );
      if (!mounted) return;
      setState(() => _checkingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Visit checked out and completed')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _checkingOut = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Check-out failed: $e')));
    }
  }

  Future<void> _reviewVisit(Visit visit, VisitVerificationStatus target) async {
    final note = await showDialog<String?>(
      context: context,
      builder: (_) => _ReviewVisitDialog(target: target),
    );
    if (note == null || !mounted) return;

    setState(() => _reviewing = true);
    try {
      await ref
          .read(smartMeetControllerProvider)
          .reviewVisitRecord(visit: visit, status: target, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Visit marked ${target.label}')));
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
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visitsAsync = ref.watch(visitsProvider);
    final visits = visitsAsync.asData?.value ?? const [];
    final visit = visits.where((v) => v.id == widget.visitId).firstOrNull;
    final actor = ref.watch(currentUserStreamProvider).asData?.value;
    final canApprove = ref
        .watch(permissionServiceProvider)
        .canApproveVisits(actor);

    if (visit == null) {
      return AppScaffold(
        appBar: AppBar(title: const Text('Visit Details')),
        body: visitsAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : const Center(child: Text('Visit record not found.')),
      );
    }

    if (_loadedPath != visit.selfieStoragePath) {
      Future.microtask(() => _loadPrivateSelfie(visit));
    }
    if ((visit.checkOutSelfieStoragePath ?? '').isNotEmpty &&
        _loadedCheckOutPath != visit.checkOutSelfieStoragePath) {
      Future.microtask(() => _loadCheckOutSelfie(visit));
    }

    Uint8List? displayBytes = _storageSelfieBytes;
    if (displayBytes == null &&
        visit.selfieLocalBase64 != null &&
        visit.selfieLocalBase64!.isNotEmpty) {
      try {
        displayBytes = base64Decode(visit.selfieLocalBase64!);
      } catch (_) {}
    }

    Uint8List? checkOutDisplayBytes = _checkOutSelfieBytes;
    if (checkOutDisplayBytes == null &&
        visit.checkOutSelfieLocalBase64 != null &&
        visit.checkOutSelfieLocalBase64!.isNotEmpty) {
      try {
        checkOutDisplayBytes = base64Decode(visit.checkOutSelfieLocalBase64!);
      } catch (_) {}
    }

    final durationText = visit.checkOutTime != null
        ? visit.formattedDuration
        : 'In progress';
    final highlightSelfie = widget.initialSection == 'selfie';
    final highlightLocation = widget.initialSection == 'location';

    if (!_scrolledToInitialSection && (highlightSelfie || highlightLocation)) {
      _scrolledToInitialSection = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = highlightSelfie
            ? _selfieSectionKey.currentContext
            : _locationSectionKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Visit Verification'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        visit.clientName,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        AppStatusBadge(
                          label: visit.visitStatus.label,
                          compact: true,
                        ),
                        AppStatusBadge(
                          label: visit.verificationStatus.label,
                          emphasized:
                              visit.verificationStatus ==
                                  VisitVerificationStatus.poorAccuracy ||
                              visit.verificationStatus ==
                                  VisitVerificationStatus.rejected ||
                              visit.verificationStatus ==
                                  VisitVerificationStatus.selfieMissing,
                          compact: true,
                        ),
                      ],
                    ),
                  ],
                ),
                if (visit.businessName.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    visit.businessName,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                if (visit.employeeName.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Employee: ${visit.employeeName}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          AppCard(
            key: _selfieSectionKey,
            borderColor: highlightSelfie ? AppColors.primary : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Check-In Selfie Evidence',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                if (_loadingPhoto && displayBytes == null)
                  const SizedBox(
                    height: 180,
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (displayBytes != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      displayBytes,
                      height: 220,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtleLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(
                      child: Text('Private selfie stored securely on backend.'),
                    ),
                  ),
                if (visit.selfieStoragePath.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Storage path: ${visit.selfieStoragePath}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (checkOutDisplayBytes != null ||
                    (visit.checkOutSelfieStoragePath ?? '').isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Check-Out Selfie Evidence',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  if (checkOutDisplayBytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        checkOutDisplayBytes,
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Text(
                      'Check-out selfie path: ${visit.checkOutSelfieStoragePath}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          AppCard(
            key: _locationSectionKey,
            borderColor: highlightLocation ? AppColors.primary : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Location & Timing',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                _MetaRow(
                  label: 'Check-In GPS',
                  value:
                      '${visit.latitude.toStringAsFixed(6)}, ${visit.longitude.toStringAsFixed(6)}',
                ),
                _MetaRow(
                  label: 'GPS Accuracy',
                  value: '±${visit.accuracyMeters.toStringAsFixed(1)} meters',
                ),
                if (visit.reverseGeocodedAddress.isNotEmpty)
                  _MetaRow(
                    label: 'Address',
                    value: visit.reverseGeocodedAddress,
                  ),
                _MetaRow(
                  label: 'Check-In Time',
                  value: DateTimeUtils.formatDateTime(visit.checkInTime),
                ),
                _MetaRow(
                  label: 'Check-Out Time',
                  value: visit.checkOutTime != null
                      ? DateTimeUtils.formatDateTime(visit.checkOutTime!)
                      : 'Active visit',
                ),
                if (visit.checkOutLatitude != null &&
                    visit.checkOutLongitude != null)
                  _MetaRow(
                    label: 'Check-Out GPS',
                    value:
                        '${visit.checkOutLatitude!.toStringAsFixed(6)}, ${visit.checkOutLongitude!.toStringAsFixed(6)} (±${(visit.checkOutAccuracyMeters ?? 0).toStringAsFixed(1)}m)',
                  ),
                _MetaRow(label: 'Duration', value: durationText),
                if ((visit.reviewedByName ?? '').isNotEmpty)
                  _MetaRow(
                    label: 'Reviewed By',
                    value:
                        '${visit.reviewedByName} (${visit.verificationStatus.label})',
                  ),
                if (visit.reviewNote.isNotEmpty)
                  _MetaRow(label: 'Review Note', value: visit.reviewNote),
                if (visit.notes.isNotEmpty)
                  _MetaRow(label: 'Notes', value: visit.notes),
                const SizedBox(height: 12),
                AppButton(
                  label: 'Open Location in Google Maps',
                  icon: LucideIcons.mapPin,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => VisitVerificationService.openInGoogleMaps(
                    latitude: visit.latitude,
                    longitude: visit.longitude,
                  ),
                  fullWidth: true,
                ),
              ],
            ),
          ),

          if (visit.visitStatus == VisitStatus.scheduled &&
              (actor?.userId == visit.effectiveEmployeeId ||
                  actor?.userId == visit.userId)) ...[
            const SizedBox(height: 14),
            AppButton(
              label: 'Check In (Live Selfie + GPS)',
              icon: LucideIcons.logIn,
              loading: _checkingIn,
              onPressed: _checkingIn
                  ? null
                  : () => _checkInScheduledVisit(visit),
              fullWidth: true,
            ),
          ],

          if (visit.visitStatus == VisitStatus.checkedIn &&
              (actor?.userId == visit.effectiveEmployeeId ||
                  actor?.userId == visit.userId)) ...[
            const SizedBox(height: 14),
            AppButton(
              label: 'Check Out (Selfie + GPS)',
              icon: LucideIcons.logOut,
              loading: _checkingOut,
              onPressed: _checkingOut ? null : () => _checkOut(visit),
              fullWidth: true,
            ),
          ],

          if (canApprove) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Manager / Admin Review',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Approve',
                          icon: LucideIcons.check,
                          loading: _reviewing,
                          onPressed: _reviewing
                              ? null
                              : () => _reviewVisit(
                                  visit,
                                  VisitVerificationStatus.approved,
                                ),
                          fullWidth: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppButton(
                          label: 'Reject',
                          icon: LucideIcons.x,
                          variant: AppButtonVariant.secondary,
                          loading: _reviewing,
                          onPressed: _reviewing
                              ? null
                              : () => _reviewVisit(
                                  visit,
                                  VisitVerificationStatus.rejected,
                                ),
                          fullWidth: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          if (visit.meetingId.isNotEmpty) ...[
            const SizedBox(height: 10),
            AppButton(
              label: 'Open Related Meeting',
              variant: AppButtonVariant.subtle,
              onPressed: () => context.push('/meetings/${visit.meetingId}'),
              fullWidth: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _ReviewVisitDialog extends StatefulWidget {
  const _ReviewVisitDialog({required this.target});

  final VisitVerificationStatus target;

  @override
  State<_ReviewVisitDialog> createState() => _ReviewVisitDialogState();
}

class _ReviewVisitDialogState extends State<_ReviewVisitDialog> {
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isApproved = widget.target == VisitVerificationStatus.approved;
    return AppFormDialog(
      title: isApproved
          ? 'Approve Visit Verification'
          : 'Reject Visit Verification',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _noteCtrl.text.trim()),
          child: Text(isApproved ? 'Approve' : 'Reject'),
        ),
      ],
      children: [
        AppTextField(
          controller: _noteCtrl,
          label: 'Review note (optional)',
          hint: isApproved
              ? 'GPS and selfie verified cleanly.'
              : 'Reason for rejection...',
          maxLines: 3,
        ),
      ],
    );
  }
}
