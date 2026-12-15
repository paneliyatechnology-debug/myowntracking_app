import * as admin from "firebase-admin";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import { requireActiveCompany } from "./company_access_policy";
import { resolveChannelId } from "./notifications";
import {
  sendNotificationToCompany,
  sendNotificationToMultipleUsers,
  sendNotificationToUser,
} from "./services/fcmService";

function cleanId(value: unknown, label: string): string {
  if (
    typeof value !== "string" ||
    !value.trim() ||
    value.length > 128 ||
    value.includes("/")
  ) {
    throw new HttpsError("invalid-argument", `Invalid ${label}.`);
  }
  return value.trim();
}

function cleanText(value: unknown, label: string, maxLen = 300): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new HttpsError("invalid-argument", `${label} is required.`);
  }
  return value.trim().slice(0, maxLen);
}

async function assertCallerMembership(
  db: admin.firestore.Firestore,
  uid: string,
  companyId: string
): Promise<{ orgRole: string; empRole: string }> {
  const [companySnap, memberSnap, employeeSnap] = await Promise.all([
    db.doc(`companies/${companyId}`).get(),
    db.doc(`organizations/${companyId}/members/${uid}`).get(),
    db.doc(`companies/${companyId}/employees/${uid}`).get(),
  ]);
  requireActiveCompany(companySnap.data());
  const empStatus = String(employeeSnap.data()?.status || "").toLowerCase();
  if (
    !memberSnap.exists ||
    memberSnap.data()?.isActive === false ||
    !employeeSnap.exists ||
    employeeSnap.data()?.isActive === false ||
    ["suspended", "inactive", "deactivated"].includes(empStatus)
  ) {
    throw new HttpsError(
      "permission-denied",
      "Active company membership is required."
    );
  }
  return {
    orgRole: String(memberSnap.data()?.role || "member").toLowerCase(),
    empRole: String(employeeSnap.data()?.role || "employee").toLowerCase(),
  };
}

export const sendAdminAnnouncement = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign-in is required.");
  }
  const uid = request.auth.uid;
  const companyId = cleanId(request.data?.companyId, "companyId");
  const title = cleanText(request.data?.title, "Title", 160);
  const body = cleanText(request.data?.body, "Body", 1000);
  const targetUserIds = Array.isArray(request.data?.targetUserIds)
    ? (request.data.targetUserIds as unknown[])
        .filter((x): x is string => typeof x === "string" && x.trim().length > 0)
        .map((x) => x.trim())
    : undefined;

  const db = admin.firestore();
  const { orgRole, empRole } = await assertCallerMembership(db, uid, companyId);
  const isAdmin =
    ["owner", "admin"].includes(orgRole) ||
    ["super_admin", "superadmin", "admin", "owner"].includes(empRole);
  if (!isAdmin) {
    throw new HttpsError(
      "permission-denied",
      "Only Admins or Super Admins can send company announcements."
    );
  }

  const notifPrefix = `ann_${companyId}_${Date.now()}`;
  const res = await sendNotificationToCompany({
    companyId,
    title,
    body,
    channelId: "smartmeet_system",
    data: {
      type: "admin_announcement",
      eventType: "admin_announcement",
      companyId,
      navigationRoute: "/notifications",
      action: "open_notifications",
    },
    targetUserIds,
    excludeUserIds: [uid],
    notifIdPrefix: notifPrefix,
    persistNotification: true,
  });

  logger.info("Admin announcement dispatched", {
    actorUserId: uid,
    companyId,
    recipientCount: res.recipientCount,
    deliveredCount: res.deliveredCount,
  });

  return {
    recipientCount: res.recipientCount,
    deliveredCount: res.deliveredCount,
  };
});

export const sendCompanyNotification = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign-in is required.");
  }
  const uid = request.auth.uid;
  const companyId = cleanId(request.data?.companyId, "companyId");
  const title = cleanText(request.data?.title, "Title", 160);
  const body = cleanText(request.data?.body, "Body", 1000);
  const type =
    typeof request.data?.type === "string" && request.data.type.trim()
      ? request.data.type.trim().slice(0, 64)
      : "system_notification";
  const targetUserIds = Array.isArray(request.data?.targetUserIds)
    ? (request.data.targetUserIds as unknown[])
        .filter((x): x is string => typeof x === "string" && x.trim().length > 0)
        .map((x) => x.trim())
    : [uid];

  const db = admin.firestore();
  const { orgRole, empRole } = await assertCallerMembership(db, uid, companyId);
  const isSupervisorOrAdmin =
    ["owner", "admin"].includes(orgRole) ||
    ["super_admin", "superadmin", "admin", "owner", "manager"].includes(empRole);
  const targetingOthers = targetUserIds.some((id) => id !== uid);

  if (targetingOthers && !isSupervisorOrAdmin) {
    throw new HttpsError(
      "permission-denied",
      "Only managers or administrators can notify other company members."
    );
  }

  const data: Record<string, string> = {
    type,
    eventType: type,
    companyId,
  };
  for (const field of [
    "meetingId",
    "visitId",
    "followupId",
    "followUpId",
    "clientId",
    "action",
    "navigationRoute",
  ]) {
    const raw = request.data?.[field];
    if (typeof raw === "string" && raw.trim()) {
      data[field] = raw.trim().slice(0, 256);
    }
  }

  const channelId = resolveChannelId(type);
  const notifPrefix = `call_${Date.now()}`;

  if (targetUserIds.length === 1 && targetUserIds[0] === uid) {
    const res = await sendNotificationToUser({
      userId: uid,
      title,
      body,
      channelId,
      data,
      expectedOrganizationId: companyId,
      notificationId: `${notifPrefix}_${uid}`,
      persistNotification: true,
    });
    return {
      recipientCount: 1,
      deliveredCount: res.delivered ? 1 : 0,
      deliveryStatus: res.deliveryStatus,
    };
  }

  const res = await sendNotificationToMultipleUsers({
    userIds: targetUserIds,
    title,
    body,
    channelId,
    data,
    companyId,
    notifIdPrefix: notifPrefix,
    persistNotification: true,
  });
  return {
    recipientCount: res.recipientCount,
    deliveredCount: res.deliveredCount,
  };
});
