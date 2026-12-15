import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import * as admin from "firebase-admin";
import { requireActiveCompany } from "./company_access_policy";
import {
  buildInvitationHtml,
  buildInvitationPlainText,
  generateServerIcs,
} from "./ics";
import {
  resendApiKey,
  resendFromEmail,
  resendWebhookSecret,
  sendInvitationWithResend,
  verifyResendWebhookEvent,
} from "./services/resendEmailService";

interface InvitationRequestPayload {
  meetingId?: string;
  clientId?: string;
  organizationId?: string;
  recipientEmail?: string;
  recipientName?: string;
  businessName?: string;
  meetingTitle?: string;
  meetingDateIso?: string;
  startTime?: string;
  endTime?: string;
  location?: string;
  description?: string;
  organizerName?: string;
  organizerEmail?: string;
  timezone?: string;
  calendarEventUid?: string;
  sequence?: number;
  icsContent?: string;
  idempotencyKey?: string;
}

const EMAIL_RE = /^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$/;

function combineDateAndTime(dateIso: string, hhmm: string): Date {
  const base = new Date(dateIso);
  const valid = Number.isNaN(base.getTime()) ? new Date() : base;
  const parts = hhmm.split(":");
  const h = Number(parts[0]) || 9;
  const m = Number(parts[1]) || 0;
  return new Date(
    Date.UTC(
      valid.getUTCFullYear(),
      valid.getUTCMonth(),
      valid.getUTCDate(),
      h,
      m,
      0
    )
  );
}

async function assertOrganizationMembership(
  db: admin.firestore.Firestore,
  uid: string,
  organizationId: string
): Promise<void> {
  if (!organizationId) throw new HttpsError("permission-denied", "Company membership is required.");
  const [memberSnap, employeeSnap, companySnap] = await Promise.all([
    db.doc(`organizations/${organizationId}/members/${uid}`).get(),
    db.doc(`companies/${organizationId}/employees/${uid}`).get(),
    db.doc(`companies/${organizationId}`).get(),
  ]);
  requireActiveCompany(companySnap.data());
  if (!memberSnap.exists || memberSnap.data()?.isActive === false ||
      !employeeSnap.exists || employeeSnap.data()?.isActive === false ||
      ["suspended", "inactive", "deactivated"].includes(String(employeeSnap.data()?.status || "").toLowerCase())) {
    throw new HttpsError(
      "permission-denied",
      "User is not a member of this organization."
    );
  }
}

async function handleInvitationDispatch(
  mode: "send" | "update" | "cancel",
  uid: string,
  payload: InvitationRequestPayload
) {
  const db = admin.firestore();
  const meetingId = String(payload.meetingId || "").trim();
  const recipientEmail = String(payload.recipientEmail || "").trim();
  const recipientName = String(payload.recipientName || "Client").trim();

  if (!meetingId) {
    throw new HttpsError("invalid-argument", "meetingId is required.");
  }
  if (!EMAIL_RE.test(recipientEmail)) {
    throw new HttpsError("invalid-argument", "Valid recipientEmail is required.");
  }

  // Validate meeting ownership/access & organization membership
  const meetingDoc = await db.collection("meetings").doc(meetingId).get();
  const meetingData = meetingDoc.data();
  if (!meetingDoc.exists || !meetingData) {
    throw new HttpsError("not-found", "Meeting not found.");
  }
  const organizationId = String(
    meetingData.organizationId || ""
  ).trim();
  await assertOrganizationMembership(db, uid, organizationId);

  if (
    meetingDoc.exists &&
    meetingData?.userId !== uid &&
    meetingData?.assignedToUserId !== uid
  ) {
    throw new HttpsError("permission-denied", "Access denied to this meeting.");
  }

  const sequence = typeof payload.sequence === "number" ? payload.sequence : 0;
  const idempotencyKey = String(
    payload.idempotencyKey || `${meetingId}_seq_${sequence}_${mode}`
  );
  const stableInvId = `inv_${meetingId}`;
  const logDocId = `${uid}_${idempotencyKey}`.replace(/[^a-zA-Z0-9_-]/g, "_");
  const logRef = db.collection("email_logs").doc(logDocId);
  const existingLog = await logRef.get();

  if (existingLog.exists) {
    const prev = existingLog.data();
    if (prev?.status === "sent" || prev?.status === "delivered") {
      return {
        status: prev.status,
        provider: prev.provider || "resend",
        providerMessageId: prev.providerEmailId || prev.providerMessageId || null,
        deduplicated: true,
      };
    }
  }

  const businessName = String(payload.businessName || "").trim();
  const meetingTitle = String(payload.meetingTitle || "Client Meeting").trim();
  const dateIso = String(payload.meetingDateIso || new Date().toISOString());
  const startTime = String(payload.startTime || "09:00").trim();
  const endTime = String(payload.endTime || "").trim();
  const timezone = String(payload.timezone || "Asia/Kolkata").trim();
  const organizerName = String(payload.organizerName || "SmartMeet").trim();
  const organizerEmail = String(payload.organizerEmail || "").trim();
  const calendarEventUid = String(
    payload.calendarEventUid || `${meetingId}@smartmeet.app`
  ).trim();

  const startDt = combineDateAndTime(dateIso, startTime);
  const endDt = endTime
    ? combineDateAndTime(dateIso, endTime)
    : new Date(startDt.getTime() + 3600000);

  const method = mode === "cancel" ? "CANCEL" : "REQUEST";
  const icsStatus = mode === "cancel" ? "CANCELLED" : "CONFIRMED";
  const icsContent =
    payload.icsContent && payload.icsContent.includes("BEGIN:VCALENDAR")
      ? payload.icsContent
      : generateServerIcs({
          uid: calendarEventUid,
          sequence,
          method,
          status: icsStatus,
          title: meetingTitle,
          description: String(payload.description || ""),
          location: String(payload.location || ""),
          organizerName,
          organizerEmail,
          attendeeName: recipientName,
          attendeeEmail: recipientEmail,
          startIso: startDt.toISOString(),
          endIso: endDt.toISOString(),
          timezone,
        });

  const dateLabel = startDt.toUTCString().split(" ").slice(0, 4).join(" ");
  const timeRangeLabel = endTime ? `${startTime} - ${endTime}` : startTime;
  const actionLabel =
    mode === "cancel"
      ? "Meeting Cancelled"
      : mode === "update"
      ? "Updated Meeting Invitation"
      : "Meeting Invitation";
  const subject = `${actionLabel} — ${
    businessName || recipientName
  } — ${dateLabel}`;

  const html = buildInvitationHtml({
    actionLabel,
    recipientName,
    meetingTitle,
    businessName,
    dateLabel,
    timeRangeLabel,
    location: String(payload.location || ""),
    description: String(payload.description || ""),
    organizerName,
    timezone,
    isCancelled: mode === "cancel",
    rsvpBaseUrl: process.env.CALENDAR_RSVP_BASE_URL,
    meetingId,
    userId: uid,
  });

  const text = buildInvitationPlainText({
    actionLabel,
    recipientName,
    meetingTitle,
    businessName,
    dateLabel,
    timeRangeLabel,
    location: String(payload.location || ""),
    description: String(payload.description || ""),
    organizerName,
    timezone,
  });

  const nowIso = new Date().toISOString();

  // Record initial pending state before calling Resend
  await logRef.set(
    {
      id: logDocId,
      userId: uid,
      organizationId,
      meetingId,
      invitationId: stableInvId,
      recipient: recipientEmail,
      recipientEmail,
      subject,
      provider: "resend",
      status: "pending",
      idempotencyKey,
      retryCount: 0,
      createdAt: nowIso,
      updatedAt: nowIso,
    },
    { merge: true }
  );

  const result = await sendInvitationWithResend(
    {
      recipientEmail,
      organizerDisplayName: organizerName,
      replyToEmail: organizerEmail,
      subject,
      html,
      text,
      icsContent,
      icsMethod: method,
      idempotencyKey,
    },
    {
      apiKey: resendApiKey.value(),
      fromEmail: resendFromEmail.value(),
    }
  );

  const doneIso = new Date().toISOString();
  await logRef.set(
    {
      id: logDocId,
      userId: uid,
      organizationId,
      meetingId,
      invitationId: stableInvId,
      recipient: recipientEmail,
      recipientEmail,
      subject,
      provider: result.provider,
      providerEmailId: result.providerEmailId,
      providerMessageId: result.providerEmailId,
      status: result.status,
      sentAt: result.sentAt,
      errorCode: result.errorCode,
      errorMessage: result.errorMessage,
      retryCount: result.retryCount,
      idempotencyKey,
      updatedAt: doneIso,
    },
    { merge: true }
  );

  await db.collection("calendar_invitations").doc(stableInvId).set(
    {
      id: stableInvId,
      userId: uid,
      organizationId,
      meetingId,
      clientId: payload.clientId || "",
      recipient: recipientEmail,
      recipientEmail,
      recipientName,
      calendarEventUid,
      sequence,
      method,
      status: result.status,
      providerEmailId: result.providerEmailId,
      sentAt: result.sentAt,
      errorCode: result.errorCode,
      errorMessage: result.errorMessage,
      retryCount: result.retryCount,
      updatedAt: doneIso,
    },
    { merge: true }
  );

  if (meetingDoc.exists) {
    await meetingDoc.ref.update({
      invitationStatus: result.status,
      calendarEventUid,
      calendarSequence: sequence,
      updatedAt: doneIso,
    });
  }

  return {
    status: result.status,
    provider: result.provider,
    providerMessageId: result.providerEmailId,
    errorCode: result.errorCode,
    errorMessage: result.errorMessage,
    retryCount: result.retryCount,
  };
}

export const sendMeetingInvitation = onCall(
  { secrets: [resendApiKey] },
  async (request) => {
    if (!request.auth?.uid) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }
    return handleInvitationDispatch(
      "send",
      request.auth.uid,
      (request.data || {}) as InvitationRequestPayload
    );
  }
);

export const updateMeetingInvitation = onCall(
  { secrets: [resendApiKey] },
  async (request) => {
    if (!request.auth?.uid) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }
    return handleInvitationDispatch(
      "update",
      request.auth.uid,
      (request.data || {}) as InvitationRequestPayload
    );
  }
);

export const cancelMeetingInvitation = onCall(
  { secrets: [resendApiKey] },
  async (request) => {
    if (!request.auth?.uid) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }
    return handleInvitationDispatch(
      "cancel",
      request.auth.uid,
      (request.data || {}) as InvitationRequestPayload
    );
  }
);

export const processCalendarResponses = onRequest(
  { secrets: [resendApiKey, resendWebhookSecret] },
  async (req, res) => {
    const db = admin.firestore();
    const nowIso = new Date().toISOString();

    try {
      // 1. Direct RSVP action link (?meetingId=...&userId=...&response=accepted|declined)
      const queryResponse = String(req.query.response || "").toLowerCase();
      const queryMeetingId = String(req.query.meetingId || "").trim();
      const queryUserId = String(req.query.userId || "").trim();

      if (
        queryMeetingId &&
        queryUserId &&
        (queryResponse === "accepted" || queryResponse === "declined")
      ) {
        const invRef = db
          .collection("calendar_invitations")
          .doc(`inv_${queryMeetingId}`);
        const invDoc = await invRef.get();
        if (!invDoc.exists || invDoc.data()?.userId !== queryUserId) {
          res.status(404).send("Invitation not found.");
          return;
        }

        await invRef.update({ status: queryResponse, updatedAt: nowIso });
        await db.collection("meetings").doc(queryMeetingId).update({
          invitationStatus: queryResponse,
          updatedAt: nowIso,
        });

        res.status(200).send(
          `<html><body style="font-family:Inter,sans-serif;background:#FAF9F6;color:#252A30;padding:40px;text-align:center;">
            <h2>Response Recorded</h2>
            <p>Your meeting response (${queryResponse}) has been recorded with SmartMeet.</p>
          </body></html>`
        );
        return;
      }

      // 2. Resend Svix-signed webhook (signature verification mandatory!)
      const svixId = String(req.header("svix-id") || "");
      const svixTimestamp = String(req.header("svix-timestamp") || "");
      const svixSignature = String(req.header("svix-signature") || "");
      const webhookSecret = resendWebhookSecret.value().trim();

      if (!webhookSecret) {
        res.status(503).json({
          ok: false,
          error: "RESEND_WEBHOOK_SECRET is not configured.",
        });
        return;
      }

      const rawPayload = req.rawBody
        ? req.rawBody.toString("utf8")
        : JSON.stringify(req.body || {});

      let verifiedEvent;
      try {
        verifiedEvent = verifyResendWebhookEvent({
          rawPayload,
          svixId,
          svixTimestamp,
          svixSignature,
          webhookSecret,
          apiKey: resendApiKey.value().trim(),
        });
      } catch (sigErr) {
        logger.warn("Rejected invalid Resend webhook signature", {
          error: String(sigErr),
        });
        res.status(401).json({ ok: false, error: "Invalid webhook signature" });
        return;
      }

      // Idempotent webhook event deduplication via Svix eventId
      const webhookRef = db
        .collection("webhook_events")
        .doc(verifiedEvent.eventId);
      if ((await webhookRef.get()).exists) {
        res.status(200).json({ ok: true, deduplicated: true });
        return;
      }

      let mappedStatus: "delivered" | "failed" | null = null;
      if (verifiedEvent.type === "email.delivered") mappedStatus = "delivered";
      if (
        verifiedEvent.type === "email.bounced" ||
        verifiedEvent.type === "email.delivery_delayed" ||
        verifiedEvent.type === "email.failed"
      ) {
        mappedStatus =
          verifiedEvent.type === "email.delivery_delayed" ? null : "failed";
      }

      if (mappedStatus && verifiedEvent.emailId) {
        const logsSnap = await db
          .collection("email_logs")
          .where("providerEmailId", "==", verifiedEvent.emailId)
          .limit(5)
          .get();

        for (const logDoc of logsSnap.docs) {
          const logData = logDoc.data();
          await logDoc.ref.update({
            status: mappedStatus,
            errorCode: mappedStatus === "failed" ? verifiedEvent.type : null,
            updatedAt: nowIso,
          });
          if (logData.meetingId) {
            const mtgId = String(logData.meetingId);
            await db
              .collection("meetings")
              .doc(mtgId)
              .update({ invitationStatus: mappedStatus, updatedAt: nowIso })
              .catch(() => undefined);
            await db
              .collection("calendar_invitations")
              .doc(`inv_${mtgId}`)
              .update({ status: mappedStatus, updatedAt: nowIso })
              .catch(() => undefined);
          }
        }
      }

      await webhookRef.set({
        id: verifiedEvent.eventId,
        type: verifiedEvent.type,
        emailId: verifiedEvent.emailId,
        processedAt: nowIso,
      });

      res.status(200).json({ ok: true });
    } catch (err) {
      logger.error("processCalendarResponses failed", { error: String(err) });
      res.status(500).json({ ok: false, error: "Internal processing error" });
    }
  }
);
