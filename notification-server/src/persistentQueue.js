import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { resolveStaffNotificationRecipient } from './recipientResolver.js';
import { buildNotificationTemplate } from './templates.js';

export const INVALID_FCM_ERROR_CODES = new Set([
  'messaging/invalid-registration-token',
  'messaging/registration-token-not-registered',
  'messaging/mismatched-credential',
]);

export const TRANSIENT_FCM_ERROR_CODES = new Set([
  'messaging/internal-error',
  'messaging/server-unavailable',
  'messaging/quota-exceeded',
  'messaging/unavailable',
]);

const RETRY_DELAYS_MS = [5_000, 15_000, 45_000, 120_000, 300_000];

export function maskToken(token) {
  const s = String(token || '');
  if (s.length <= 12) return '***';
  return `${s.slice(0, 8)}...${s.slice(-4)}`;
}

export function isValidFcmToken(token) {
  if (typeof token !== 'string') return false;
  const trimmed = token.trim();
  return trimmed.length >= 20 && !/\s/.test(trimmed);
}

function isAlreadyExistsError(err) {
  const code = err?.code;
  return code === 6 || code === 'already-exists' || /ALREADY_EXISTS/i.test(String(err?.message || ''));
}

export class PersistentNotificationQueue {
  constructor({
    db,
    messaging,
    dryRun = false,
    leaseMs = 30_000,
    maxRetries = 5,
    workerId = `srv_${randomUUID().slice(0, 8)}`,
    logger = console,
  }) {
    this.db = db;
    this.messaging = messaging;
    this.dryRun = dryRun;
    this.leaseMs = leaseMs;
    this.maxRetries = maxRetries;
    this.workerId = workerId;
    this.logger = logger;
    this.recentLogs = [];
    this.stats = {
      enqueued: 0,
      deduplicated: 0,
      sent: 0,
      partially_sent: 0,
      retrying: 0,
      failed: 0,
      no_tokens: 0,
      no_recipient: 0,
      lastRunAt: null,
    };
  }

  _recordDiagnostic(entry) {
    this.recentLogs.unshift(entry);
    if (this.recentLogs.length > 100) {
      this.recentLogs.length = 100;
    }
    this.logger.log(JSON.stringify(entry));
  }

  /**
   * Atomically creates a persistent event document in `notification_events/{eventId}`.
   * Duplicate writes with the same eventId return `{ enqueued: false, deduplicated: true }`.
   */
  async enqueueEvent(eventInput) {
    const eventId = String(eventInput.eventId || '').trim();
    if (!eventId) {
      throw new Error('eventId is required');
    }
    const ref = this.db.collection('notification_events').doc(eventId);
    const nowMs = Date.now();
    const nowIso = new Date(nowMs).toISOString();

    const doc = {
      id: eventId,
      eventId,
      eventType: eventInput.eventType,
      activityType: eventInput.activityType || eventInput.eventType,
      recipientMode: eventInput.recipientMode || 'staff_head_or_admin',
      directRecipientId: eventInput.directRecipientId || null,
      companyId: String(eventInput.companyId || ''),
      staffId: String(eventInput.staffId || ''),
      staffName: String(eventInput.staffName || ''),
      entityType: String(eventInput.entityType || ''),
      entityId: String(eventInput.entityId || ''),
      visitId: String(eventInput.visitId || ''),
      meetingId: String(eventInput.meetingId || ''),
      followUpId: String(eventInput.followUpId || ''),
      clientId: String(eventInput.clientId || ''),
      clientName: String(eventInput.clientName || ''),
      businessName: String(eventInput.businessName || ''),
      statusValue: String(eventInput.status || ''),
      note: String(eventInput.note || ''),
      eventTeamId: String(eventInput.eventTeamId || ''),
      eventManagerId: String(eventInput.eventManagerId || ''),
      status: 'pending',
      attempts: 0,
      nextRetryAtMs: nowMs,
      leaseOwner: null,
      leaseExpiresAtMs: 0,
      resolvedRecipientId: null,
      resolutionReason: null,
      fcmMessageIds: [],
      errorCodes: [],
      lastError: null,
      createdAt: nowIso,
      updatedAt: nowIso,
    };

    try {
      await ref.create(doc);
      this.stats.enqueued += 1;
      return { enqueued: true, deduplicated: false, eventId, ref };
    } catch (err) {
      if (isAlreadyExistsError(err)) {
        this.stats.deduplicated += 1;
        return { enqueued: false, deduplicated: true, eventId, ref };
      }
      throw err;
    }
  }

  /**
   * Acquires an atomic processing lease so restarting or multiple workers never double-send.
   */
  async acquireLease(eventId) {
    const ref = this.db.collection('notification_events').doc(eventId);
    return this.db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return null;
      const data = snap.data();
      const nowMs = Date.now();
      const status = data.status;

      if (
        status === 'sent' ||
        status === 'partially_sent' ||
        status === 'failed' ||
        status === 'no_tokens' ||
        status === 'no_recipient'
      ) {
        return null;
      }
      if (status === 'processing' && Number(data.leaseExpiresAtMs || 0) > nowMs) {
        return null;
      }
      if (status === 'retrying' && Number(data.nextRetryAtMs || 0) > nowMs) {
        return null;
      }

      const nextAttempts = Number(data.attempts || 0) + 1;
      tx.update(ref, {
        status: 'processing',
        attempts: nextAttempts,
        leaseOwner: this.workerId,
        leaseExpiresAtMs: nowMs + this.leaseMs,
        updatedAt: new Date(nowMs).toISOString(),
      });
      return { ...data, attempts: nextAttempts };
    });
  }

  async fetchActiveTokensForUser(userId) {
    const tokenSet = new Set();
    const deviceRefsByToken = new Map();

    const devicesSnap = await this.db
      .collection(`users/${userId}/devices`)
      .get();
    for (const d of devicesSnap.docs) {
      const data = d.data();
      if (data?.isActive === false || data?.active === false) continue;
      const token = String(data?.fcmToken || '').trim();
      if (isValidFcmToken(token)) {
        tokenSet.add(token);
        deviceRefsByToken.set(token, d.ref);
      }
    }

    const userSnap = await this.db.doc(`users/${userId}`).get();
    const userData = userSnap.data() || {};
    const legacyTokens = Array.isArray(userData.fcmTokens) ? userData.fcmTokens : [];
    for (const t of legacyTokens) {
      if (isValidFcmToken(t)) {
        tokenSet.add(t.trim());
      }
    }

    return {
      tokens: Array.from(tokenSet),
      deviceRefsByToken,
      userRef: this.db.doc(`users/${userId}`),
    };
  }

  async cleanupInvalidTokens(userId, invalidTokens, deviceRefsByToken) {
    if (!invalidTokens.length) return;
    const nowIso = new Date().toISOString();
    const batch = this.db.batch();
    batch.set(
      this.db.doc(`users/${userId}`),
      { fcmTokens: FieldValue.arrayRemove(...invalidTokens), updatedAt: nowIso },
      { merge: true },
    );
    for (const tok of invalidTokens) {
      const ref = deviceRefsByToken.get(tok);
      if (ref) {
        batch.set(
          ref,
          { isActive: false, active: false, fcmToken: '', updatedAt: nowIso },
          { merge: true },
        );
      }
    }
    await batch.commit();
  }

  async processEvent(eventId) {
    const claimed = await this.acquireLease(eventId);
    if (!claimed) return { skipped: true, eventId };

    const ref = this.db.collection('notification_events').doc(eventId);
    const nowMs = Date.now();
    const nowIso = new Date(nowMs).toISOString();

    let recipientId = null;
    let resolutionReason = 'unresolved';
    let staffName = claimed.staffName || 'Staff';
    let failureReason = '';

    try {
      if (claimed.recipientMode === 'direct_user' && claimed.directRecipientId) {
        const directSnap = await this.db
          .doc(`companies/${claimed.companyId}/employees/${claimed.directRecipientId}`)
          .get();
        if (directSnap.exists && directSnap.data()?.isActive !== false) {
          recipientId = claimed.directRecipientId;
          resolutionReason = 'direct_user';
        } else {
          failureReason = 'direct_recipient_inactive_or_cross_company';
        }
      } else {
        const res = await resolveStaffNotificationRecipient(this.db, {
          companyId: claimed.companyId,
          staffId: claimed.staffId,
          eventTeamId: claimed.eventTeamId,
          eventManagerId: claimed.eventManagerId,
        });
        recipientId = res.recipientId;
        resolutionReason = res.resolutionReason;
        staffName = res.staffName || staffName;
        failureReason = res.failureReason || '';
      }

      const tpl = buildNotificationTemplate({
        ...claimed,
        staffName,
        status: claimed.statusValue,
      });

      if (claimed.eventType === 'visit_approved') {
        tpl.title = `Visit Approved: ${claimed.businessName || claimed.clientName || 'Client'}`;
        tpl.body = claimed.note || 'Your manager approved this visit.';
      } else if (claimed.eventType === 'visit_rejected') {
        tpl.title = `Visit Rejected: ${claimed.businessName || claimed.clientName || 'Client'}`;
        tpl.body = claimed.note || 'Your manager rejected this visit. Tap to inspect details.';
      }

      if (!recipientId) {
        const noRecipientReason =
          failureReason || 'no_active_authorized_head_or_company_admin';
        await ref.update({
          status: 'no_recipient',
          deliveryStatus: 'no_recipient',
          resolvedRecipientId: null,
          resolutionReason: 'no_recipient',
          tokenCount: 0,
          successCount: 0,
          failureCount: 0,
          errorCodes: ['NO_RECIPIENT'],
          lastError: noRecipientReason,
          leaseOwner: null,
          leaseExpiresAtMs: 0,
          completedAt: nowIso,
          updatedAt: nowIso,
        });
        this.stats.no_recipient += 1;
        this.stats.lastRunAt = nowIso;
        this._recordDiagnostic({
          timestamp: nowIso,
          eventId,
          activityType: claimed.activityType,
          eventType: claimed.eventType,
          companyId: claimed.companyId,
          actorId: claimed.staffId,
          staffId: claimed.staffId,
          resolvedRecipientId: null,
          resolutionReason: 'no_recipient',
          activeTokenCount: 0,
          fcmMessageIds: [],
          successCount: 0,
          failureCount: 0,
          errorCodes: ['NO_RECIPIENT'],
          lastError: noRecipientReason,
          retryStatus: 'no_recipient',
        });
        return {
          eventId,
          status: 'no_recipient',
          deliveryStatus: 'no_recipient',
          recipientId: null,
          resolutionReason: 'no_recipient',
          errorCodes: ['NO_RECIPIENT'],
          lastError: noRecipientReason,
        };
      }

      const { tokens, deviceRefsByToken } = await this.fetchActiveTokensForUser(recipientId);
      const initialDeliveryStatus = tokens.length ? 'processing' : 'no_tokens';
      const structuredMetadata = {
        staffName,
        recipientResolution: resolutionReason,
        ...(claimed.note ? { note: claimed.note } : {}),
        ...(claimed.statusValue ? { status: claimed.statusValue } : {}),
      };

      // Persist in-app notification record first (idempotent via eventId) so Admin/Head sees it immediately even if no_tokens
      const notificationDoc = {
        id: eventId,
        eventId,
        userId: recipientId,
        actorId: claimed.staffId,
        recipientId,
        actorStaffId: claimed.staffId,
        actorStaffName: staffName,
        companyId: claimed.companyId,
        organizationId: claimed.companyId,
        eventType: claimed.eventType,
        type: claimed.eventType,
        title: tpl.title,
        body: tpl.body,
        entityType: claimed.entityType || claimed.activityType,
        entityId:
          claimed.entityId ||
          claimed.visitId ||
          claimed.meetingId ||
          claimed.followUpId ||
          claimed.clientId ||
          eventId,
        visitId: claimed.visitId || null,
        meetingId: claimed.meetingId || null,
        followupId: claimed.followUpId || null,
        followUpId: claimed.followUpId || null,
        clientId: claimed.clientId || null,
        navigationRoute: tpl.navigationRoute,
        channelId: tpl.channelId,
        recipientResolution: resolutionReason,
        isRead: false,
        deliveryStatus: initialDeliveryStatus,
        metadata: structuredMetadata,
        scheduledAt: nowIso,
        createdAt: claimed.createdAt || nowIso,
        updatedAt: nowIso,
      };

      await this.db
        .doc(`companies/${claimed.companyId}/notifications/${eventId}`)
        .set(notificationDoc, { merge: true });
      await this.db
        .doc(`notifications/${eventId}`)
        .set(notificationDoc, { merge: true });

      if (tokens.length === 0) {
        await ref.update({
          status: 'no_tokens',
          deliveryStatus: 'no_tokens',
          resolvedRecipientId: recipientId,
          resolutionReason,
          tokenCount: 0,
          successCount: 0,
          failureCount: 0,
          errorCodes: ['NO_ACTIVE_DEVICE_TOKENS'],
          lastError: `Recipient ${recipientId} has 0 active FCM device tokens`,
          leaseOwner: null,
          leaseExpiresAtMs: 0,
          completedAt: nowIso,
          updatedAt: nowIso,
        });
        this.stats.no_tokens += 1;
        this.stats.lastRunAt = nowIso;
        this._recordDiagnostic({
          timestamp: nowIso,
          eventId,
          activityType: claimed.activityType,
          eventType: claimed.eventType,
          companyId: claimed.companyId,
          actorId: claimed.staffId,
          staffId: claimed.staffId,
          resolvedRecipientId: recipientId,
          resolutionReason,
          activeTokenCount: 0,
          fcmMessageIds: [],
          successCount: 0,
          failureCount: 0,
          errorCodes: ['NO_ACTIVE_DEVICE_TOKENS'],
          retryStatus: 'no_tokens',
        });
        return {
          eventId,
          status: 'no_tokens',
          deliveryStatus: 'no_tokens',
          recipientId,
          resolutionReason,
          successCount: 0,
          failureCount: 0,
        };
      }

      const dataPayload = {
        eventId,
        notificationId: eventId,
        eventType: claimed.eventType,
        type: claimed.eventType,
        activityType: claimed.activityType,
        companyId: claimed.companyId,
        organizationId: claimed.companyId,
        actorId: claimed.staffId,
        staffId: claimed.staffId,
        staffName,
        recipientId,
        recipientResolution: resolutionReason,
        entityType: claimed.entityType || claimed.activityType,
        entityId:
          claimed.entityId ||
          claimed.visitId ||
          claimed.meetingId ||
          claimed.followUpId ||
          claimed.clientId ||
          eventId,
        navigationRoute: tpl.navigationRoute,
        channelId: tpl.channelId,
        title: tpl.title,
        body: tpl.body,
        deliveryStatus: 'sent',
        metadata: JSON.stringify(structuredMetadata),
        createdAt: nowIso,
        click_action: 'FLUTTER_NOTIFICATION_CLICK',
        ...(claimed.visitId ? { visitId: claimed.visitId } : {}),
        ...(claimed.meetingId ? { meetingId: claimed.meetingId } : {}),
        ...(claimed.followUpId
          ? { followUpId: claimed.followUpId, followupId: claimed.followUpId }
          : {}),
        ...(claimed.clientId ? { clientId: claimed.clientId } : {}),
      };

      let batchResult;
      if (this.dryRun) {
        batchResult = {
          successCount: tokens.length,
          failureCount: 0,
          responses: tokens.map((_, idx) => ({
            success: true,
            messageId: `dry-run-${eventId}-${idx}`,
          })),
        };
      } else {
        batchResult = await this.messaging.sendEachForMulticast({
          tokens,
          notification: {
            title: tpl.title,
            body: tpl.body,
          },
          data: dataPayload,
          android: {
            priority: 'high',
            notification: {
              channelId: tpl.channelId,
              sound: 'default',
              icon: 'ic_stat_smartmeet',
              clickAction: 'FLUTTER_NOTIFICATION_CLICK',
            },
          },
          apns: {
            headers: { 'apns-priority': '10' },
            payload: { aps: { sound: 'default', badge: 1 } },
          },
          webpush: {
            headers: { Urgency: 'high' },
            notification: {
              title: tpl.title,
              body: tpl.body,
              icon: '/icons/Icon-192.png',
              badge: '/icons/Icon-192.png',
              tag: eventId,
              requireInteraction: true,
              data: dataPayload,
            },
          },
        });
      }

      const invalidTokens = [];
      const messageIds = [];
      const errorCodes = [];
      let transientFailure = false;

      batchResult.responses.forEach((resp, idx) => {
        const tok = tokens[idx];
        if (resp.success) {
          if (resp.messageId) messageIds.push(resp.messageId);
        } else {
          const code = resp.error?.code || 'unknown_fcm_error';
          errorCodes.push(code);
          if (INVALID_FCM_ERROR_CODES.has(code)) {
            invalidTokens.push(tok);
          } else if (TRANSIENT_FCM_ERROR_CODES.has(code)) {
            transientFailure = true;
          }
        }
      });

      if (invalidTokens.length > 0) {
        await this.cleanupInvalidTokens(recipientId, invalidTokens, deviceRefsByToken);
      }

      const successCount = batchResult.successCount;
      const failureCount = batchResult.failureCount;

      if (successCount === 0 && transientFailure) {
        return await this._scheduleRetryOrFail(ref, claimed, {
          recipientId,
          resolutionReason,
          errorCodes,
          lastError: `Transient FCM failures: ${errorCodes.join(', ')}`,
          tokenCount: tokens.length,
          messageIds,
          successCount,
          failureCount,
        });
      }

      const finalStatus =
        successCount > 0 && failureCount === 0
          ? 'sent'
          : successCount > 0
            ? 'partially_sent'
            : 'failed';

      await ref.update({
        status: finalStatus,
        deliveryStatus: finalStatus,
        resolvedRecipientId: recipientId,
        resolutionReason,
        tokenCount: tokens.length,
        successCount,
        failureCount,
        fcmMessageIds: messageIds,
        errorCodes,
        invalidTokensRemoved: invalidTokens.length,
        leaseOwner: null,
        leaseExpiresAtMs: 0,
        completedAt: nowIso,
        updatedAt: nowIso,
      });

      const deliveryPatch = {
        deliveryStatus: finalStatus,
        fcmDeliveryStatus: finalStatus,
        fcmMessageIds: messageIds,
        updatedAt: nowIso,
      };
      await this.db
        .doc(`companies/${claimed.companyId}/notifications/${eventId}`)
        .set(deliveryPatch, { merge: true });
      await this.db
        .doc(`notifications/${eventId}`)
        .set(deliveryPatch, { merge: true });

      this.stats[finalStatus] += 1;
      this.stats.lastRunAt = nowIso;

      this._recordDiagnostic({
        timestamp: nowIso,
        eventId,
        activityType: claimed.activityType,
        eventType: claimed.eventType,
        companyId: claimed.companyId,
        staffId: claimed.staffId,
        resolvedRecipientId: recipientId,
        resolutionReason,
        activeTokenCount: tokens.length,
        maskedTokens: tokens.map(maskToken),
        fcmMessageIds: messageIds,
        successCount,
        failureCount,
        errorCodes,
        retryStatus: finalStatus,
      });

      return {
        eventId,
        status: finalStatus,
        recipientId,
        resolutionReason,
        successCount,
        failureCount,
        messageIds,
      };
    } catch (err) {
      return await this._scheduleRetryOrFail(ref, claimed, {
        recipientId,
        resolutionReason,
        errorCodes: ['PROCESSING_EXCEPTION'],
        lastError: err instanceof Error ? err.message : String(err),
        tokenCount: 0,
      });
    }
  }

  async _scheduleRetryOrFail(
    ref,
    claimed,
    {
      recipientId,
      resolutionReason,
      errorCodes,
      lastError,
      tokenCount = 0,
      messageIds = [],
      successCount = 0,
      failureCount = 0,
    },
  ) {
    const nowMs = Date.now();
    const nowIso = new Date(nowMs).toISOString();
    const attempts = Number(claimed.attempts || 1);
    const shouldRetry = attempts <= this.maxRetries;
    const delayMs =
      RETRY_DELAYS_MS[Math.min(attempts - 1, RETRY_DELAYS_MS.length - 1)];
    const nextStatus = shouldRetry ? 'retrying' : 'failed';

    await ref.update({
      status: nextStatus,
      resolvedRecipientId: recipientId,
      resolutionReason,
      tokenCount,
      successCount,
      failureCount,
      fcmMessageIds: messageIds,
      errorCodes,
      lastError,
      nextRetryAtMs: shouldRetry ? nowMs + delayMs : 0,
      leaseOwner: null,
      leaseExpiresAtMs: 0,
      updatedAt: nowIso,
    });

    this.stats[nextStatus] += 1;
    this.stats.lastRunAt = nowIso;

    this._recordDiagnostic({
      timestamp: nowIso,
      eventId: claimed.eventId,
      activityType: claimed.activityType,
      eventType: claimed.eventType,
      companyId: claimed.companyId,
      staffId: claimed.staffId,
      resolvedRecipientId: recipientId,
      resolutionReason,
      activeTokenCount: tokenCount,
      fcmMessageIds: messageIds,
      successCount,
      failureCount,
      errorCodes,
      lastError,
      retryStatus: nextStatus,
      attempt: attempts,
    });

    return {
      eventId: claimed.eventId,
      status: nextStatus,
      recipientId,
      resolutionReason,
      errorCodes,
      lastError,
    };
  }

  /**
   * Picks up any `pending`, due `retrying`, or expired-lease `processing` events
   * persisted in Firestore (handles server restart recovery & exponential retries).
   */
  async processDueEvents(limit = 25) {
    const snap = await this.db
      .collection('notification_events')
      .where('status', 'in', ['pending', 'retrying', 'processing'])
      .limit(limit)
      .get();

    const nowMs = Date.now();
    const dueIds = [];
    for (const doc of snap.docs) {
      const d = doc.data();
      if (d.status === 'pending') dueIds.push(doc.id);
      else if (d.status === 'retrying' && Number(d.nextRetryAtMs || 0) <= nowMs) {
        dueIds.push(doc.id);
      } else if (
        d.status === 'processing' &&
        Number(d.leaseExpiresAtMs || 0) <= nowMs
      ) {
        dueIds.push(doc.id);
      }
    }

    const results = [];
    for (const id of dueIds) {
      results.push(await this.processEvent(id));
    }
    return results;
  }
}
