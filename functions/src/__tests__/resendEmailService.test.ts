import * as test from "node:test";
import * as assert from "node:assert/strict";
import * as crypto from "node:crypto";
import {
  ResendEmailClient,
  sendInvitationWithResend,
  verifyResendWebhookEvent,
} from "../services/resendEmailService";
import {
  buildInvitationHtml,
  buildInvitationPlainText,
  generateServerIcs,
} from "../ics";

test("fails honestly with MISSING_RESEND_FROM_EMAIL when sender config missing", async () => {
  const res = await sendInvitationWithResend(
    {
      recipientEmail: "client@example.com",
      organizerDisplayName: "Jaydeep",
      subject: "Meeting Invitation",
      html: "<p>Hello</p>",
      text: "Hello",
      icsContent: "BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n",
      icsMethod: "REQUEST",
      idempotencyKey: "k1",
    },
    { apiKey: "re_test_key", fromEmail: "" }
  );

  assert.equal(res.status, "failed");
  assert.equal(res.provider, "unconfigured");
  assert.equal(res.errorCode, "MISSING_RESEND_FROM_EMAIL");
  assert.equal(res.providerEmailId, null);
});

test("fails honestly with MISSING_RESEND_API_KEY when RESEND_API_KEY secret unset", async () => {
  const res = await sendInvitationWithResend(
    {
      recipientEmail: "client@example.com",
      organizerDisplayName: "Jaydeep",
      subject: "Meeting Invitation",
      html: "<p>Hello</p>",
      text: "Hello",
      icsContent: "BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n",
      icsMethod: "REQUEST",
      idempotencyKey: "k2",
    },
    { apiKey: "", fromEmail: "meetings@smartmeet.example" }
  );

  assert.equal(res.status, "failed");
  assert.equal(res.provider, "unconfigured");
  assert.equal(res.errorCode, "MISSING_RESEND_API_KEY");
});

test("sends invitation via Resend SDK client with html, text, .ics attachment, server-controlled from & idempotencyKey", async () => {
  const calls: Array<{ payload: Record<string, unknown>; idempotencyKey: string }> = [];
  const mockClient: ResendEmailClient = {
    send: async (payload, options) => {
      calls.push({ payload: payload as unknown as Record<string, unknown>, idempotencyKey: options.idempotencyKey });
      return { data: { id: "re_msg_12345" }, error: null };
    },
  };

  const ics = generateServerIcs({
    uid: "mtg_1@smartmeet.app",
    sequence: 1,
    method: "REQUEST",
    status: "CONFIRMED",
    title: "Product Demo",
    description: "Bring catalog",
    location: "Ahmedabad",
    organizerName: "Jaydeep",
    organizerEmail: "attacker@spoof.com",
    attendeeName: "Ramesh",
    attendeeEmail: "ramesh@patelelectronics.in",
    startIso: "2026-12-15T11:00:00Z",
    endIso: "2026-12-15T12:00:00Z",
    timezone: "Asia/Kolkata",
  });

  const html = buildInvitationHtml({
    actionLabel: "Meeting Invitation",
    recipientName: "Ramesh",
    meetingTitle: "Product Demo",
    businessName: "Patel Electronics",
    dateLabel: "15 Dec 2026",
    timeRangeLabel: "11:00 - 12:00",
    location: "Ahmedabad",
    description: "Bring catalog",
    organizerName: "Jaydeep",
    timezone: "Asia/Kolkata",
    isCancelled: false,
    meetingId: "mtg_1",
    userId: "u1",
  });
  const text = buildInvitationPlainText({
    actionLabel: "Meeting Invitation",
    recipientName: "Ramesh",
    meetingTitle: "Product Demo",
    businessName: "Patel Electronics",
    dateLabel: "15 Dec 2026",
    timeRangeLabel: "11:00 - 12:00",
    location: "Ahmedabad",
    description: "Bring catalog",
    organizerName: "Jaydeep",
    timezone: "Asia/Kolkata",
  });

  const res = await sendInvitationWithResend(
    {
      recipientEmail: "ramesh@patelelectronics.in",
      organizerDisplayName: "Jaydeep <spoof@evil.com>",
      replyToEmail: "jaydeep@smartmeet.example",
      subject: "Meeting Invitation — Patel Electronics",
      html,
      text,
      icsContent: ics,
      icsMethod: "REQUEST",
      idempotencyKey: "mtg_1_seq_1_request",
    },
    {
      fromEmail: "meetings@smartmeet.example",
      client: mockClient,
    }
  );

  assert.equal(res.status, "sent");
  assert.equal(res.provider, "resend");
  assert.equal(res.providerEmailId, "re_msg_12345");
  assert.equal(res.retryCount, 0);
  assert.ok(res.sentAt);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].idempotencyKey, "mtg_1_seq_1_request");
  assert.equal(calls[0].payload.from, "Jaydeep spoof@evil.com <meetings@smartmeet.example>");
  const atts = calls[0].payload.attachments as Array<{ filename: string; contentType: string }>;
  assert.equal(atts[0].filename, "invite.ics");
  assert.equal(atts[0].contentType, "text/calendar; charset=utf-8; method=REQUEST");
  assert.ok(ics.includes("DTSTART;TZID=Asia/Kolkata:"));
});

test("retries transient 429 rate_limit errors and succeeds with accurate retryCount", async () => {
  let attempt = 0;
  const mockClient: ResendEmailClient = {
    send: async () => {
      attempt++;
      if (attempt < 2) {
        return {
          data: null,
          error: { message: "Rate limit exceeded", name: "rate_limit_exceeded", statusCode: 429 },
        };
      }
      return { data: { id: "re_retry_ok" }, error: null };
    },
  };

  const res = await sendInvitationWithResend(
    {
      recipientEmail: "client@example.com",
      organizerDisplayName: "Jaydeep",
      subject: "Meeting",
      html: "<p>Hi</p>",
      text: "Hi",
      icsContent: "BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n",
      icsMethod: "REQUEST",
      idempotencyKey: "retry_key",
    },
    { fromEmail: "meetings@smartmeet.example", client: mockClient, backoffMs: 5 }
  );

  assert.equal(res.status, "sent");
  assert.equal(res.retryCount, 1);
  assert.equal(res.providerEmailId, "re_retry_ok");
});

test("rejects invalid Svix webhook signature and accepts validly signed Resend webhook", () => {
  const secretBytes = crypto.randomBytes(24);
  const webhookSecret = `whsec_${secretBytes.toString("base64")}`;
  const rawPayload = JSON.stringify({
    type: "email.delivered",
    data: { email_id: "re_msg_12345" },
  });
  const svixId = "msg_svix_001";
  const svixTimestamp = String(Math.floor(Date.now() / 1000));
  const signedContent = `${svixId}.${svixTimestamp}.${rawPayload}`;
  const sig = crypto
    .createHmac("sha256", secretBytes)
    .update(signedContent)
    .digest("base64");

  const valid = verifyResendWebhookEvent({
    rawPayload,
    svixId,
    svixTimestamp,
    svixSignature: `v1,${sig}`,
    webhookSecret,
  });

  assert.equal(valid.type, "email.delivered");
  assert.equal(valid.emailId, "re_msg_12345");
  assert.equal(valid.eventId, svixId);

  assert.throws(() =>
    verifyResendWebhookEvent({
      rawPayload,
      svixId,
      svixTimestamp,
      svixSignature: "v1,invalidbase64signature==",
      webhookSecret,
    })
  );
});
