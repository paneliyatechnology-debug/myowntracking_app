import * as admin from "firebase-admin";
import * as logger from "firebase-functions/logger";
import {
  cleanupInvalidFcmTokens,
  collectActiveTokensForUser,
  dispatchFcmMulticast,
  INVALID_FCM_ERROR_CODES,
  isInvalidFcmTokenError,
  isTransientFcmError,
  isValidFcmToken,
  resolveTargetLink,
  TRANSIENT_FCM_ERROR_CODES,
} from "../notifications/notification-dispatcher";
import { resolveChannelId } from "../notifications/notification-templates";

export {
  INVALID_FCM_ERROR_CODES,
  TRANSIENT_FCM_ERROR_CODES,
  isValidFcmToken,
  isInvalidFcmTokenError,
  isTransientFcmError,
  resolveChannelId,
  resolveTargetLink,
};

export function isUserAuthorizedForOrg(
  userData: Record<string, unknown> | undefined,
  expectedOrganizationId: string,
  hasActiveOrgMembership: boolean
): boolean {
  if (!expectedOrganizationId) return true;
  if (hasActiveOrgMembership) return true;
  if (!userData) return false;
  const userCompany = String(
    userData.companyId || userData.organizationId || ""
  ).trim();
  if (userCompany && userCompany === expectedOrganizationId) {
    return userData.isActive !== false;
  }
  return false;
}

export interface SendPushNotificationParams {
  tokens: string[];
  title: string;
  body: string;
  channelId?: string;
  data: Record<string, string>;
  userId?: string;
  companyId?: string;
  notificationId?: string;
}

export interface SendPushNotificationResult {
  delivered: boolean;
  messageIds: string[];
  invalidTokens: string[];
  deliveryStatus: "sent" | "partial" | "no_tokens" | "failed";
}

export interface DispatchPushParams {
  userId: string;
  title: string;
  body: string;
  channelId?: string;
  data: Record<string, string>;
  expectedOrganizationId?: string;
  notificationId?: string;
  persistNotification?: boolean;
}

export interface DispatchPushResult {
  delivered: boolean;
  hadTokens: boolean;
  messageIds: string[];
  invalidTokensRemoved: number;
  deliveryStatus:
    | "sent"
    | "partial"
    | "no_tokens"
    | "failed"
    | "blocked_cross_company"
    | "duplicate_skipped";
  error?: string;
}

export async function sendPushNotification(
  params: SendPushNotificationParams
): Promise<SendPushNotificationResult> {
  return dispatchFcmMulticast(params);
}

async function verifyRecipientAuthorization(
  db: admin.firestore.Firestore,
  userId: string,
  userData: Record<string, unknown> | undefined,
  expectedOrganizationId?: string
): Promise<boolean> {
  if (!expectedOrganizationId) {
    return userData?.isActive !== false;
  }

  const directOrg = String(
    userData?.companyId || userData?.organizationId || ""
  ).trim();
  const memberSnap = await db
    .collection("organizations")
    .doc(expectedOrganizationId)
    .collection("members")
    .doc(userId)
    .get();
  const hasActiveMembership =
    memberSnap.exists && memberSnap.data()?.isActive !== false;

  if (directOrg === expectedOrganizationId && userData?.isActive === false) {
    return false;
  }
  return isUserAuthorizedForOrg(
    userData,
    expectedOrganizationId,
    hasActiveMembership
  );
}

/**
 * Centralized user-targeted notification sender backed by `notification-dispatcher.ts`.
 */
export async function sendNotificationToUser(
  params: DispatchPushParams
): Promise<DispatchPushResult> {
  const db = admin.firestore();
  const userRef = db.collection("users").doc(params.userId);
  const userDoc = await userRef.get();
  const userData = userDoc.data() as Record<string, unknown> | undefined;

  const authorized = await verifyRecipientAuthorization(
    db,
    params.userId,
    userData,
    params.expectedOrganizationId
  );
  if (!authorized) {
    logger.warn("Blocked cross-company or inactive user FCM push attempt", {
      userId: params.userId,
      expectedOrganizationId: params.expectedOrganizationId || "",
    });
    return {
      delivered: false,
      hadTokens: false,
      messageIds: [],
      invalidTokensRemoved: 0,
      deliveryStatus: "blocked_cross_company",
      error: "Recipient is not authorized for this company",
    };
  }

  const orgId =
    params.expectedOrganizationId ||
    String(userData?.companyId || userData?.organizationId || "");
  const nowIso = new Date().toISOString();

  let notifDocRefs: admin.firestore.DocumentReference[] = [];
  if (params.persistNotification && params.notificationId) {
    const primaryRef = orgId
      ? db
          .collection("companies")
          .doc(orgId)
          .collection("notifications")
          .doc(params.notificationId)
      : db.collection("notifications").doc(params.notificationId);
    const rootRef = db.collection("notifications").doc(params.notificationId);

    const docPayload = {
      id: params.notificationId,
      eventId: params.data.eventId || params.notificationId,
      userId: params.userId,
      recipientId: params.userId,
      organizationId: orgId,
      companyId: orgId,
      title: params.title,
      body: params.body,
      type: params.data.type || "system_notification",
      eventType: params.data.eventType || params.data.type || "system_notification",
      visitId: params.data.visitId || null,
      meetingId: params.data.meetingId || null,
      followupId: params.data.followupId || params.data.followUpId || null,
      followUpId: params.data.followUpId || params.data.followupId || null,
      clientId: params.data.clientId || null,
      navigationRoute: params.data.navigationRoute || resolveTargetLink(params.data),
      action: params.data.action || null,
      isRead: false,
      deliveryStatus: "pending",
      fcmDeliveryStatus: "pending",
      scheduledAt: nowIso,
      createdAt: nowIso,
      updatedAt: nowIso,
    };

    try {
      await primaryRef.create(docPayload);
    } catch (err: unknown) {
      const code = (err as { code?: number | string })?.code;
      if (code === 6 || code === "already-exists") {
        return {
          delivered: false,
          hadTokens: false,
          messageIds: [],
          invalidTokensRemoved: 0,
          deliveryStatus: "duplicate_skipped",
        };
      }
      throw err;
    }

    if (orgId) {
      await rootRef.set(docPayload, { merge: true });
      notifDocRefs = [primaryRef, rootRef];
    } else {
      notifDocRefs = [rootRef];
    }
  }

  const { tokens, deviceDocs } = await collectActiveTokensForUser(
    userRef,
    userData
  );
  if (tokens.length === 0) {
    logger.info("FCM push skipped: no valid active device tokens", {
      userId: params.userId,
      type: params.data.type || "",
    });
    if (notifDocRefs.length > 0) {
      await Promise.all(
        notifDocRefs.map((ref) =>
          ref.set(
            {
              deliveryStatus: "no_tokens",
              fcmDeliveryStatus: "no_tokens",
              updatedAt: nowIso,
            },
            { merge: true }
          )
        )
      );
    }
    return {
      delivered: false,
      hadTokens: false,
      messageIds: [],
      invalidTokensRemoved: 0,
      deliveryStatus: "no_tokens",
      error: "No active FCM device tokens",
    };
  }

  const pushRes = await sendPushNotification({
    tokens,
    title: params.title,
    body: params.body,
    channelId: params.channelId,
    data: params.data,
    userId: params.userId,
    companyId: orgId || undefined,
    notificationId: params.notificationId,
  });

  const removedCount = await cleanupInvalidFcmTokens(
    db,
    params.userId,
    pushRes.invalidTokens,
    deviceDocs
  );

  if (notifDocRefs.length > 0) {
    const doneIso = new Date().toISOString();
    await Promise.all(
      notifDocRefs.map((ref) =>
        ref.set(
          {
            deliveryStatus: pushRes.deliveryStatus,
            fcmDeliveryStatus: pushRes.deliveryStatus,
            fcmMessageIds: pushRes.messageIds,
            updatedAt: doneIso,
          },
          { merge: true }
        )
      )
    );
  }

  return {
    delivered: pushRes.delivered,
    hadTokens: true,
    messageIds: pushRes.messageIds,
    invalidTokensRemoved: removedCount,
    deliveryStatus: pushRes.deliveryStatus,
  };
}

export interface SendMultipleUsersParams {
  userIds: string[];
  title: string;
  body: string;
  channelId?: string;
  data: Record<string, string>;
  companyId: string;
  notifIdPrefix?: string;
  persistNotification?: boolean;
}

export interface SendMultipleUsersResult {
  recipientCount: number;
  deliveredCount: number;
  invalidTokensRemoved: number;
  results: Record<string, DispatchPushResult>;
}

export async function sendNotificationToMultipleUsers(
  params: SendMultipleUsersParams
): Promise<SendMultipleUsersResult> {
  const uniqueIds = Array.from(
    new Set(params.userIds.map((u) => u.trim()).filter((u) => u.length > 0))
  );
  const results: Record<string, DispatchPushResult> = {};
  let deliveredCount = 0;
  let invalidTokensRemoved = 0;

  await Promise.all(
    uniqueIds.map(async (uid) => {
      const notifId = params.notifIdPrefix
        ? `${params.notifIdPrefix}_${uid}`
        : undefined;
      const res = await sendNotificationToUser({
        userId: uid,
        title: params.title,
        body: params.body,
        channelId: params.channelId,
        data: params.data,
        expectedOrganizationId: params.companyId,
        notificationId: notifId,
        persistNotification: params.persistNotification,
      });
      results[uid] = res;
      if (res.delivered) deliveredCount++;
      invalidTokensRemoved += res.invalidTokensRemoved;
    })
  );

  return {
    recipientCount: uniqueIds.length,
    deliveredCount,
    invalidTokensRemoved,
    results,
  };
}

export interface SendCompanyNotificationParams {
  companyId: string;
  title: string;
  body: string;
  channelId?: string;
  data: Record<string, string>;
  roles?: string[];
  excludeUserIds?: string[];
  targetUserIds?: string[];
  notifIdPrefix?: string;
  persistNotification?: boolean;
}

export async function sendNotificationToCompany(
  params: SendCompanyNotificationParams
): Promise<SendMultipleUsersResult> {
  const db = admin.firestore();
  const compDoc = await db.collection("companies").doc(params.companyId).get();
  const compData = compDoc.data();
  const compStatus = String(compData?.status || "").toLowerCase();
  if (
    !compDoc.exists ||
    compData?.isActive === false ||
    ["suspended", "inactive", "deactivated"].includes(compStatus)
  ) {
    logger.warn("Blocked company notification for inactive/missing company", {
      companyId: params.companyId,
    });
    return {
      recipientCount: 0,
      deliveredCount: 0,
      invalidTokensRemoved: 0,
      results: {},
    };
  }

  const excludeSet = new Set(params.excludeUserIds || []);
  const roleSet = params.roles?.length
    ? new Set(params.roles.map((r) => r.toLowerCase()))
    : null;
  const targetFilter = params.targetUserIds?.length
    ? new Set(params.targetUserIds.map((u) => u.trim()).filter(Boolean))
    : null;

  const employeesSnap = await db
    .collection("companies")
    .doc(params.companyId)
    .collection("employees")
    .get();

  const recipientIds: string[] = [];
  for (const empDoc of employeesSnap.docs) {
    const emp = empDoc.data();
    const uid = String(emp.userId || empDoc.id).trim();
    if (!uid || excludeSet.has(uid)) continue;
    if (emp.isActive === false) continue;
    const empStatus = String(emp.status || "").toLowerCase();
    if (["suspended", "inactive", "deactivated"].includes(empStatus)) continue;
    if (targetFilter && !targetFilter.has(uid)) continue;
    if (roleSet) {
      const empRole = String(emp.role || "").toLowerCase();
      if (!roleSet.has(empRole)) continue;
    }
    recipientIds.push(uid);
  }

  return sendNotificationToMultipleUsers({
    userIds: recipientIds,
    title: params.title,
    body: params.body,
    channelId: params.channelId,
    data: params.data,
    companyId: params.companyId,
    notifIdPrefix: params.notifIdPrefix,
    persistNotification: params.persistNotification,
  });
}

export async function dispatchPushNotification(
  params: DispatchPushParams
): Promise<DispatchPushResult> {
  return sendNotificationToUser(params);
}
