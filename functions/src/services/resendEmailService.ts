import { defineSecret, defineString } from "firebase-functions/params";
import { Resend } from "resend";

// Secret credential parameters (managed strictly via `firebase functions:secrets:set`)
export const resendApiKey = defineSecret("RESEND_API_KEY");
export const resendWebhookSecret = defineSecret("RESEND_WEBHOOK_SECRET");

// Non-secret sender configuration (configured via environment / params, e.g. meetings@yourdomain.com)
export const resendFromEmail = defineString("RESEND_FROM_EMAIL", {
  default: "",
});

export interface ResendEmailClient {
  send(
    payload: {
      from: string;
      to: string[];
      replyTo?: string;
      subject: string;
      html: string;
      text: string;
      attachments: Array<{
        filename: string;
        content: Buffer;
        contentType: string;
      }>;
    },
    options: { idempotencyKey: string }
  ): Promise<{
    data: { id: string } | null;
    error: { message: string; name?: string; statusCode?: number | null } | null;
  }>;
}

export interface SendInvitationEmailInput {
  recipientEmail: string;
  organizerDisplayName: string;
  replyToEmail?: string;
  subject: string;
  html: string;
  text: string;
  icsContent: string;
  icsMethod: "REQUEST" | "CANCEL";
  idempotencyKey: string;
  senderEmailOverride?: string;
}

export interface SendInvitationEmailResult {
  status: "sent" | "failed";
  provider: "resend" | "unconfigured";
  providerEmailId: string | null;
  errorCode: string | null;
  errorMessage: string | null;
  retryCount: number;
  sentAt: string | null;
}

const SIMPLE_EMAIL_RE = /^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$/;

function sanitizeDisplayName(raw: string): string {
  return raw.replace(/[\r\n<>"]/g, "").trim() || "SmartMeet";
}

function isRetryableResendError(name?: string, statusCode?: number | null): boolean {
  if (typeof statusCode === "number") {
    return statusCode === 429 || statusCode >= 500;
  }
  const n = (name || "").toLowerCase();
  return n.includes("rate_limit") || n.includes("application_error");
}

export function createSdkEmailClient(apiKey: string): ResendEmailClient {
  const sdk = new Resend(apiKey);
  return {
    send: async (payload, options) => {
      const resp = await sdk.emails.send(
        {
          from: payload.from,
          to: payload.to,
          replyTo: payload.replyTo,
          subject: payload.subject,
          html: payload.html,
          text: payload.text,
          attachments: payload.attachments,
        },
        { idempotencyKey: options.idempotencyKey }
      );
      return {
        data: resp.data ? { id: resp.data.id } : null,
        error: resp.error
          ? {
              message: resp.error.message,
              name: resp.error.name,
              statusCode:
                "statusCode" in resp.error
                  ? (resp.error.statusCode as number | null)
                  : null,
            }
          : null,
      };
    },
  };
}

export async function sendInvitationWithResend(
  input: SendInvitationEmailInput,
  options?: {
    apiKey?: string;
    fromEmail?: string;
    client?: ResendEmailClient;
    maxAttempts?: number;
    backoffMs?: number;
  }
): Promise<SendInvitationEmailResult> {
  const fromEmail = (
    options?.fromEmail ??
    input.senderEmailOverride ??
    process.env.RESEND_FROM_EMAIL ??
    ""
  ).trim();

  if (!SIMPLE_EMAIL_RE.test(fromEmail)) {
    return {
      status: "failed",
      provider: "unconfigured",
      providerEmailId: null,
      errorCode: "MISSING_RESEND_FROM_EMAIL",
      errorMessage:
        "Verified sender address RESEND_FROM_EMAIL is not configured in Functions parameters.",
      retryCount: 0,
      sentAt: null,
    };
  }

  let client = options?.client;
  if (!client) {
    const key = (options?.apiKey ?? "").trim();
    if (!key) {
      return {
        status: "failed",
        provider: "unconfigured",
        providerEmailId: null,
        errorCode: "MISSING_RESEND_API_KEY",
        errorMessage:
          "Secret RESEND_API_KEY is not configured in Firebase Functions Secrets.",
        retryCount: 0,
        sentAt: null,
      };
    }
    client = createSdkEmailClient(key);
  }

  const maxAttempts = options?.maxAttempts ?? 3;
  const backoffMs = options?.backoffMs ?? 300;
  const safeOrganizer = sanitizeDisplayName(input.organizerDisplayName);
  const replyTo =
    input.replyToEmail && SIMPLE_EMAIL_RE.test(input.replyToEmail.trim())
      ? input.replyToEmail.trim()
      : undefined;

  let lastCode: string | null = null;
  let lastMessage: string | null = null;
  let retryCount = 0;

  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      const resp = await client.send(
        {
          from: `${safeOrganizer} <${fromEmail}>`,
          to: [input.recipientEmail],
          replyTo,
          subject: input.subject,
          html: input.html,
          text: input.text,
          attachments: [
            {
              filename: "invite.ics",
              content: Buffer.from(input.icsContent, "utf8"),
              contentType: `text/calendar; charset=utf-8; method=${input.icsMethod}`,
            },
          ],
        },
        { idempotencyKey: input.idempotencyKey }
      );

      if (!resp.error && resp.data?.id) {
        return {
          status: "sent",
          provider: "resend",
          providerEmailId: resp.data.id,
          errorCode: null,
          errorMessage: null,
          retryCount,
          sentAt: new Date().toISOString(),
        };
      }

      lastCode = resp.error?.name || "RESEND_ERROR";
      lastMessage = resp.error?.message || "Unknown Resend API error";

      if (
        attempt < maxAttempts &&
        isRetryableResendError(resp.error?.name, resp.error?.statusCode)
      ) {
        retryCount++;
        await new Promise((r) => setTimeout(r, backoffMs * attempt));
        continue;
      }
      break;
    } catch (err) {
      lastCode = "NETWORK_EXCEPTION";
      lastMessage = err instanceof Error ? err.message : String(err);
      if (attempt < maxAttempts) {
        retryCount++;
        await new Promise((r) => setTimeout(r, backoffMs * attempt));
        continue;
      }
    }
  }

  return {
    status: "failed",
    provider: "resend",
    providerEmailId: null,
    errorCode: lastCode,
    errorMessage: lastMessage,
    retryCount,
    sentAt: null,
  };
}

export interface VerifiedResendWebhookEvent {
  type: string;
  emailId: string;
  eventId: string;
}

export function verifyResendWebhookEvent(params: {
  rawPayload: string;
  svixId: string;
  svixTimestamp: string;
  svixSignature: string;
  webhookSecret: string;
  apiKey?: string;
}): VerifiedResendWebhookEvent {
  const { rawPayload, svixId, svixTimestamp, svixSignature, webhookSecret } = params;
  if (!svixId || !svixTimestamp || !svixSignature || !webhookSecret) {
    throw new Error("Missing required Svix webhook signature headers or secret.");
  }
  const sdk = new Resend(params.apiKey || "re_webhook_verify_only");
  const verified = sdk.webhooks.verify({
    payload: rawPayload,
    headers: {
      id: svixId,
      timestamp: svixTimestamp,
      signature: svixSignature,
    },
    webhookSecret,
  }) as unknown as {
    type?: string;
    data?: { email_id?: string };
  };

  const emailId = String(verified.data?.email_id || "").trim();
  const type = String(verified.type || "").toLowerCase();
  if (!type) {
    throw new Error("Webhook payload missing event type.");
  }
  return {
    type,
    emailId,
    eventId: svixId,
  };
}
