import 'package:cloud_functions/cloud_functions.dart';
import 'package:uuid/uuid.dart';
import '../../data/models/calendar_invitation.dart';
import '../../data/models/enums.dart';
import '../../data/models/meeting.dart';
import '../../data/models/user_profile.dart';
import '../../data/repositories/smart_meet_repository.dart';
import '../utils/validators.dart';
import 'firebase_bootstrap.dart';
import 'ics_generator.dart';
import 'rest_api_client.dart';

abstract class EmailInvitationTransport {
  Future<InvitationDispatchResult> dispatch({
    required String functionName,
    required Map<String, dynamic> payload,
  });
}

class InvitationDispatchResult {
  const InvitationDispatchResult({
    required this.status,
    required this.provider,
    this.providerMessageId,
    this.errorMessage,
  });

  final InvitationStatus status;
  final String provider;
  final String? providerMessageId;
  final String? errorMessage;
}

class RestEmailInvitationTransport implements EmailInvitationTransport {
  RestEmailInvitationTransport(this._api);

  final RestApiClient _api;

  @override
  Future<InvitationDispatchResult> dispatch({
    required String functionName,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final method =
          functionName == 'cancelMeetingInvitation' ? 'CANCEL' : 'REQUEST';
      final res = await _api.post(
        '/calendar/invitations',
        body: {
          'meetingId': payload['meetingId']?.toString() ?? '',
          'recipientEmail': payload['recipientEmail']?.toString() ?? '',
          if (payload['recipientName'] != null)
            'recipientName': payload['recipientName'].toString(),
          'method': method,
          if (payload['sequence'] != null) 'sequence': payload['sequence'],
          if (payload['timezone'] != null)
            'timezone': payload['timezone'].toString(),
        },
      );
      final map = Map<String, dynamic>.from(res as Map);
      final invMap = Map<String, dynamic>.from(map['invitation'] as Map);
      final rawStatus = invMap['status']?.toString().toLowerCase() ?? 'failed';
      return InvitationDispatchResult(
        status: InvitationStatus.fromKey(rawStatus),
        provider: 'resend',
        providerMessageId: invMap['providerId']?.toString(),
        errorMessage: invMap['lastError']?.toString(),
      );
    } catch (e) {
      return InvitationDispatchResult(
        status: InvitationStatus.failed,
        provider: 'resend',
        errorMessage: e.toString(),
      );
    }
  }
}

class CloudFunctionsInvitationTransport implements EmailInvitationTransport {
  @override
  Future<InvitationDispatchResult> dispatch({
    required String functionName,
    required Map<String, dynamic> payload,
  }) async {
    if (!FirebaseBootstrap.isFirebaseActive) {
      return const InvitationDispatchResult(
        status: InvitationStatus.failed,
        provider: 'unconfigured',
        errorMessage:
            'Firebase & Resend secrets are not configured in this workspace. Configure Firebase + RESEND_API_KEY, or use Download .ics.',
      );
    }

    try {
      final callable = FirebaseFunctions.instance.httpsCallable(functionName);
      final res = await callable.call<Map<String, dynamic>>(payload);
      final data = res.data;
      final status = InvitationStatus.fromKey(data['status']?.toString());
      return InvitationDispatchResult(
        status: status,
        provider: data['provider']?.toString() ?? 'backend',
        providerMessageId: data['providerMessageId']?.toString(),
        errorMessage: data['errorMessage']?.toString(),
      );
    } catch (e) {
      return InvitationDispatchResult(
        status: InvitationStatus.failed,
        provider: 'cloud_functions',
        errorMessage: e.toString(),
      );
    }
  }
}

class CalendarInvitationService {
  CalendarInvitationService({
    required SmartMeetRepository repository,
    EmailInvitationTransport? transport,
    // ignore: prefer_initializing_formals
  })  : _repository = repository,
        _transport = transport ?? CloudFunctionsInvitationTransport();

  final SmartMeetRepository _repository;
  final EmailInvitationTransport _transport;
  final _uuid = const Uuid();

  Future<({Meeting meeting, CalendarInvitation invitation})> sendOrUpdate({
    required Meeting meeting,
    required UserProfile organizer,
    required String timezoneName,
    required bool isUpdate,
  }) async {
    final now = DateTime.now();
    final uid = meeting.calendarEventUid.isNotEmpty
        ? meeting.calendarEventUid
        : '${meeting.id}@smartmeet.app';
    final isRetryOfFailed = meeting.invitationStatus == InvitationStatus.failed;
    final nextSeq = (isUpdate && !isRetryOfFailed)
        ? meeting.calendarSequence + 1
        : meeting.calendarSequence;
    final updatedMeeting = meeting.copyWith(
      calendarEventUid: uid,
      calendarSequence: nextSeq,
      invitationStatus: InvitationStatus.sending,
      updatedAt: now,
    );
    await _repository.saveMeeting(updatedMeeting);

    final ics = IcsGenerator.generateMeetingIcs(
      meeting: updatedMeeting,
      organizerName: organizer.name,
      organizerEmail: organizer.email,
      timezoneName: timezoneName,
      isCancelled: false,
    );

    if (Validators.optionalEmail(meeting.email) != null ||
        meeting.email.trim().isEmpty) {
      final inv = CalendarInvitation(
        id: 'inv_${meeting.id}',
        userId: meeting.userId,
        meetingId: meeting.id,
        clientId: meeting.clientId,
        recipientEmail: meeting.email,
        recipientName: meeting.clientName,
        calendarEventUid: uid,
        sequence: nextSeq,
        method: 'REQUEST',
        status: InvitationStatus.failed,
        icsContent: ics,
        errorMessage: 'Valid client email address is required.',
        lastAttemptAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await _repository.saveCalendarInvitation(inv);
      final savedMtg = await _repository.saveMeeting(
        updatedMeeting.copyWith(invitationStatus: InvitationStatus.failed),
      );
      return (meeting: savedMtg, invitation: inv);
    }

    final fnName = (isUpdate && !isRetryOfFailed)
        ? 'updateMeetingInvitation'
        : 'sendMeetingInvitation';
    final idempotencyKey = isRetryOfFailed
        ? '${meeting.id}_seq_${nextSeq}_retry_${now.millisecondsSinceEpoch ~/ 60000}'
        : '${meeting.id}_seq_${nextSeq}_request';

    final result = await _transport.dispatch(
      functionName: fnName,
      payload: {
        'meetingId': meeting.id,
        'clientId': meeting.clientId,
        'organizationId': meeting.organizationId,
        'recipientEmail': meeting.email.trim(),
        'recipientName': meeting.clientName,
        'businessName': meeting.businessName,
        'meetingTitle': meeting.purpose.isNotEmpty
            ? meeting.purpose
            : meeting.meetingType.label,
        'meetingDateIso': meeting.meetingDate.toIso8601String(),
        'startTime': meeting.startTime,
        'endTime': meeting.endTime,
        'location': meeting.location,
        'description': meeting.meetingDescription,
        'organizerName': organizer.name,
        'organizerEmail': organizer.email,
        'timezone': timezoneName,
        'calendarEventUid': uid,
        'sequence': nextSeq,
        'icsContent': ics,
        'idempotencyKey': idempotencyKey,
      },
    );

    final inv = CalendarInvitation(
      id: 'inv_${meeting.id}',
      userId: meeting.userId,
      meetingId: meeting.id,
      clientId: meeting.clientId,
      recipientEmail: meeting.email.trim(),
      recipientName: meeting.clientName,
      calendarEventUid: uid,
      sequence: nextSeq,
      method: 'REQUEST',
      status: result.status,
      icsContent: ics,
      providerMessageId: result.providerMessageId,
      errorMessage: result.errorMessage,
      lastAttemptAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveCalendarInvitation(inv);

    await _repository.saveEmailLog(
      EmailLog(
        id: 'elog_${_uuid.v4().substring(0, 10)}',
        userId: meeting.userId,
        invitationId: inv.id,
        meetingId: meeting.id,
        recipientEmail: meeting.email.trim(),
        subject:
            'Meeting Invitation — ${meeting.businessName.isNotEmpty ? meeting.businessName : meeting.clientName}',
        provider: result.provider,
        idempotencyKey: idempotencyKey,
        status: result.status,
        providerMessageId: result.providerMessageId,
        errorMessage: result.errorMessage,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final finalMeeting = await _repository.saveMeeting(
      updatedMeeting.copyWith(invitationStatus: result.status),
    );
    return (meeting: finalMeeting, invitation: inv);
  }

  Future<({Meeting meeting, CalendarInvitation invitation})> cancelInvitation({
    required Meeting meeting,
    required UserProfile organizer,
    required String timezoneName,
  }) async {
    final now = DateTime.now();
    final uid = meeting.calendarEventUid.isNotEmpty
        ? meeting.calendarEventUid
        : '${meeting.id}@smartmeet.app';
    final nextSeq = meeting.calendarSequence + 1;
    final cancelledMeeting = meeting.copyWith(
      calendarEventUid: uid,
      calendarSequence: nextSeq,
      updatedAt: now,
    );

    final ics = IcsGenerator.generateMeetingIcs(
      meeting: cancelledMeeting,
      organizerName: organizer.name,
      organizerEmail: organizer.email,
      timezoneName: timezoneName,
      isCancelled: true,
    );

    final idempotencyKey = '${meeting.id}_seq_${nextSeq}_cancel';
    final result = await _transport.dispatch(
      functionName: 'cancelMeetingInvitation',
      payload: {
        'meetingId': meeting.id,
        'organizationId': meeting.organizationId,
        'recipientEmail': meeting.email.trim(),
        'recipientName': meeting.clientName,
        'businessName': meeting.businessName,
        'organizerName': organizer.name,
        'organizerEmail': organizer.email,
        'calendarEventUid': uid,
        'sequence': nextSeq,
        'icsContent': ics,
        'idempotencyKey': idempotencyKey,
      },
    );

    final inv = CalendarInvitation(
      id: 'inv_${meeting.id}',
      userId: meeting.userId,
      meetingId: meeting.id,
      clientId: meeting.clientId,
      recipientEmail: meeting.email.trim(),
      recipientName: meeting.clientName,
      calendarEventUid: uid,
      sequence: nextSeq,
      method: 'CANCEL',
      status: result.status,
      icsContent: ics,
      providerMessageId: result.providerMessageId,
      errorMessage: result.errorMessage,
      lastAttemptAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveCalendarInvitation(inv);

    await _repository.saveEmailLog(
      EmailLog(
        id: 'elog_${_uuid.v4().substring(0, 10)}',
        userId: meeting.userId,
        invitationId: inv.id,
        meetingId: meeting.id,
        recipientEmail: meeting.email.trim(),
        subject:
            'Cancelled: ${meeting.businessName.isNotEmpty ? meeting.businessName : meeting.clientName}',
        provider: result.provider,
        idempotencyKey: idempotencyKey,
        status: result.status,
        providerMessageId: result.providerMessageId,
        errorMessage: result.errorMessage,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final savedMtg = await _repository.saveMeeting(
      cancelledMeeting.copyWith(invitationStatus: result.status),
    );
    return (meeting: savedMtg, invitation: inv);
  }
}
