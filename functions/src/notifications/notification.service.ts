import * as admin from "firebase-admin";
import * as logger from "firebase-functions/logger";
import {
  dispatchToUserDevices,
  cleanupInvalidFcmTokens,
} from "./notification-dispatcher";
import { resolveStaffNotificationRecipient } from "./notification-recipient.service";
import { buildNotificationTemplate } from "./notification-templates";
import {
  DeliveryStatus,
  NotificationRecord,
  SendStaffActivityResult,
  StaffActivityInput,
} from "./notification.types";

export { resolveStaffNotificationRecipient, cleanupInvalidFcmTokens };

function isAlreadyExistsError(err: unknown): boolean {
  const code = (err as { code?: number | string })?.code;
  return code === 6 || code === "already-exists";
}

export async function createNotificationRecord(
  db: admin.firestore.Firestore,
  record: NotificationRecord
): Promise<{ created: boolean; primaryRef: admin.firestore.DocumentReference; mirrorRef?: admin.firestore.DocumentReference }> {
  const primaryRef = record.companyId
    ? db
        .collection("companies")
        .doc(record.companyId)
        .collection("notifications")
        .doc(record.id)
    : db.collection("notifications").doc(record.id);
  const mirrorRef = record.companyId
    ? db.collection("notifications").doc(record.id)
    : undefined;

  try {
    await primaryRef.create(record);
  } catch (err) {
    if (isAlreadyExistsError(err)) {
      return { created: false, primaryRef, mirrorRef };
    }
    throw err;
  }

  if (mirrorRef) {
    await mirrorRef.set(record, { merge: true });
  }
  return { created: true, primaryRef, mirrorRef };
}

async function queueRetryableFailure(
  db: admin.firestore.Firestore,
  input: StaffActivityInput,
  title: string,
  body: string,
  navigationRoute: string,
  failureReason: string
): Promise<boolean> {
  const retryRef = db
    .collection("companies")
    .doc(input.companyId)
    .collection("notifications_retry")
    .doc(input.eventId);
  const nowIso = new Date().toISOString();
  try {
    await retryRef.create({
      id: input.eventId,
      eventId: input.eventId,
      companyId: input.companyId,
      actorStaffId: input.staffId,
      actorStaffName: input.staffName || "Staff",
      eventType: input.eventType,
      activityType: input.activityType,
      entityType: input.entityType,
      entityId: input.entityId,
      visitId: input.visitId || null,
      meetingId: input.meetingId || null,
      followUpId: input.followUpId || null,
      clientId: input.clientId || null,
      title,
      body,
      navigationRoute,
      deliveryStatus: "unresolved_recipient",
      failureReason,
      retryable: true,
      retryCount: 0,
      createdAt: input.createdAt || nowIso,
      updatedAt: nowIso,
    });
    return true;
  } catch (err) {
    if (isAlreadyExistsError(err)) return false;
    throw err;
  }
}

async function resolveActorName(
  db: admin.firestore.Firestore,
  companyId: string,
  staffId: string,
  provided?: string
): Promise<string> {
  if (provided && provided.trim()) return provided.trim();
  const empSnap = await db
    .doc(`companies/${companyId}/employees/${staffId}`)
    .get();
  const empName = String(empSnap.data()?.name || "").trim();
  if (empName) return empName;
  const userSnap = await db.doc(`users/${staffId}`).get();
  const userName = String(userSnap.data()?.name || "").trim();
  return userName || "Staff";
}

/**
 * Centralized Staff Activity Notification entry point.
 * 1. Resolves staff name from trusted Firestore if missing.
 * 2. Resolves exact single recipient: Assigned Active Head -> Active Company Admin fallback.
 * 3. Logs & queues retryable record if unresolved.
 * 4. Creates atomic idempotent notification record (no duplicates on retries/dual-writes).
 * 5. Dispatches FCM push to all active devices of the resolved recipient.
 */
export async function sendStaffActivityNotification(
  db: admin.firestore.Firestore,
  input: StaffActivityInput
): Promise<SendStaffActivityResult> {
  const companyId = input.companyId.trim();
  const staffId = input.staffId.trim();
  const nowIso = input.createdAt || new Date().toISOString();

  const staffName = await resolveActorName(
    db,
    companyId,
    staffId,
    input.staffName
  );
  const enrichedInput: StaffActivityInput = { ...input, staffName };
  const template = buildNotificationTemplate(enrichedInput);

  const resolution = await resolveStaffNotificationRecipient(db, {
    companyId,
    staffId,
    eventTeamId: input.eventTeamId,
    eventManagerId: input.eventManagerId,
  });

  if (!resolution.recipientId) {
    // Check if the actor is the sole active admin performing their own action
    const actorEmpSnap = await db
      .doc(`companies/${companyId}/employees/${staffId}`)
      .get();
    const actorRole = String(actorEmpSnap.data()?.role || "").toLowerCase();
    const isSoleAdmin =
      ["super_admin", "superadmin", "admin", "owner"].includes(actorRole) &&
      actorEmpSnap.data()?.isActive !== false;

    if (isSoleAdmin) {
      logger.info("Skipped self-notification for sole active company admin", {
        eventId: input.eventId,
        companyId,
        staffId,
        eventType: input.eventType,
      });
      return {
        eventId: input.eventId,
        recipientId: null,
        resolutionReason: "unresolved",
        deliveryStatus: "self_actor_skipped",
        messageIds: [],
        invalidTokensRemoved: 0,
        duplicateSkipped: false,
        retryableQueued: false,
      };
    }

    logger.error("No active authorized Head or Company Admin resolved for staff activity", {
      eventId: input.eventId,
      companyId,
      staffId,
      eventType: input.eventType,
      checkedCandidates: resolution.checkedCandidates,
      failureReason: resolution.failureReason,
    });
    const queued = await queueRetryableFailure(
      db,
      enrichedInput,
      template.title,
      template.body,
      template.navigationRoute,
      resolution.failureReason || "unresolved_recipient"
    );
    return {
      eventId: input.eventId,
      recipientId: null,
      resolutionReason: "unresolved",
      deliveryStatus: "unresolved_recipient",
      messageIds: [],
      invalidTokensRemoved: 0,
      duplicateSkipped: false,
      retryableQueued: queued,
    };
  }

  const recipientId = resolution.recipientId;
  const notifId = `${input.eventId}_${recipientId}`;
  const record: NotificationRecord = {
    id: notifId,
    eventId: input.eventId,
    companyId,
    organizationId: companyId,
    recipientId,
    userId: recipientId,
    actorStaffId: staffId,
    actorStaffName: staffName,
    eventType: input.eventType,
    activityType: input.activityType,
    title: template.title,
    body: template.body,
    entityType: input.entityType,
    entityId: input.entityId,
    visitId: input.visitId || null,
    meetingId: input.meetingId || null,
    followUpId: input.followUpId || null,
    followupId: input.followUpId || null,
    clientId: input.clientId || null,
    navigationRoute: template.navigationRoute,
    isRead: false,
    createdAt: nowIso,
    updatedAt: nowIso,
    scheduledAt: nowIso,
    deliveryStatus: "pending",
    fcmDeliveryStatus: "pending",
    fcmMessageIds: [],
    resolutionReason: resolution.resolutionReason,
    retryable: false,
    retryCount: 0,
  };

  const { created, primaryRef, mirrorRef } = await createNotificationRecord(
    db,
    record
  );
  if (!created) {
    return {
      eventId: input.eventId,
      recipientId,
      resolutionReason: resolution.resolutionReason,
      deliveryStatus: "duplicate_skipped",
      messageIds: [],
      invalidTokensRemoved: 0,
      duplicateSkipped: true,
      retryableQueued: false,
    };
  }

  const data: Record<string, string> = {
    eventId: input.eventId,
    eventType: input.eventType,
    type: input.eventType,
    activityType: input.activityType,
    companyId,
    organizationId: companyId,
    staffId,
    staffName,
    recipientId,
    entityType: input.entityType,
    entityId: input.entityId,
    navigationRoute: template.navigationRoute,
    createdAt: nowIso,
    notificationId: notifId,
    ...(input.extraData || {}),
  };
  if (input.visitId) data.visitId = input.visitId;
  if (input.meetingId) data.meetingId = input.meetingId;
  if (input.followUpId) {
    data.followUpId = input.followUpId;
    data.followupId = input.followUpId;
  }
  if (input.clientId) data.clientId = input.clientId;

  const pushRes = await dispatchToUserDevices(db, {
    userId: recipientId,
    title: template.title,
    body: template.body,
    channelId: template.channelId,
    data,
    companyId,
    notificationId: notifId,
  });

  const patch = {
    deliveryStatus: pushRes.deliveryStatus as DeliveryStatus,
    fcmDeliveryStatus: pushRes.deliveryStatus as DeliveryStatus,
    fcmMessageIds: pushRes.messageIds,
    updatedAt: new Date().toISOString(),
  };
  await Promise.all([
    primaryRef.set(patch, { merge: true }),
    ...(mirrorRef ? [mirrorRef.set(patch, { merge: true })] : []),
  ]);

  logger.info("Staff activity notification processed", {
    eventId: input.eventId,
    companyId,
    staffId,
    recipientId,
    resolutionReason: resolution.resolutionReason,
    eventType: input.eventType,
    deliveryStatus: pushRes.deliveryStatus,
    messageCount: pushRes.messageIds.length,
  });

  return {
    eventId: input.eventId,
    recipientId,
    resolutionReason: resolution.resolutionReason,
    deliveryStatus: pushRes.deliveryStatus,
    messageIds: pushRes.messageIds,
    invalidTokensRemoved: pushRes.invalidTokensRemoved,
    duplicateSkipped: false,
    retryableQueued: false,
  };
}

/**
 * Retries unresolved staff activity notifications (e.g. if a Company Admin or
 * Head was later activated) up to maxRetries = 5.
 */
export async function dispatchPendingNotifications(
  db: admin.firestore.Firestore
): Promise<{ processed: number; resolved: number }> {
  const snap = await db
    .collectionGroup("notifications_retry")
    .where("retryable", "==", true)
    .limit(50)
    .get();

  let processed = 0;
  let resolved = 0;
  for (const doc of snap.docs) {
    processed++;
    const data = doc.data();
    const retryCount = Number(data.retryCount || 0);
    if (retryCount >= 5) {
      await doc.ref.set(
        { retryable: false, updatedAt: new Date().toISOString() },
        { merge: true }
      );
      continue;
    }

    const res = await sendStaffActivityNotification(db, {
      eventId: String(data.eventId || doc.id),
      eventType: String(data.eventType || "system_notification") as StaffActivityInput["eventType"],
      activityType: String(data.activityType || "retry"),
      companyId: String(data.companyId || ""),
      staffId: String(data.actorStaffId || ""),
      staffName: String(data.actorStaffName || ""),
      entityType: (data.entityType || "system") as StaffActivityInput["entityType"],
      entityId: String(data.entityId || ""),
      visitId: data.visitId ? String(data.visitId) : undefined,
      meetingId: data.meetingId ? String(data.meetingId) : undefined,
      followUpId: data.followUpId ? String(data.followUpId) : undefined,
      clientId: data.clientId ? String(data.clientId) : undefined,
      navigationRoute: data.navigationRoute ? String(data.navigationRoute) : undefined,
      createdAt: String(data.createdAt || new Date().toISOString()),
    });

    if (res.recipientId) {
      resolved++;
      await doc.ref.set(
        {
          retryable: false,
          resolvedRecipientId: res.recipientId,
          deliveryStatus: res.deliveryStatus,
          updatedAt: new Date().toISOString(),
        },
        { merge: true }
      );
    } else {
      await doc.ref.set(
        {
          retryCount: retryCount + 1,
          updatedAt: new Date().toISOString(),
        },
        { merge: true }
      );
    }
  }
  return { processed, resolved };
}
