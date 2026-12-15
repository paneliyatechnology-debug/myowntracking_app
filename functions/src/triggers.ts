import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";
import * as logger from "firebase-functions/logger";
import { createHash } from "crypto";
import {
  sendStaffActivityNotification,
  StaffActivityEventType,
} from "./notifications";
import { sendNotificationToUser } from "./services/fcmService";

function shortHash(input: string): string {
  return createHash("sha256").update(input).digest("hex").slice(0, 12);
}

function hasCoords(doc: admin.firestore.DocumentData | undefined): boolean {
  if (!doc) return false;
  return (
    typeof doc.latitude === "number" &&
    typeof doc.longitude === "number" &&
    (doc.latitude !== 0 || doc.longitude !== 0)
  );
}

function hasCheckoutCoords(
  doc: admin.firestore.DocumentData | undefined
): boolean {
  if (!doc) return false;
  return (
    typeof doc.checkOutLatitude === "number" &&
    typeof doc.checkOutLongitude === "number" &&
    (doc.checkOutLatitude !== 0 || doc.checkOutLongitude !== 0)
  );
}

async function handleMeetingWrite(
  meetingId: string,
  companyParam: string | undefined,
  before: admin.firestore.DocumentData | undefined,
  after: admin.firestore.DocumentData | undefined
): Promise<void> {
  const db = admin.firestore();
  const nowIso = new Date().toISOString();

  try {
    if (!after || after.status === "cancelled" || after.status === "completed") {
      const remsSnap = await db
        .collection("reminders")
        .where("meetingId", "==", meetingId)
        .get();
      const batch = db.batch();
      remsSnap.docs.forEach((doc) => {
        if (doc.data().status === "scheduled") {
          batch.update(doc.ref, { status: "cancelled", updatedAt: nowIso });
        }
      });
      await batch.commit();
    }

    if (!after) return;

    const ownerUserId = String(after.userId || "");
    const assigneeId = String(after.assignedToUserId || ownerUserId);
    const organizationId = String(
      companyParam || after.companyId || after.organizationId || ""
    ).trim();
    const clientName = String(after.clientName || "Client");
    const businessName = String(after.businessName || "");
    const shopOrClient = businessName || clientName;
    const purpose = String(after.purpose || "Meeting");
    const isVisitEntry = String(after.meetingType || "").includes("visit");

    // Sync reminder schedule records cleanly
    const reminders = Array.isArray(after.reminders) ? after.reminders : [];
    for (const rem of reminders) {
      const remId = String(rem.id || "default");
      const docRef = db.collection("reminders").doc(`${meetingId}_${remId}`);
      const cancelled =
        after.reminderEnabled === false ||
        after.status === "completed" ||
        after.status === "cancelled" ||
        rem.cancelled === true;

      await docRef.set(
        {
          id: `${meetingId}_${remId}`,
          userId: assigneeId,
          organizationId,
          companyId: organizationId,
          meetingId,
          scheduledAt: rem.snoozedUntil || rem.reminderDateTime || nowIso,
          timezone: String(after.timezone || "Asia/Kolkata"),
          status: cancelled
            ? "cancelled"
            : rem.triggered === true
            ? "sent"
            : "scheduled",
          notificationType: isVisitEntry ? "visit_reminder" : "meeting_reminder",
          deliveredAt: rem.triggered === true ? nowIso : null,
          retryCount: Number(rem.deliveryAttempts || 0),
          updatedAt: nowIso,
        },
        { merge: true }
      );
    }

    // 1. Direct assignment push to assigned staff (when assigned by another user)
    const prevAssignee = String(before?.assignedToUserId || "");
    if (
      assigneeId &&
      assigneeId !== ownerUserId &&
      (!before || prevAssignee !== assigneeId)
    ) {
      await sendNotificationToUser({
        userId: assigneeId,
        title: isVisitEntry
          ? `New Visit Assigned: ${shopOrClient}`
          : `New Meeting Assigned: ${shopOrClient}`,
        body: `${purpose} at ${String(after.startTime || "")}`,
        channelId: isVisitEntry ? "smartmeet_visits" : "smartmeet_meetings",
        data: {
          eventId: `assign_${meetingId}_${assigneeId}`,
          eventType: isVisitEntry ? "visit_reminder" : "meeting_assigned",
          type: isVisitEntry ? "visit_reminder" : "new_meeting_assigned",
          meetingId,
          clientId: String(after.clientId || ""),
          navigationRoute: `/meetings/${meetingId}`,
          action: "open_meeting",
        },
        expectedOrganizationId: organizationId || undefined,
        notificationId: `assign_${meetingId}_${assigneeId}`,
        persistNotification: true,
      });
    }

    // Skip auto-generated meeting completion shadows triggered by Visit Check-Out / Instant Visit
    const statusNoteStr = String(after.statusNote || "");
    if (
      after.status === "completed" &&
      (statusNoteStr === "Instant visit recorded on-site" ||
        statusNoteStr.startsWith("Checked out after"))
    ) {
      return;
    }

    const actorId = ownerUserId || assigneeId;
    if (!actorId || !organizationId) return;

    const statusChanged = Boolean(before && before.status !== after.status);
    const scheduleChanged = Boolean(
      before &&
        (before.meetingDate !== after.meetingDate ||
          before.startTime !== after.startTime)
    );
    const notesChanged = Boolean(
      before &&
        !statusChanged &&
        (before.meetingDescription !== after.meetingDescription ||
          before.statusNote !== after.statusNote)
    );
    const attachmentsAdded = Boolean(
      before &&
        Array.isArray(after.attachments) &&
        after.attachments.length >
          (Array.isArray(before.attachments) ? before.attachments.length : 0)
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
          before.clientName !== after.clientName)
    );

    if (attachmentsAdded) {
      const count = (after.attachments as unknown[]).length;
      await sendStaffActivityNotification(db, {
        eventId: `mtg_attach_${meetingId}_${count}`,
        eventType: "attachment_added",
        activityType: "meeting_attachment",
        companyId: organizationId,
        staffId: actorId,
        staffName: String(after.employeeName || after.actorName || ""),
        entityType: "meeting",
        entityId: meetingId,
        meetingId,
        clientId: String(after.clientId || ""),
        clientName,
        businessName,
        note: `Attachment #${count}`,
        eventTeamId: String(after.teamId || ""),
        eventManagerId: String(after.managerId || ""),
      });
    }

    if (
      before &&
      !statusChanged &&
      !scheduleChanged &&
      !notesChanged &&
      !detailsEdited
    ) {
      return;
    }

    let eventType: StaffActivityEventType;
    if (!before) {
      eventType = isVisitEntry ? "visit_created" : "meeting_created";
    } else if (after.status === "cancelled" && statusChanged) {
      eventType = isVisitEntry ? "visit_cancelled" : "meeting_cancelled";
    } else if (
      (after.status === "rescheduled" && statusChanged) ||
      (scheduleChanged && after.status !== "cancelled")
    ) {
      eventType = isVisitEntry ? "visit_rescheduled" : "meeting_rescheduled";
    } else if (after.status === "completed" && statusChanged) {
      eventType = isVisitEntry ? "visit_completed" : "meeting_completed";
    } else if (
      statusChanged &&
      ["on_the_way", "reached_location", "meeting_started"].includes(
        String(after.status || "")
      )
    ) {
      eventType = isVisitEntry ? "visit_started" : "meeting_started";
    } else if (statusChanged && after.status === "confirmed") {
      eventType = isVisitEntry ? "visit_accepted" : "meeting_accepted";
    } else if (statusChanged) {
      eventType = isVisitEntry ? "visit_status_changed" : "meeting_status_changed";
    } else if (notesChanged) {
      eventType = isVisitEntry ? "visit_notes_added" : "meeting_notes_added";
    } else {
      eventType = isVisitEntry ? "visit_updated" : "meeting_updated";
    }

    const sig = !before
      ? "create"
      : shortHash(
          `${eventType}|${String(after.status || "")}|${String(after.meetingDate || "")}|${String(after.startTime || "")}|${String(after.purpose || "")}|${String(after.statusNote || "")}|${String(after.meetingDescription || "")}`
        );

    await sendStaffActivityNotification(db, {
      eventId: `mtg_${meetingId}_${sig}`,
      eventType,
      activityType: isVisitEntry ? "visit_schedule" : "meeting",
      companyId: organizationId,
      staffId: actorId,
      staffName: String(after.employeeName || after.actorName || ""),
      entityType: isVisitEntry ? "visit" : "meeting",
      entityId: meetingId,
      meetingId,
      visitId: after.activeVisitId ? String(after.activeVisitId) : undefined,
      clientId: String(after.clientId || ""),
      clientName,
      businessName,
      status: String(after.status || ""),
      note: String(after.statusNote || after.meetingDescription || purpose),
      eventTeamId: String(after.teamId || ""),
      eventManagerId: String(after.managerId || ""),
    });
  } catch (err) {
    logger.error("handleMeetingWrite error", { meetingId, error: String(err) });
  }
}

export const onMeetingWritten = onDocumentWritten(
  "meetings/{meetingId}",
  async (event) => {
    await handleMeetingWrite(
      event.params.meetingId,
      undefined,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

export const onCompanyMeetingWritten = onDocumentWritten(
  "companies/{companyId}/meetings/{meetingId}",
  async (event) => {
    await handleMeetingWrite(
      event.params.meetingId,
      event.params.companyId,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

async function handleFollowupWrite(
  followupId: string,
  companyParam: string | undefined,
  before: admin.firestore.DocumentData | undefined,
  after: admin.firestore.DocumentData | undefined
): Promise<void> {
  const db = admin.firestore();
  const remRef = db.collection("reminders").doc(`fup_${followupId}`);
  const nowIso = new Date().toISOString();

  if (!after) {
    await remRef.set(
      { status: "cancelled", updatedAt: nowIso },
      { merge: true }
    );
    return;
  }

  const organizationId = String(
    companyParam || after.companyId || after.organizationId || ""
  ).trim();
  const active = ["pending", "scheduled", "rescheduled"].includes(
    String(after.status || "")
  );
  await remRef.set(
    {
      id: `fup_${followupId}`,
      userId: String(after.userId || ""),
      organizationId,
      companyId: organizationId,
      meetingId: String(after.meetingId || ""),
      followupId,
      scheduledAt: after.reminderDateTime || after.followupDate || nowIso,
      timezone: String(after.timezone || "Asia/Kolkata"),
      status: !active
        ? "cancelled"
        : after.reminderDispatched === true
        ? "sent"
        : "scheduled",
      notificationType: "followup_reminder",
      deliveredAt: after.reminderDispatched === true ? nowIso : null,
      retryCount: 0,
      updatedAt: nowIso,
    },
    { merge: true }
  );

  const actorId = String(after.userId || "").trim();
  if (!actorId || !organizationId) return;

  const statusChanged = Boolean(before && before.status !== after.status);
  const scheduleChanged = Boolean(
    before &&
      (before.followupDate !== after.followupDate ||
        before.followupTime !== after.followupTime)
  );
  const notesChanged = Boolean(
    before && !statusChanged && before.description !== after.description
  );
  const outcomeChanged = Boolean(
    before &&
      (before.outcome !== after.outcome ||
        before.isUnsuccessful !== after.isUnsuccessful)
  );

  if (
    before &&
    !statusChanged &&
    !scheduleChanged &&
    !notesChanged &&
    !outcomeChanged
  ) {
    return;
  }

  let eventType: StaffActivityEventType;
  if (!before) {
    eventType = String(after.meetingId || "").trim()
      ? "next_followup_created"
      : "followup_created";
  } else if (after.isUnsuccessful === true || after.outcome === "unsuccessful") {
    eventType = "followup_unsuccessful";
  } else if (outcomeChanged) {
    eventType = "followup_outcome_recorded";
  } else if (after.status === "completed" && statusChanged) {
    eventType = "followup_completed";
  } else if (
    (after.status === "rescheduled" && statusChanged) ||
    scheduleChanged
  ) {
    eventType = "followup_rescheduled";
  } else if (statusChanged) {
    eventType = "followup_status_changed";
  } else if (notesChanged) {
    eventType = "followup_notes_added";
  } else {
    eventType = "followup_updated";
  }

  const sig = !before
    ? "create"
    : shortHash(
        `${eventType}|${String(after.status || "")}|${String(after.followupDate || "")}|${String(after.followupTime || "")}|${String(after.description || "")}|${String(after.outcome || "")}`
      );

  await sendStaffActivityNotification(db, {
    eventId: `fup_${followupId}_${sig}`,
    eventType,
    activityType: "followup",
    companyId: organizationId,
    staffId: actorId,
    staffName: String(after.employeeName || after.actorName || ""),
    entityType: "followup",
    entityId: followupId,
    followUpId: followupId,
    meetingId: String(after.meetingId || ""),
    clientId: String(after.clientId || ""),
    clientName: String(after.clientName || "Client"),
    businessName: String(after.businessName || ""),
    status: String(after.status || ""),
    note: String(after.outcome || after.description || ""),
    eventTeamId: String(after.teamId || ""),
    eventManagerId: String(after.managerId || ""),
  });
}

export const onFollowupWritten = onDocumentWritten(
  "followups/{followupId}",
  async (event) => {
    await handleFollowupWrite(
      event.params.followupId,
      undefined,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

export const onCompanyFollowupWritten = onDocumentWritten(
  "companies/{companyId}/followups/{followupId}",
  async (event) => {
    await handleFollowupWrite(
      event.params.followupId,
      event.params.companyId,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

async function handleVisitWrite(
  visitId: string,
  companyParam: string | undefined,
  before: admin.firestore.DocumentData | undefined,
  after: admin.firestore.DocumentData | undefined
): Promise<void> {
  const db = admin.firestore();
  if (!after) return;

  const userId = String(after.userId || after.employeeId || "").trim();
  const organizationId = String(
    companyParam || after.companyId || after.organizationId || ""
  ).trim();
  if (!userId || !organizationId) return;

  const clientName = String(after.clientName || "Client");
  const businessName = String(after.businessName || "");
  const shopOrClient = businessName || clientName;
  const staffName = String(after.employeeName || "");

  const checkedInNow =
    (!before && after.visitStatus === "checked_in") ||
    (before?.visitStatus === "pending_upload" &&
      after.visitStatus === "checked_in");
  const createdOther = !before && after.visitStatus !== "checked_in" && after.visitStatus !== "completed";
  const completedNow =
    before?.visitStatus !== "completed" && after.visitStatus === "completed";
  const cancelledNow =
    before?.visitStatus !== "cancelled" && after.visitStatus === "cancelled";
  const verificationChanged = Boolean(
    before && before.verificationStatus !== after.verificationStatus
  );

  const checkInSelfieUploadedNow = Boolean(
    before &&
      !String(before.selfieStoragePath || "").trim() &&
      String(after.selfieStoragePath || "").trim().length > 0
  );
  const checkOutSelfieUploadedNow = Boolean(
    before &&
      !String(before.checkOutSelfieStoragePath || "").trim() &&
      String(after.checkOutSelfieStoragePath || "").trim().length > 0
  );

  const checkInLocationCapturedNow = Boolean(
    before && !hasCoords(before) && hasCoords(after)
  );
  const checkOutLocationCapturedNow = Boolean(
    before && !hasCheckoutCoords(before) && hasCheckoutCoords(after)
  );

  const notesChanged = Boolean(
    before &&
      !completedNow &&
      !checkedInNow &&
      !verificationChanged &&
      before.notes !== after.notes
  );
  const statusChanged = Boolean(
    before &&
      !completedNow &&
      !checkedInNow &&
      !cancelledNow &&
      before.visitStatus !== after.visitStatus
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
        before.checkOutTime !== after.checkOutTime)
  );

  // Main visit lifecycle event
  if (createdOther || checkedInNow || completedNow || cancelledNow || statusChanged || notesChanged || detailsEdited) {
    let eventType: StaffActivityEventType;
    if (completedNow) {
      eventType = "visit_completed";
    } else if (checkedInNow) {
      eventType = "visit_checked_in";
    } else if (cancelledNow) {
      eventType = "visit_cancelled";
    } else if (createdOther) {
      eventType = "visit_created";
    } else if (statusChanged) {
      eventType = "visit_status_changed";
    } else if (notesChanged) {
      eventType = "visit_notes_added";
    } else {
      eventType = "visit_updated";
    }

    const sig = completedNow
      ? "complete"
      : checkedInNow
      ? "checkin"
      : cancelledNow
      ? "cancel"
      : createdOther
      ? "create"
      : shortHash(
          `${eventType}|${String(after.visitStatus || "")}|${String(after.notes || "")}|${String(after.checkOutTime || "")}`
        );

    await sendStaffActivityNotification(db, {
      eventId: `vis_${visitId}_${sig}`,
      eventType,
      activityType: "visit",
      companyId: organizationId,
      staffId: userId,
      staffName,
      entityType: "visit",
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ""),
      clientId: String(after.clientId || ""),
      clientName,
      businessName,
      status: String(after.visitStatus || ""),
      note: String(after.notes || ""),
      eventTeamId: String(after.teamId || ""),
      eventManagerId: String(after.managerId || ""),
    });
  }

  // Selfie upload event (separate write or check-in/check-out photo upload)
  if (checkInSelfieUploadedNow || checkOutSelfieUploadedNow) {
    const phase = checkOutSelfieUploadedNow ? "checkout" : "checkin";
    await sendStaffActivityNotification(db, {
      eventId: `vis_selfie_${visitId}_${phase}`,
      eventType: "visit_selfie_uploaded",
      activityType: "visit_selfie",
      companyId: organizationId,
      staffId: userId,
      staffName,
      entityType: "visit",
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ""),
      clientId: String(after.clientId || ""),
      clientName,
      businessName,
      note: phase,
      eventTeamId: String(after.teamId || ""),
      eventManagerId: String(after.managerId || ""),
    });
  }

  // GPS location capture event
  if (checkInLocationCapturedNow || checkOutLocationCapturedNow) {
    const phase = checkOutLocationCapturedNow ? "checkout" : "checkin";
    const addr = String(
      (checkOutLocationCapturedNow
        ? after.checkOutAddress
        : after.reverseGeocodedAddress) || ""
    ).trim();
    await sendStaffActivityNotification(db, {
      eventId: `vis_loc_${visitId}_${phase}`,
      eventType: "visit_location_captured",
      activityType: "visit_location",
      companyId: organizationId,
      staffId: userId,
      staffName,
      entityType: "visit",
      entityId: visitId,
      visitId,
      meetingId: String(after.meetingId || ""),
      clientId: String(after.clientId || ""),
      clientName,
      businessName,
      note: addr || phase,
      eventTeamId: String(after.teamId || ""),
      eventManagerId: String(after.managerId || ""),
    });
  }

  // Manager/Admin review feedback back to the Staff member
  if (
    verificationChanged &&
    (after.verificationStatus === "approved" ||
      after.verificationStatus === "rejected")
  ) {
    const approved = after.verificationStatus === "approved";
    const type = approved ? "visit_approved" : "visit_rejected";
    await sendNotificationToUser({
      userId,
      title: approved
        ? `Visit Approved: ${shopOrClient}`
        : `Visit Rejected: ${shopOrClient}`,
      body:
        String(after.reviewNote || "").trim() ||
        (approved
          ? "Your manager approved this visit."
          : "Your manager rejected this visit. Tap to inspect details."),
      channelId: "smartmeet_visits",
      data: {
        eventId: `visit_review_${visitId}_${String(after.verificationStatus)}`,
        eventType: type,
        type,
        visitId,
        meetingId: String(after.meetingId || ""),
        clientId: String(after.clientId || ""),
        navigationRoute: `/visits/${visitId}`,
        action: "open_visit",
      },
      expectedOrganizationId: organizationId,
      notificationId: `visit_review_${visitId}_${String(after.verificationStatus)}`,
      persistNotification: true,
    });
  }
}

export const onVisitWritten = onDocumentWritten(
  "visits/{visitId}",
  async (event) => {
    await handleVisitWrite(
      event.params.visitId,
      undefined,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

export const onCompanyVisitWritten = onDocumentWritten(
  "companies/{companyId}/visits/{visitId}",
  async (event) => {
    await handleVisitWrite(
      event.params.visitId,
      event.params.companyId,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

async function handleClientWrite(
  clientId: string,
  companyParam: string | undefined,
  before: admin.firestore.DocumentData | undefined,
  after: admin.firestore.DocumentData | undefined
): Promise<void> {
  if (!after) return;
  const db = admin.firestore();
  const actorId = String(after.userId || after.assignedToUserId || "").trim();
  const organizationId = String(
    companyParam || after.companyId || after.organizationId || ""
  ).trim();
  if (!actorId || !organizationId) return;

  const isCreate = !before;
  const changed = Boolean(
    before &&
      (before.name !== after.name ||
        before.businessName !== after.businessName ||
        before.mobile !== after.mobile ||
        before.address !== after.address ||
        before.notes !== after.notes)
  );
  if (!isCreate && !changed) return;

  const sig = isCreate
    ? "create"
    : shortHash(
        `${String(after.name || "")}|${String(after.businessName || "")}|${String(after.mobile || "")}|${String(after.notes || "")}`
      );

  await sendStaffActivityNotification(db, {
    eventId: `cli_${clientId}_${sig}`,
    eventType: isCreate ? "client_created" : "client_updated",
    activityType: "client",
    companyId: organizationId,
    staffId: actorId,
    entityType: "client",
    entityId: clientId,
    clientId,
    clientName: String(after.name || "Client"),
    businessName: String(after.businessName || ""),
    eventTeamId: String(after.teamId || ""),
  });
}

export const onClientWritten = onDocumentWritten(
  "clients/{clientId}",
  async (event) => {
    await handleClientWrite(
      event.params.clientId,
      undefined,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

export const onCompanyClientWritten = onDocumentWritten(
  "companies/{companyId}/clients/{clientId}",
  async (event) => {
    await handleClientWrite(
      event.params.clientId,
      event.params.companyId,
      event.data?.before.data(),
      event.data?.after.data()
    );
  }
);

export const onCalendarInvitationWritten = onDocumentWritten(
  "calendar_invitations/{invitationId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!after) return;
    if (after.status !== "sent" || before?.status === "sent") return;

    const actorId = String(after.userId || "").trim();
    const organizationId = String(
      after.companyId || after.organizationId || ""
    ).trim();
    if (!actorId || !organizationId) return;

    await sendStaffActivityNotification(admin.firestore(), {
      eventId: `calinv_${event.params.invitationId}_sent`,
      eventType: "calendar_invitation_sent",
      activityType: "calendar_invitation",
      companyId: organizationId,
      staffId: actorId,
      entityType: "meeting",
      entityId: String(after.meetingId || event.params.invitationId),
      meetingId: String(after.meetingId || ""),
      clientName: String(after.recipientName || after.recipientEmail || "Client"),
    });
  }
);
