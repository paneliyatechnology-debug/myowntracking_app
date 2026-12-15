import { createHash } from 'node:crypto';

function shortHash(input) {
  return createHash('sha256').update(input).digest('hex').slice(0, 12);
}

function hasCoords(doc) {
  if (!doc) return false;
  return (
    typeof doc.latitude === 'number' &&
    typeof doc.longitude === 'number' &&
    (doc.latitude !== 0 || doc.longitude !== 0)
  );
}

function hasCheckoutCoords(doc) {
  if (!doc) return false;
  return (
    typeof doc.checkOutLatitude === 'number' &&
    typeof doc.checkOutLongitude === 'number' &&
    (doc.checkOutLatitude !== 0 || doc.checkOutLongitude !== 0)
  );
}

export function extractCompanyId(doc, docPath) {
  const pathParts = String(docPath || '').split('/');
  if (pathParts[0] === 'companies' && pathParts[1]) {
    return pathParts[1];
  }
  return String(doc?.companyId || doc?.organizationId || '').trim();
}

export function classifyVisitChange(visitId, before, after, docPath = '') {
  if (!after) return [];
  const creatorId = String(after.userId || '').trim();
  const assignedEmpId = String(after.employeeId || after.assignedToUserId || '').trim();
  const staffId = String(after.employeeId || after.userId || '').trim();
  const companyId = extractCompanyId(after, docPath);
  if (!staffId || !companyId) return [];

  const clientName = String(after.clientName || 'Client');
  const businessName = String(after.businessName || '');
  const staffName = String(after.employeeName || '');
  const events = [];

  const prevAssignedEmp = String(before?.employeeId || before?.assignedToUserId || '').trim();
  if (
    assignedEmpId &&
    creatorId &&
    assignedEmpId !== creatorId &&
    (!before || prevAssignedEmp !== assignedEmpId)
  ) {
    events.push({
      eventId: `vis_assign_${visitId}_${assignedEmpId}`,
      eventType: 'visit_assigned',
      activityType: 'visit',
      recipientMode: 'direct_user',
      directRecipientId: assignedEmpId,
      companyId,
      staffId: creatorId,
      staffName: String(after.assignedByName || after.actorName || 'Admin'),
      entityType: 'visit',
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: String(after.notes || ''),
      status: String(after.visitStatus || 'scheduled'),
    });
  }

  const checkedInNow =
    (!before && after.visitStatus === 'checked_in') ||
    (before?.visitStatus === 'pending_upload' && after.visitStatus === 'checked_in');
  const createdOther =
    !before &&
    after.visitStatus !== 'checked_in' &&
    after.visitStatus !== 'completed' &&
    !(assignedEmpId && creatorId && assignedEmpId !== creatorId && after.visitStatus === 'scheduled');
  const createdCompleted = !before && after.visitStatus === 'completed';
  const completedNow =
    before !== undefined &&
    before?.visitStatus !== 'completed' &&
    after.visitStatus === 'completed';
  const cancelledNow =
    before?.visitStatus !== 'cancelled' && after.visitStatus === 'cancelled';
  const verificationChanged = Boolean(
    before && before.verificationStatus !== after.verificationStatus,
  );

  const checkInSelfieUploadedNow = Boolean(
    before &&
      !String(before.selfieStoragePath || '').trim() &&
      String(after.selfieStoragePath || '').trim().length > 0,
  );
  const checkOutSelfieUploadedNow = Boolean(
    before &&
      !String(before.checkOutSelfieStoragePath || '').trim() &&
      String(after.checkOutSelfieStoragePath || '').trim().length > 0,
  );
  const checkInLocationCapturedNow = Boolean(
    before && !hasCoords(before) && hasCoords(after),
  );
  const checkOutLocationCapturedNow = Boolean(
    before && !hasCheckoutCoords(before) && hasCheckoutCoords(after),
  );

  const notesChanged = Boolean(
    before &&
      !completedNow &&
      !checkedInNow &&
      !verificationChanged &&
      before.notes !== after.notes,
  );
  const statusChanged = Boolean(
    before &&
      !completedNow &&
      !checkedInNow &&
      !cancelledNow &&
      before.visitStatus !== after.visitStatus,
  );
  const detailsEdited = Boolean(
    before &&
      !verificationChanged &&
      !completedNow &&
      !checkedInNow &&
      !cancelledNow &&
      !checkInSelfieUploadedNow &&
      !checkOutSelfieUploadedNow &&
      !checkInLocationCapturedNow &&
      !checkOutLocationCapturedNow &&
      !notesChanged &&
      !statusChanged &&
      (before.businessName !== after.businessName ||
        before.clientName !== after.clientName ||
        before.checkOutTime !== after.checkOutTime),
  );

  if (
    createdOther ||
    createdCompleted ||
    checkedInNow ||
    completedNow ||
    cancelledNow ||
    statusChanged ||
    notesChanged ||
    detailsEdited
  ) {
    let eventType = 'visit_updated';
    if (completedNow || createdCompleted) eventType = 'visit_completed';
    else if (checkedInNow) eventType = 'visit_checked_in';
    else if (cancelledNow) eventType = 'visit_cancelled';
    else if (createdOther) eventType = 'visit_created';
    else if (statusChanged) eventType = 'visit_status_changed';
    else if (notesChanged) eventType = 'visit_notes_added';

    const sig =
      completedNow || createdCompleted
        ? 'complete'
        : checkedInNow
          ? 'checkin'
          : cancelledNow
            ? 'cancel'
            : createdOther
              ? 'create'
              : shortHash(
                  `${eventType}|${String(after.visitStatus || '')}|${String(after.notes || '')}|${String(after.checkOutTime || '')}`,
                );

    events.push({
      eventId: `vis_${visitId}_${sig}`,
      eventType,
      activityType: 'visit',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      staffName,
      entityType: 'visit',
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      status: String(after.visitStatus || ''),
      note: String(after.notes || ''),
      eventTeamId: String(after.teamId || ''),
      eventManagerId: String(after.managerId || ''),
    });
  }

  if (!completedNow && !checkedInNow && (checkInSelfieUploadedNow || checkOutSelfieUploadedNow)) {
    const phase = checkOutSelfieUploadedNow ? 'checkout' : 'checkin';
    events.push({
      eventId: `vis_selfie_${visitId}_${phase}`,
      eventType: 'visit_selfie_uploaded',
      activityType: 'visit_selfie',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      staffName,
      entityType: 'visit',
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: phase,
      eventTeamId: String(after.teamId || ''),
      eventManagerId: String(after.managerId || ''),
    });
  }

  if (
    !completedNow &&
    !checkedInNow &&
    !checkInSelfieUploadedNow &&
    !checkOutSelfieUploadedNow &&
    (checkInLocationCapturedNow || checkOutLocationCapturedNow)
  ) {
    const phase = checkOutLocationCapturedNow ? 'checkout' : 'checkin';
    const addr = String(
      (checkOutLocationCapturedNow
        ? after.checkOutAddress
        : after.reverseGeocodedAddress) || '',
    ).trim();
    events.push({
      eventId: `vis_loc_${visitId}_${phase}`,
      eventType: 'visit_location_captured',
      activityType: 'visit_location',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      staffName,
      entityType: 'visit',
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: addr || phase,
      eventTeamId: String(after.teamId || ''),
      eventManagerId: String(after.managerId || ''),
    });
  }

  if (
    verificationChanged &&
    (after.verificationStatus === 'approved' || after.verificationStatus === 'rejected')
  ) {
    const approved = after.verificationStatus === 'approved';
    events.push({
      eventId: `visit_review_${visitId}_${String(after.verificationStatus)}`,
      eventType: approved ? 'visit_approved' : 'visit_rejected',
      activityType: 'visit_review',
      recipientMode: 'direct_user',
      directRecipientId: staffId,
      companyId,
      staffId,
      staffName,
      entityType: 'visit',
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: String(after.reviewNote || ''),
      status: String(after.verificationStatus || ''),
    });
  }

  return events;
}

export function classifyMeetingChange(meetingId, before, after, docPath = '') {
  if (!after) return [];
  const companyId = extractCompanyId(after, docPath);
  const ownerUserId = String(after.userId || '').trim();
  const assigneeId = String(after.assignedToUserId || ownerUserId).trim();
  const staffId = ownerUserId || assigneeId;
  if (!companyId || !staffId) return [];

  const clientName = String(after.clientName || 'Client');
  const businessName = String(after.businessName || '');
  const purpose = String(after.purpose || 'Meeting');
  const isVisitEntry = String(after.meetingType || '').includes('visit');
  const events = [];

  const prevAssignee = String(before?.assignedToUserId || '');
  if (assigneeId && assigneeId !== ownerUserId && (!before || prevAssignee !== assigneeId)) {
    events.push({
      eventId: `assign_${meetingId}_${assigneeId}`,
      eventType: isVisitEntry ? 'visit_assigned' : 'meeting_assigned',
      activityType: isVisitEntry ? 'visit_assignment' : 'meeting_assignment',
      recipientMode: 'direct_user',
      directRecipientId: assigneeId,
      companyId,
      staffId,
      staffName: String(after.employeeName || after.actorName || ''),
      entityType: 'meeting',
      entityId: meetingId,
      meetingId,
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: purpose,
    });
  }

  // Skip auto-generated meeting completion shadows triggered by Visit Check-Out / Instant Visit
  const statusNoteStr = String(after.statusNote || '');
  if (
    after.status === 'completed' &&
    (statusNoteStr === 'Instant visit recorded on-site' ||
      statusNoteStr.startsWith('Checked out after'))
  ) {
    return events;
  }

  const statusChanged = Boolean(before && before.status !== after.status);
  const scheduleChanged = Boolean(
    before &&
      (before.meetingDate !== after.meetingDate ||
        before.startTime !== after.startTime),
  );
  const notesChanged = Boolean(
    before &&
      !statusChanged &&
      (before.meetingDescription !== after.meetingDescription ||
        before.statusNote !== after.statusNote),
  );
  const attachmentsAdded = Boolean(
    before &&
      Array.isArray(after.attachments) &&
      after.attachments.length >
        (Array.isArray(before.attachments) ? before.attachments.length : 0),
  );
  const detailsEdited = Boolean(
    before &&
      !statusChanged &&
      !scheduleChanged &&
      !notesChanged &&
      !attachmentsAdded &&
      (before.purpose !== after.purpose ||
        before.location !== after.location ||
        before.priority !== after.priority ||
        before.endTime !== after.endTime ||
        before.clientName !== after.clientName),
  );

  if (attachmentsAdded) {
    const count = after.attachments.length;
    events.push({
      eventId: `mtg_attach_${meetingId}_${count}`,
      eventType: 'attachment_added',
      activityType: 'meeting_attachment',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      staffName: String(after.employeeName || after.actorName || ''),
      entityType: 'meeting',
      entityId: meetingId,
      meetingId,
      clientId: String(after.clientId || ''),
      clientName,
      businessName,
      note: `Attachment #${count}`,
      eventTeamId: String(after.teamId || ''),
      eventManagerId: String(after.managerId || ''),
    });
  }

  if (before && !statusChanged && !scheduleChanged && !notesChanged && !detailsEdited) {
    return events;
  }

  let eventType;
  if (!before) {
    eventType = isVisitEntry ? 'visit_created' : 'meeting_created';
  } else if (after.status === 'cancelled' && statusChanged) {
    eventType = isVisitEntry ? 'visit_cancelled' : 'meeting_cancelled';
  } else if (
    (after.status === 'rescheduled' && statusChanged) ||
    (scheduleChanged && after.status !== 'cancelled')
  ) {
    eventType = isVisitEntry ? 'visit_rescheduled' : 'meeting_rescheduled';
  } else if (after.status === 'completed' && statusChanged) {
    eventType = isVisitEntry ? 'visit_completed' : 'meeting_completed';
  } else if (
    statusChanged &&
    ['on_the_way', 'reached_location', 'meeting_started'].includes(
      String(after.status || ''),
    )
  ) {
    eventType = isVisitEntry ? 'visit_started' : 'meeting_started';
  } else if (statusChanged && after.status === 'confirmed') {
    eventType = isVisitEntry ? 'visit_accepted' : 'meeting_accepted';
  } else if (statusChanged) {
    eventType = isVisitEntry ? 'visit_status_changed' : 'meeting_status_changed';
  } else if (notesChanged) {
    eventType = isVisitEntry ? 'visit_notes_added' : 'meeting_notes_added';
  } else {
    eventType = isVisitEntry ? 'visit_updated' : 'meeting_updated';
  }

  const sig = !before
    ? 'create'
    : shortHash(
        `${eventType}|${String(after.status || '')}|${String(after.meetingDate || '')}|${String(after.startTime || '')}|${String(after.purpose || '')}|${String(after.statusNote || '')}|${String(after.meetingDescription || '')}`,
      );

  events.push({
    eventId: `mtg_${meetingId}_${sig}`,
    eventType,
    activityType: isVisitEntry ? 'visit_schedule' : 'meeting',
    recipientMode: 'staff_head_or_admin',
    companyId,
    staffId,
    staffName: String(after.employeeName || after.actorName || ''),
    entityType: isVisitEntry ? 'visit' : 'meeting',
    entityId: meetingId,
    meetingId,
    visitId: after.activeVisitId ? String(after.activeVisitId) : '',
    clientId: String(after.clientId || ''),
    clientName,
    businessName,
    status: String(after.status || ''),
    note: String(after.statusNote || after.meetingDescription || purpose),
    eventTeamId: String(after.teamId || ''),
    eventManagerId: String(after.managerId || ''),
  });

  return events;
}

export function classifyFollowupChange(followupId, before, after, docPath = '') {
  if (!after) return [];
  const ownerId = String(after.userId || '').trim();
  const assigneeId = String(after.assignedToUserId || ownerId).trim();
  const staffId = ownerId || assigneeId;
  const companyId = extractCompanyId(after, docPath);
  if (!staffId || !companyId) return [];

  const events = [];
  const prevAssignee = String(before?.assignedToUserId || '').trim();
  if (
    assigneeId &&
    ownerId &&
    assigneeId !== ownerId &&
    (!before || prevAssignee !== assigneeId)
  ) {
    events.push({
      eventId: `fup_assign_${followupId}_${assigneeId}`,
      eventType: 'followup_assigned',
      activityType: 'followup',
      recipientMode: 'direct_user',
      directRecipientId: assigneeId,
      companyId,
      staffId: ownerId,
      staffName: String(after.assignedByName || after.actorName || 'Admin'),
      entityType: 'followup',
      entityId: followupId,
      followUpId: followupId,
      meetingId: String(after.meetingId || ''),
      clientId: String(after.clientId || ''),
      clientName: String(after.clientName || 'Client'),
      businessName: String(after.businessName || ''),
      status: String(after.status || 'scheduled'),
      note: String(after.description || ''),
    });
  }

  const statusChanged = Boolean(before && before.status !== after.status);
  const scheduleChanged = Boolean(
    before &&
      (before.followupDate !== after.followupDate ||
        before.followupTime !== after.followupTime),
  );
  const notesChanged = Boolean(
    before && !statusChanged && before.description !== after.description,
  );
  const outcomeChanged = Boolean(
    before &&
      (before.outcome !== after.outcome ||
        before.isUnsuccessful !== after.isUnsuccessful),
  );

  if (before && !statusChanged && !scheduleChanged && !notesChanged && !outcomeChanged) {
    return events;
  }

  let eventType;
  if (!before) {
    if (assigneeId && ownerId && assigneeId !== ownerId) {
      return events;
    }
    eventType = String(after.meetingId || '').trim()
      ? 'next_followup_created'
      : 'followup_created';
  } else if (after.isUnsuccessful === true || after.outcome === 'unsuccessful') {
    eventType = 'followup_unsuccessful';
  } else if (outcomeChanged) {
    eventType = 'followup_outcome_recorded';
  } else if (after.status === 'cancelled' && statusChanged) {
    eventType = 'followup_cancelled';
  } else if (after.status === 'completed' && statusChanged) {
    eventType = 'followup_completed';
  } else if (
    (after.status === 'rescheduled' && statusChanged) ||
    scheduleChanged
  ) {
    eventType = 'followup_rescheduled';
  } else if (statusChanged) {
    eventType = 'followup_status_changed';
  } else if (notesChanged) {
    eventType = 'followup_notes_added';
  } else {
    eventType = 'followup_updated';
  }

  const sig = !before
    ? 'create'
    : shortHash(
        `${eventType}|${String(after.status || '')}|${String(after.followupDate || '')}|${String(after.followupTime || '')}|${String(after.description || '')}|${String(after.outcome || '')}`,
      );

  events.push({
    eventId: `fup_${followupId}_${sig}`,
    eventType,
    activityType: 'followup',
    recipientMode: 'staff_head_or_admin',
    companyId,
    staffId: assigneeId || staffId,
    staffName: String(after.employeeName || after.actorName || ''),
    entityType: 'followup',
    entityId: followupId,
    followUpId: followupId,
    meetingId: String(after.meetingId || ''),
    clientId: String(after.clientId || ''),
    clientName: String(after.clientName || 'Client'),
    businessName: String(after.businessName || ''),
    status: String(after.status || ''),
    note: String(after.outcome || after.description || ''),
    eventTeamId: String(after.teamId || ''),
    eventManagerId: String(after.managerId || ''),
  });

  return events;
}

export function classifyClientChange(clientId, before, after, docPath = '') {
  if (!after) return [];
  const staffId = String(after.userId || after.assignedToUserId || '').trim();
  const companyId = extractCompanyId(after, docPath);
  if (!staffId || !companyId) return [];

  const isCreate = !before;
  const changed = Boolean(
    before &&
      (before.name !== after.name ||
        before.businessName !== after.businessName ||
        before.mobile !== after.mobile ||
        before.address !== after.address ||
        before.notes !== after.notes),
  );
  if (!isCreate && !changed) return [];

  const sig = isCreate
    ? 'create'
    : shortHash(
        `${String(after.name || '')}|${String(after.businessName || '')}|${String(after.mobile || '')}|${String(after.notes || '')}`,
      );

  return [
    {
      eventId: `cli_${clientId}_${sig}`,
      eventType: isCreate ? 'client_created' : 'client_updated',
      activityType: 'client',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      entityType: 'client',
      entityId: clientId,
      clientId,
      clientName: String(after.name || 'Client'),
      businessName: String(after.businessName || ''),
      eventTeamId: String(after.teamId || ''),
    },
  ];
}

export function classifyCalendarChange(invitationId, before, after) {
  if (!after) return [];
  if (after.status !== 'sent' || before?.status === 'sent') return [];
  const staffId = String(after.userId || '').trim();
  const companyId = String(after.companyId || after.organizationId || '').trim();
  if (!staffId || !companyId) return [];

  return [
    {
      eventId: `calinv_${invitationId}_sent`,
      eventType: 'calendar_invitation_sent',
      activityType: 'calendar_invitation',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      entityType: 'meeting',
      entityId: String(after.meetingId || invitationId),
      meetingId: String(after.meetingId || ''),
      clientName: String(after.recipientName || after.recipientEmail || 'Client'),
    },
  ];
}
