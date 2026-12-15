export function resolveChannelId(eventType) {
  if (eventType.startsWith('visit_')) return 'smartmeet_visits';
  if (
    eventType.startsWith('meeting_') ||
    eventType === 'attachment_added' ||
    eventType === 'calendar_invitation_sent'
  ) {
    return 'smartmeet_meetings';
  }
  if (eventType.startsWith('followup_') || eventType === 'next_followup_created') {
    return 'smartmeet_followups';
  }
  return 'smartmeet_system';
}

export function resolveNavigationRoute({
  eventType,
  visitId = '',
  meetingId = '',
  followUpId = '',
  clientId = '',
}) {
  if (visitId) {
    if (eventType === 'visit_selfie_uploaded') {
      return `/visits/${visitId}?section=selfie`;
    }
    if (
      eventType === 'visit_checked_in' ||
      eventType === 'visit_location_captured'
    ) {
      return `/visits/${visitId}?section=location`;
    }
    return `/visits/${visitId}`;
  }
  if (followUpId) {
    return `/followups?followupId=${followUpId}`;
  }
  if (meetingId) {
    return `/meetings/${meetingId}`;
  }
  if (clientId) {
    return `/clients/${clientId}`;
  }
  return '/notifications';
}

export function buildNotificationTemplate(event) {
  const actor = String(event.staffName || 'Staff').trim() || 'Staff';
  const target =
    String(event.businessName || '').trim() ||
    String(event.clientName || '').trim() ||
    'Client';
  const note = String(event.note || '').trim();
  const status = String(event.status || '').trim();
  const channelId = resolveChannelId(event.eventType);
  const navigationRoute = resolveNavigationRoute(event);

  let title = 'Staff Activity';
  let body = `${actor} recorded an activity for ${target}.`;

  switch (event.eventType) {
    case 'visit_created':
      title = 'New Visit Activity';
      body = `${actor} created a visit for ${target}.`;
      break;
    case 'visit_assigned':
      title = event.recipientMode === 'direct_user' ? 'New Visit Assigned' : 'Visit Assigned';
      body =
        event.recipientMode === 'direct_user'
          ? `${actor} assigned you a visit for ${target}.`
          : `${actor} accepted or created a visit assignment for ${target}.`;
      break;
    case 'visit_accepted':
      title = 'Visit Accepted';
      body = `${actor} accepted the visit for ${target}.`;
      break;
    case 'visit_started':
      title = 'Visit Started';
      body = `${actor} started heading to or arrived at ${target}.`;
      break;
    case 'visit_checked_in':
      title = 'Staff Check-in';
      body = `${actor} checked in at ${target}.`;
      break;
    case 'visit_selfie_uploaded':
      title = 'Visit Selfie Uploaded';
      body = `${actor} uploaded a visit selfie for ${target} with location verification.`;
      break;
    case 'visit_location_captured':
      title = 'Visit Location Captured';
      body = note
        ? `${actor} captured GPS coordinates at ${target} (${note}).`
        : `${actor} captured GPS coordinates at ${target}.`;
      break;
    case 'visit_completed':
      title = 'New Visit Activity';
      body = `${actor} completed a client visit for ${target}.`;
      break;
    case 'visit_checked_out':
      title = 'Staff Check-out';
      body = `${actor} checked out from ${target}.`;
      break;
    case 'visit_updated':
      title = 'Visit Updated';
      body = `${actor} updated visit details for ${target}.`;
      break;
    case 'visit_rescheduled':
      title = 'Visit Rescheduled';
      body = `${actor} rescheduled the visit for ${target}.`;
      break;
    case 'visit_cancelled':
      title = 'Visit Cancelled';
      body = `${actor} cancelled the visit for ${target}.`;
      break;
    case 'visit_notes_added':
      title = 'Visit Notes Added';
      body = note
        ? `${actor} added visit notes for ${target}: ${note}`
        : `${actor} added visit notes for ${target}.`;
      break;
    case 'visit_status_changed':
      title = 'Visit Status Changed';
      body = status
        ? `${actor} changed visit status for ${target} to ${status}.`
        : `${actor} updated the visit status for ${target}.`;
      break;

    case 'meeting_created':
      title = 'New Meeting Created';
      body = `${actor} created a meeting with ${target}.`;
      break;
    case 'meeting_assigned':
      title = event.recipientMode === 'direct_user' ? 'New Meeting Assigned' : 'Meeting Assignment';
      body =
        event.recipientMode === 'direct_user'
          ? `${actor} assigned you a meeting with ${target}.`
          : `${actor} scheduled an assigned meeting with ${target}.`;
      break;
    case 'meeting_accepted':
      title = 'Meeting Accepted';
      body = `${actor} confirmed the meeting with ${target}.`;
      break;
    case 'meeting_started':
      title = 'Meeting Started';
      body = `${actor} started the meeting with ${target}.`;
      break;
    case 'meeting_completed':
      title = 'Meeting Completed';
      body = `${actor} completed the meeting with ${target}.`;
      break;
    case 'meeting_updated':
      title = 'Meeting Updated';
      body = `${actor} updated the meeting with ${target}.`;
      break;
    case 'meeting_rescheduled':
      title = 'Meeting Rescheduled';
      body = `${actor} rescheduled the meeting with ${target}.`;
      break;
    case 'meeting_cancelled':
      title = 'Meeting Cancelled';
      body = `${actor} cancelled the meeting with ${target}.`;
      break;
    case 'meeting_notes_added':
      title = 'Meeting Notes Added';
      body = note
        ? `${actor} added meeting notes for ${target}: ${note}`
        : `${actor} added meeting notes for ${target}.`;
      break;
    case 'meeting_status_changed':
      title = 'Meeting Status Updated';
      body = status
        ? `${actor} updated meeting status with ${target} to ${status}.`
        : `${actor} updated meeting status with ${target}.`;
      break;

    case 'followup_created':
      title = 'Follow-up Created';
      body = `${actor} created a follow-up with ${target}.`;
      break;
    case 'followup_assigned':
      title = 'New Follow-up Assigned';
      body = `${actor} assigned you a follow-up with ${target}.`;
      break;
    case 'followup_completed':
      title = 'Follow-up Completed';
      body = `${actor} completed a follow-up with ${target}.`;
      break;
    case 'followup_updated':
      title = 'Follow-up Updated';
      body = `${actor} updated a follow-up with ${target}.`;
      break;
    case 'followup_rescheduled':
      title = 'Follow-up Rescheduled';
      body = `${actor} rescheduled a follow-up with ${target}.`;
      break;
    case 'followup_cancelled':
      title = 'Follow-up Cancelled';
      body = `${actor} cancelled a follow-up with ${target}.`;
      break;
    case 'followup_status_changed':
      title = 'Follow-up Status Changed';
      body = status
        ? `${actor} changed follow-up status with ${target} to ${status}.`
        : `${actor} changed follow-up status with ${target}.`;
      break;
    case 'followup_notes_added':
      title = 'Follow-up Notes Added';
      body = `${actor} added interaction notes for ${target}.`;
      break;
    case 'followup_outcome_recorded':
      title = 'Follow-up Outcome Recorded';
      body = note
        ? `${actor} recorded follow-up outcome for ${target}: ${note}`
        : `${actor} recorded a follow-up outcome for ${target}.`;
      break;
    case 'followup_unsuccessful':
      title = 'Follow-up Marked Unsuccessful';
      body = `${actor} marked follow-up with ${target} as unsuccessful.`;
      break;
    case 'next_followup_created':
      title = 'Next Follow-up Scheduled';
      body = `${actor} scheduled the next follow-up with ${target}.`;
      break;

    case 'client_created':
      title = 'New Client Added';
      body = `${actor} added new client ${target}.`;
      break;
    case 'client_updated':
      title = 'Client Updated';
      body = `${actor} updated client details for ${target}.`;
      break;
    case 'attachment_added':
      title = 'Attachment Uploaded';
      body = `${actor} uploaded an attachment for ${target}.`;
      break;
    case 'calendar_invitation_sent':
      title = 'Calendar Invitation Sent';
      body = `${actor} sent a calendar invitation for ${target}.`;
      break;
  }

  return { title, body, channelId, navigationRoute };
}
