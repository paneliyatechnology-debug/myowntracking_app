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
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/visit_selfie_capture.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/meeting.dart';
import '../../../data/models/visit.dart';
import '../../../data/providers/app_providers.dart';

class VisitCheckInScreen extends ConsumerStatefulWidget {
  const VisitCheckInScreen({super.key, required this.meetingId});

  final String meetingId;

  @override
  ConsumerState<VisitCheckInScreen> createState() => _VisitCheckInScreenState();
}

class _VisitCheckInScreenState extends ConsumerState<VisitCheckInScreen> {
  CapturedGpsData? _gps;
  bool _capturingGps = false;
  String? _gpsError;

  Uint8List? _compressedSelfie;
  DateTime? _selfieCapturedAt;
  bool _capturingSelfie = false;
  String? _selfieError;

  bool _uploading = false;
  double _uploadProgress = 0;
  String? _uploadError;
  Visit? _checkedInVisit;

  @override
  void initState() {
    super.initState();
    Future.microtask(_captureGps);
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
          _selfieError = 'No photo was captured. Use the live camera to take a visit selfie.';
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

  Future<void> _submitCheckIn(Meeting meeting, double acceptableMeters) async {
    final gps = _gps;
    final selfie = _compressedSelfie;
    final selfieAt = _selfieCapturedAt;
    if (gps == null || selfie == null || selfieAt == null) return;

    setState(() {
      _uploading = true;
      _uploadProgress = 0.05;
      _uploadError = null;
    });

    try {
      final visit = await ref
          .read(smartMeetControllerProvider)
          .completeVisitCheckIn(
            meeting: meeting,
            compressedSelfieBytes: selfie,
            selfieCapturedAt: selfieAt,
            gps: gps,
            acceptableAccuracyMeters: acceptableMeters,
            onUploadProgress: (p) {
              if (mounted) setState(() => _uploadProgress = p);
            },
          );
      if (!mounted) return;
      setState(() {
        _checkedInVisit = visit;
        _uploading = false;
        _uploadProgress = 1.0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadError = 'Upload or save failed: $e';
      });
    }
  }

  Future<void> _performCheckOut(Visit visit, Meeting meeting) async {
    setState(() => _uploading = true);
    try {
      final service = ref.read(visitVerificationServiceProvider);
      final checkOutGps = await service.captureForegroundLocation();
      final checkedOut = await ref
          .read(smartMeetControllerProvider)
          .completeVisitCheckOut(
            visit: visit,
            linkedMeeting: meeting,
            checkOutGps: checkOutGps,
          );
      if (!mounted) return;
      setState(() {
        _checkedInVisit = checkedOut;
        _uploading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Visit checked out and completed')),
      );
      context.pushReplacement('/visits/${checkedOut.id}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Check-out GPS capture failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meetings = ref.watch(meetingsProvider).asData?.value ?? const [];
    final meeting = meetings.where((m) => m.id == widget.meetingId).firstOrNull;
    final visits = ref.watch(visitsProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value;
    final acceptableMeters =
        settings?.acceptableGpsAccuracyMeters ??
        AppConstants.defaultAcceptableGpsAccuracyMeters;

    if (meeting == null) {
      return AppScaffold(
        appBar: AppBar(title: const Text('Visit Check-In')),
        body: const Center(child: Text('Meeting not found.')),
      );
    }

    final existingActiveVisit =
        _checkedInVisit ??
        visits
            .where(
              (v) =>
                  v.meetingId == meeting.id &&
                  v.visitStatus == VisitStatus.checkedIn,
            )
            .firstOrNull;

    if (existingActiveVisit != null) {
      return _buildCheckedInConfirmation(context, existingActiveVisit, meeting);
    }

    final gps = _gps;
    final accuracyPoor = gps != null && gps.accuracyMeters > acceptableMeters;
    final readyToConfirm =
        gps != null && _compressedSelfie != null && !_uploading;

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Start Visit'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meeting.clientName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (meeting.businessName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meeting.businessName,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Location and a live front-camera selfie are captured only now upon your action to document visit arrival.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Step 1: GPS Location
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.mapPin, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '1. Location Verification',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (gps != null)
                      AppStatusBadge(
                        label: accuracyPoor
                            ? '±${gps.accuracyMeters.toStringAsFixed(0)}m (Poor)'
                            : '±${gps.accuracyMeters.toStringAsFixed(0)}m',
                        emphasized: accuracyPoor,
                        compact: true,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_capturingGps)
                  const Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('Capturing foreground GPS coordinates...'),
                    ],
                  )
                else if (_gpsError != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _gpsError!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'Retry Location',
                        icon: LucideIcons.refreshCw,
                        variant: AppButtonVariant.secondary,
                        onPressed: _captureGps,
                      ),
                    ],
                  )
                else if (gps != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${gps.latitude.toStringAsFixed(6)}, ${gps.longitude.toStringAsFixed(6)}',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      if (gps.address.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          gps.address,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                      if (accuracyPoor) ...[
                        const SizedBox(height: 8),
                        Text(
                          'GPS accuracy (±${gps.accuracyMeters.toStringAsFixed(0)}m) is above your ${acceptableMeters.toStringAsFixed(0)}m threshold. Retry for stronger signal.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'Refresh GPS',
                        icon: LucideIcons.refreshCw,
                        variant: AppButtonVariant.subtle,
                        onPressed: _captureGps,
                      ),
                    ],
                  )
                else
                  AppButton(
                    label: 'Capture Location',
                    icon: LucideIcons.mapPin,
                    variant: AppButtonVariant.secondary,
                    onPressed: _captureGps,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Step 2: Live Selfie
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
                        '2. Live Visit Selfie',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (_compressedSelfie != null)
                      const AppStatusBadge(label: 'Ready', compact: true),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Front-facing camera only. Gallery photos are disabled for visit check-in.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (_compressedSelfie != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      _compressedSelfie!,
                      height: 220,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Retake',
                          icon: LucideIcons.rotateCcw,
                          variant: AppButtonVariant.secondary,
                          onPressed: _capturingSelfie ? null : _captureSelfie,
                          fullWidth: true,
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  if (_selfieError != null) ...[
                    Text(
                      _selfieError!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                  ],
                  AppButton(
                    label: _capturingSelfie
                        ? 'Opening Camera...'
                        : 'Capture Live Selfie',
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

          if (_uploading) ...[
            const SizedBox(height: 14),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Uploading verification evidence (${(_uploadProgress * 100).round()}%)...',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _uploadProgress > 0 ? _uploadProgress : null,
                    backgroundColor: AppColors.surfaceSubtleLight,
                    color: AppColors.graphite,
                  ),
                ],
              ),
            ),
          ],

          if (_uploadError != null) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _uploadError!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  AppButton(
                    label: 'Retry Upload',
                    icon: LucideIcons.refreshCw,
                    variant: AppButtonVariant.secondary,
                    onPressed: readyToConfirm
                        ? () => _submitCheckIn(meeting, acceptableMeters)
                        : null,
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 18),
          AppButton(
            label: 'Confirm Check-In',
            icon: LucideIcons.check,
            loading: _uploading,
            onPressed: readyToConfirm
                ? () => _submitCheckIn(meeting, acceptableMeters)
                : null,
            fullWidth: true,
          ),
        ],
      ),
    );
  }

  Widget _buildCheckedInConfirmation(
    BuildContext context,
    Visit visit,
    Meeting meeting,
  ) {
    Uint8List? thumbBytes;
    if (visit.selfieLocalBase64 != null &&
        visit.selfieLocalBase64!.isNotEmpty) {
      try {
        thumbBytes = base64Decode(visit.selfieLocalBase64!);
      } catch (_) {}
    }

    return AppScaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, size: 20),
          onPressed: () => context.pop(),
        ),
        title: const Text('Visit Checked In'),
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
                    const Icon(LucideIcons.checkCircle2, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Visit Checked In',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    AppStatusBadge(
                      label: visit.verificationStatus.label,
                      emphasized:
                          visit.verificationStatus ==
                          VisitVerificationStatus.poorAccuracy,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (thumbBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          thumbBytes,
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtleLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(LucideIcons.user, size: 28),
                      ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            visit.clientName,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Checked in ${DateTimeUtils.formatDateTime(visit.checkInTime)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            visit.reverseGeocodedAddress.isNotEmpty
                                ? visit.reverseGeocodedAddress
                                : '${visit.latitude.toStringAsFixed(5)}, ${visit.longitude.toStringAsFixed(5)} (±${visit.accuracyMeters.toStringAsFixed(0)}m)',
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Open in Google Maps',
                        icon: LucideIcons.mapPin,
                        variant: AppButtonVariant.secondary,
                        onPressed: () =>
                            VisitVerificationService.openInGoogleMaps(
                              latitude: visit.latitude,
                              longitude: visit.longitude,
                            ),
                        fullWidth: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppButton(
            label: 'Check Out',
            icon: LucideIcons.logOut,
            loading: _uploading,
            onPressed: _uploading
                ? null
                : () => _performCheckOut(visit, meeting),
            fullWidth: true,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'View Full Visit Details',
            variant: AppButtonVariant.subtle,
            onPressed: () => context.pushReplacement('/visits/${visit.id}'),
            fullWidth: true,
          ),
        ],
      ),
    );
  }
}
