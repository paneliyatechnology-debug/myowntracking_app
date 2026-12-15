import { onSchedule } from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import * as admin from "firebase-admin";
import { sendNotificationToUser } from "./services/fcmService";

admin.initializeApp();
const db = admin.firestore();

export {
  sendMeetingInvitation,
  updateMeetingInvitation,
  cancelMeetingInvitation,
  processCalendarResponses,
} from "./email_invitations";

export {
  onMeetingWritten,
  onCompanyMeetingWritten,
  onFollowupWritten,
  onCompanyFollowupWritten,
  onVisitWritten,
  onCompanyVisitWritten,
  onClientWritten,
  onCompanyClientWritten,
  onCalendarInvitationWritten,
} from "./triggers";

export {
  sendAdminAnnouncement,
  sendCompanyNotification,
} from "./notifications_callables";

export { retryUnresolvedStaffNotifications } from "./notifications";

export {
  provisionCompanyOwner,
  createEmployeeInvitation,
  acceptEmployeeInvitation,
  revokeEmployeeInvitation,
  validateCompanyLogin,
  validateCompanySession,
} from "./company_access";

export { authorizeVisitCheckIn, abandonVisitCheckIn } from "./visit_checkin";

interface ReminderRecord {
  id?: string;
  notificationId?: number;
  reminderDateTime?: string;
  offsetOption?: string;
  repeatFrequency?: string;
  customRepeatDays?: number | null;
  channelType?: string;
  triggered?: boolean;
  snoozedUntil?: string | null;
  cancelled?: boolean;
  deliveryAttempts?: number;
}

function nextRepeatDate(current: Date, rem: ReminderRecord): Date | null {
  const freq = rem.repeatFrequency || "never";
  const next = new Date(current.getTime());
  switch (freq) {
    case "daily":
      next.setUTCDate(next.getUTCDate() + 1);
      return next;
    case "weekly":
      next.setUTCDate(next.getUTCDate() + 7);
      return next;
    case "monthly":
      next.setUTCMonth(next.getUTCMonth() + 1);
      return next;
    case "custom": {
      const days =
        typeof rem.customRepeatDays === "number" && rem.customRepeatDays > 0
          ? rem.customRepeatDays
          : 1;
      next.setUTCDate(next.getUTCDate() + days);
      return next;
    }
    default:
      return null;
  }
}

function groupByDocId(
  docs: admin.firestore.QueryDocumentSnapshot[]
): Map<string, admin.firestore.QueryDocumentSnapshot[]> {
  const grouped = new Map<string, admin.firestore.QueryDocumentSnapshot[]>();
  for (const d of docs) {
    const list = grouped.get(d.id) || [];
    if (d.ref.path.startsWith("companies/")) {
      list.unshift(d);
    } else {
      list.push(d);
    }
    grouped.set(d.id, list);
  }
  return grouped;
}

/**
 * Scheduled server-side reminder dispatcher (runs every 1 minute).
 * Sends due meeting, visit, and follow-up reminders to the assigned staff
 * owner via the centralized notification dispatcher.
 */
export const dispatchDueSmartMeetReminders = onSchedule(
  {
    schedule: "* * * * *",
    retryCount: 2,
    timeoutSeconds: 120,
  },
  async () => {
    const now = new Date();
    await processMeetingReminders(now);
    await processFollowupReminders(now);
  }
);

async function processMeetingReminders(now: Date): Promise<void> {
  const meetingsSnap = await db
    .collectionGroup("meetings")
    .where("reminderEnabled", "==", true)
    .get();

  const grouped = groupByDocId(meetingsSnap.docs);

  for (const [docId, docVariants] of grouped.entries()) {
    const doc = docVariants[0];
    try {
      const data = doc.data();
      if (data.status === "completed" || data.status === "cancelled") {
        continue;
      }

      const recipientId = String(data.assignedToUserId || data.userId || "");
      if (!recipientId) continue;
      const organizationId = String(
        data.companyId || data.organizationId || ""
      );
      const isVisitEntry = String(data.meetingType || "").includes("visit");
      const notifType = isVisitEntry ? "visit_reminder" : "meeting_reminder";

      const reminders: ReminderRecord[] = Array.isArray(data.reminders)
        ? (data.reminders as ReminderRecord[])
        : [];
      let changed = false;

      const updatedReminders = await Promise.all(
        reminders.map(async (rem): Promise<ReminderRecord> => {
          if (rem.cancelled === true || rem.triggered === true) {
            return rem;
          }

          const triggerIso = rem.snoozedUntil || rem.reminderDateTime;
          if (!triggerIso) return rem;

          const triggerDate = new Date(triggerIso);
          if (Number.isNaN(triggerDate.getTime()) || triggerDate > now) {
            return rem;
          }

          const remId = String(rem.id || "default");
          const minuteBucket = Math.floor(triggerDate.getTime() / 60000);
          const notifId =
            rem.repeatFrequency && rem.repeatFrequency !== "never"
              ? `fcm_${docId}_${remId}_${minuteBucket}_${recipientId}`
              : `fcm_${docId}_${remId}_${recipientId}`;

          const title = `${String(data.meetingType || "Meeting")} Reminder: ${String(
            data.clientName || "Client"
          )}`;
          const body = data.purpose
            ? `${String(data.purpose)} (${String(data.startTime || "")})`
            : `Scheduled at ${String(data.startTime || "")}`;

          if (rem.channelType !== "in_app") {
            try {
              await sendNotificationToUser({
                userId: recipientId,
                title,
                body,
                data: {
                  eventId: notifId,
                  eventType: notifType,
                  type: notifType,
                  meetingId: docId,
                  clientId: String(data.clientId || ""),
                  navigationRoute: `/meetings/${docId}`,
                  action: "open_meeting",
                },
                expectedOrganizationId: organizationId || undefined,
                notificationId: notifId,
                persistNotification: true,
              });
            } catch (pushErr) {
              const attempts = (rem.deliveryAttempts || 0) + 1;
              logger.warn("FCM delivery error for meeting", {
                meetingId: docId,
                attempts,
                error: String(pushErr),
              });
              if (attempts < 3) {
                changed = true;
                return { ...rem, deliveryAttempts: attempts };
              }
            }
          }

          changed = true;
          const nextRepeat = nextRepeatDate(triggerDate, rem);
          if (nextRepeat) {
            return {
              ...rem,
              reminderDateTime: nextRepeat.toISOString(),
              triggered: false,
              snoozedUntil: null,
              deliveryAttempts: 0,
            };
          }

          return {
            ...rem,
            triggered: true,
            snoozedUntil: null,
            deliveryAttempts: 0,
          };
        })
      );

      if (changed) {
        const nowIso = now.toISOString();
        await Promise.all(
          docVariants.map((d) =>
            d.ref.update({
              reminders: updatedReminders,
              updatedAt: nowIso,
            })
          )
        );
      }
    } catch (err) {
      logger.error("Failed processing meeting reminder", {
        meetingId: docId,
        error: String(err),
      });
    }
  }
}

async function processFollowupReminders(now: Date): Promise<void> {
  const followupsSnap = await db
    .collectionGroup("followups")
    .where("status", "in", ["pending", "scheduled", "rescheduled"])
    .get();

  const grouped = groupByDocId(followupsSnap.docs);

  for (const [docId, docVariants] of grouped.entries()) {
    const doc = docVariants[0];
    try {
      const data = doc.data();
      if (data.reminderDispatched === true) continue;

      const recipientId = String(data.assignedToUserId || data.userId || "");
      const organizationId = String(
        data.companyId || data.organizationId || ""
      );
      const triggerIso = data.reminderDateTime as string | undefined;
      if (!recipientId || !triggerIso) continue;

      const triggerDate = new Date(triggerIso);
      if (Number.isNaN(triggerDate.getTime()) || triggerDate > now) {
        continue;
      }

      const minuteBucket = Math.floor(triggerDate.getTime() / 60000);
      const notifId = `fcm_fup_${docId}_${minuteBucket}_${recipientId}`;
      const title = `Follow-up Reminder: ${String(data.clientName || "Client")}`;
      const body = data.description
        ? String(data.description)
        : `Scheduled at ${String(data.followupTime || "")}`;

      await sendNotificationToUser({
        userId: recipientId,
        title,
        body,
        data: {
          eventId: notifId,
          eventType: "followup_reminder",
          type: "followup_reminder",
          meetingId: String(data.meetingId || ""),
          followupId: docId,
          followUpId: docId,
          clientId: String(data.clientId || ""),
          navigationRoute: `/followups?followupId=${docId}`,
          action: "open_followup",
        },
        expectedOrganizationId: organizationId || undefined,
        notificationId: notifId,
        persistNotification: true,
      });

      const nowIso = now.toISOString();
      await Promise.all(
        docVariants.map((d) =>
          d.ref.update({
            reminderDispatched: true,
            updatedAt: nowIso,
          })
        )
      );
    } catch (err) {
      logger.error("Failed processing follow-up reminder", {
        followupId: docId,
        error: String(err),
      });
    }
  }
}
