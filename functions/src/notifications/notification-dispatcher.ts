import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import { resolveChannelId } from "./notification-templates";
import { DeliveryStatus } from "./notification.types";

export const INVALID_FCM_ERROR_CODES = new Set([
  "messaging/invalid-registration-token",
  "messaging/registration-token-not-registered",
  "messaging/mismatched-credential",
]);

export const TRANSIENT_FCM_ERROR_CODES = new Set([
  "messaging/internal-error",
  "messaging/server-unavailable",
  "messaging/quota-exceeded",
  "messaging/unavailable",
]);

export function isValidFcmToken(token: unknown): token is string {
  if (typeof token !== "string") return false;
  const trimmed = token.trim();
  return trimmed.length >= 20 && !/\s/.test(trimmed);
}

export function isInvalidFcmTokenError(code?: string): boolean {
  return Boolean(code && INVALID_FCM_ERROR_CODES.has(code));
}

export function isTransientFcmError(code?: string): boolean {
  return Boolean(code && TRANSIENT_FCM_ERROR_CODES.has(code));
}

export function resolveTargetLink(data: Record<string, string>): string {
  if (data.navigationRoute) return data.navigationRoute;
  if (data.visitId) return `/visits/${data.visitId}`;
  if (data.meetingId) return `/meetings/${data.meetingId}`;
  if (data.followUpId || data.followupId) return "/followups";
  if (data.clientId) return `/clients/${data.clientId}`;
  if (data.type || data.action === "open_notifications") {
    return "/notifications";
  }
  return "/";
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export interface MulticastPushParams {
  tokens: string[];
  title: string;
  body: string;
  channelId?: string;
  data: Record<string, string>;
  userId?: string;
  companyId?: string;
  notificationId?: string;
}

export interface MulticastPushResult {
  delivered: boolean;
  messageIds: string[];
  invalidTokens: string[];
  deliveryStatus: "sent" | "partial" | "no_tokens" | "failed";
}

function sanitizeDataPayload(
  params: MulticastPushParams,
  nowIso: string
): Record<string, string> {
  const clean: Record<string, string> = {};
  for (const [k, v] of Object.entries(params.data)) {
    if (typeof v === "string" && v.length > 0) {
      clean[k] = v;
    }
  }
  const compId = params.companyId || clean.companyId || clean.organizationId || "";
  if (compId) {
    clean.companyId = compId;
    clean.organizationId = compId;
  }
  if (params.userId && !clean.userId) clean.userId = params.userId;
  if (params.notificationId && !clean.notificationId) {
    clean.notificationId = params.notificationId;
  }
  if (!clean.createdAt) clean.createdAt = nowIso;
  if (!clean.action) {
    if (clean.visitId) clean.action = "open_visit";
    else if (clean.meetingId) clean.action = "open_meeting";
    else if (clean.followUpId || clean.followupId) clean.action = "open_followup";
    else if (clean.clientId) clean.action = "open_client";
    else clean.action = "open_notifications";
  }
  clean.title = params.title;
  clean.body = params.body;
  clean.click_action = "FLUTTER_NOTIFICATION_CLICK";
  return clean;
}

/**
 * Centralized FCM HTTP v1 multicast sender using Firebase Admin SDK.
 */
export async function dispatchFcmMulticast(
  params: MulticastPushParams
): Promise<MulticastPushResult> {
  const validTokens = Array.from(
    new Set(params.tokens.filter((t) => isValidFcmToken(t)).map((t) => t.trim()))
  );
  if (validTokens.length === 0) {
    return {
      delivered: false,
      messageIds: [],
      invalidTokens: [],
      deliveryStatus: "no_tokens",
    };
  }

  const nowIso = new Date().toISOString();
  const channelId =
    params.channelId ||
    resolveChannelId(params.data.eventType || params.data.type || "");
  const structuredData = sanitizeDataPayload(params, nowIso);
  const targetLink = resolveTargetLink(structuredData);

  const messageIds: string[] = [];
  const invalidTokens = new Set<string>();
  let pendingTokens = validTokens;
  const maxAttempts = 3;

  for (
    let attempt = 1;
    attempt <= maxAttempts && pendingTokens.length > 0;
    attempt++
  ) {
    let response: admin.messaging.BatchResponse;
    try {
      response = await admin.messaging().sendEachForMulticast({
        tokens: pendingTokens,
        notification: {
          title: params.title,
          body: params.body,
        },
        data: structuredData,
        android: {
          priority: "high",
          ttl: 86400 * 1000,
          notification: {
            channelId,
            sound: "default",
            icon: "ic_stat_smartmeet",
            color: "#3B66F5",
            clickAction: "FLUTTER_NOTIFICATION_CLICK",
            visibility: "public",
          },
        },
        apns: {
          headers: {
            "apns-priority": "10",
          },
          payload: {
            aps: {
              alert: {
                title: params.title,
                body: params.body,
              },
              sound: "default",
              contentAvailable: true,
            },
          },
        },
        webpush: {
          notification: {
            title: params.title,
            body: params.body,
            icon: "/icons/Icon-192.png",
            requireInteraction: true,
          },
          fcmOptions: {
            link: targetLink,
          },
        },
      });
    } catch (transportErr) {
      logger.warn("FCM multicast transport error", {
        userId: params.userId || "",
        companyId: params.companyId || "",
        attempt,
        error: String(transportErr),
      });
      if (attempt < maxAttempts) {
        await sleep(attempt === 1 ? 250 : 750);
        continue;
      }
      break;
    }

    const retryTokens: string[] = [];
    response.responses.forEach((res, idx) => {
      const token = pendingTokens[idx];
      if (res.success) {
        if (res.messageId) messageIds.push(res.messageId);
      } else {
        const code = res.error?.code;
        if (isInvalidFcmTokenError(code)) {
          invalidTokens.add(token);
        } else if (isTransientFcmError(code) && attempt < maxAttempts) {
          retryTokens.push(token);
        } else {
          logger.warn("FCM token send failure", {
            userId: params.userId || "",
            companyId: params.companyId || "",
            errorCode: code || "unknown",
            errorMessage: res.error?.message || "",
          });
        }
      }
    });

    pendingTokens = retryTokens;
    if (pendingTokens.length > 0) {
      await sleep(attempt === 1 ? 250 : 750);
    }
  }

  const deliveryStatus: MulticastPushResult["deliveryStatus"] =
    messageIds.length === 0
      ? "failed"
      : messageIds.length < validTokens.length
      ? "partial"
      : "sent";

  logger.info("FCM multicast push completed", {
    userId: params.userId || "",
    companyId: params.companyId || "",
    eventType: structuredData.eventType || structuredData.type || "",
    notificationId: params.notificationId || "",
    channelId,
    tokenCount: validTokens.length,
    successCount: messageIds.length,
    invalidTokenCount: invalidTokens.size,
    deliveryStatus,
  });

  return {
    delivered: messageIds.length > 0,
    messageIds,
    invalidTokens: Array.from(invalidTokens),
    deliveryStatus,
  };
}

export async function collectActiveTokensForUser(
  userRef: admin.firestore.DocumentReference,
  userData: Record<string, unknown> | undefined
): Promise<{
  tokens: string[];
  deviceDocs: admin.firestore.QueryDocumentSnapshot[];
}> {
  const devicesSnap = await userRef.collection("devices").get();
  const tokenSet = new Set<string>();
  const inactiveTokens = new Set<string>();

  for (const d of devicesSnap.docs) {
    const dev = d.data();
    const dt = dev?.fcmToken;
    const isActive = dev?.isActive ?? dev?.active ?? true;
    if (isValidFcmToken(dt)) {
      if (isActive === false) {
        inactiveTokens.add(dt.trim());
      } else {
        tokenSet.add(dt.trim());
      }
    }
  }

  const rawTokens = Array.isArray(userData?.fcmTokens)
    ? userData!.fcmTokens
    : [];
  for (const t of rawTokens) {
    if (isValidFcmToken(t) && !inactiveTokens.has(t.trim())) {
      tokenSet.add(t.trim());
    }
  }

  return {
    tokens: Array.from(tokenSet),
    deviceDocs: devicesSnap.docs,
  };
}

export async function cleanupInvalidFcmTokens(
  db: admin.firestore.Firestore,
  userId: string,
  invalidList: string[],
  deviceDocs?: admin.firestore.QueryDocumentSnapshot[]
): Promise<number> {
  if (invalidList.length === 0) return 0;
  const userRef = db.collection("users").doc(userId);
  const docs = deviceDocs || (await userRef.collection("devices").get()).docs;
  const invalidSet = new Set(invalidList);
  const batch = db.batch();
  const nowIso = new Date().toISOString();

  batch.set(
    userRef,
    {
      fcmTokens: FieldValue.arrayRemove(...invalidList),
      updatedAt: nowIso,
    },
    { merge: true }
  );
  for (const devDoc of docs) {
    const dt = String(devDoc.data()?.fcmToken || "").trim();
    if (invalidSet.has(dt)) {
      batch.set(
        devDoc.ref,
        {
          fcmToken: "",
          isActive: false,
          active: false,
          invalidatedAt: nowIso,
          updatedAt: nowIso,
        },
        { merge: true }
      );
    }
  }
  await batch.commit();
  return invalidList.length;
}

export interface SendToUserTokensResult {
  delivered: boolean;
  hadTokens: boolean;
  messageIds: string[];
  invalidTokensRemoved: number;
  deliveryStatus: DeliveryStatus;
}

export async function dispatchToUserDevices(
  db: admin.firestore.Firestore,
  params: {
    userId: string;
    title: string;
    body: string;
    channelId?: string;
    data: Record<string, string>;
    companyId?: string;
    notificationId?: string;
  }
): Promise<SendToUserTokensResult> {
  const userRef = db.collection("users").doc(params.userId);
  const userSnap = await userRef.get();
  const userData = userSnap.data() as Record<string, unknown> | undefined;

  const { tokens, deviceDocs } = await collectActiveTokensForUser(
    userRef,
    userData
  );
  if (tokens.length === 0) {
    logger.info("FCM push skipped: no valid active device tokens", {
      userId: params.userId,
      companyId: params.companyId || "",
      type: params.data.eventType || params.data.type || "",
    });
    return {
      delivered: false,
      hadTokens: false,
      messageIds: [],
      invalidTokensRemoved: 0,
      deliveryStatus: "no_tokens",
    };
  }

  const pushRes = await dispatchFcmMulticast({
    tokens,
    title: params.title,
    body: params.body,
    channelId: params.channelId,
    data: params.data,
    userId: params.userId,
    companyId: params.companyId,
    notificationId: params.notificationId,
  });

  const removed = await cleanupInvalidFcmTokens(
    db,
    params.userId,
    pushRes.invalidTokens,
    deviceDocs
  );

  return {
    delivered: pushRes.delivered,
    hadTokens: true,
    messageIds: pushRes.messageIds,
    invalidTokensRemoved: removed,
    deliveryStatus: pushRes.deliveryStatus,
  };
}
