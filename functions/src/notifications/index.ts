import * as admin from "firebase-admin";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { dispatchPendingNotifications } from "./notification.service";

export * from "./notification.types";
export * from "./notification-templates";
export * from "./notification-recipient.service";
export * from "./notification-dispatcher";
export * from "./notification.service";

export const retryUnresolvedStaffNotifications = onSchedule(
  {
    schedule: "every 5 minutes",
    retryCount: 1,
    timeoutSeconds: 60,
  },
  async () => {
    await dispatchPendingNotifications(admin.firestore());
  }
);
