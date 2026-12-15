import {
  classifyCalendarChange,
  classifyClientChange,
  classifyFollowupChange,
  classifyMeetingChange,
  classifyVisitChange,
} from './eventClassifier.js';

function classifyAttachmentDoc(id, before, after) {
  if (before || !after) return [];
  const staffId = String(after.userId || '').trim();
  const companyId = String(after.companyId || after.organizationId || '').trim();
  if (!staffId || !companyId) return [];
  const meetingId = String(after.meetingId || '');
  const visitId = String(after.visitId || '');
  return [
    {
      eventId: `att_${id}_upload`,
      eventType: 'attachment_added',
      activityType: 'attachment',
      recipientMode: 'staff_head_or_admin',
      companyId,
      staffId,
      entityType: 'attachment',
      entityId: id,
      meetingId,
      visitId,
      note: String(after.name || 'Attachment'),
    },
  ];
}

/**
 * Maintains persistent Firestore listeners with automatic disconnect recovery,
 * in-process baseline state tracking (so initial listener attach never replays old
 * docs unless updated after our durable server checkpoint), and immediate handoff
 * to the durable Firestore `notification_events` queue.
 */
export class FirestoreNotificationListeners {
  constructor({ db, queue, logger = console }) {
    this.db = db;
    this.queue = queue;
    this.logger = logger;
    this.unsubscribers = [];
    this.baselines = new Map();
    this.listenerStates = {};
    this.stopped = false;
    this.checkpointMs = Date.now();
  }

  async _loadCheckpoint() {
    try {
      const snap = await this.db
        .doc('server_state/notification_server_checkpoint')
        .get();
      const val = Number(snap.data()?.lastProcessedEpochMs || 0);
      if (val > 0) {
        this.checkpointMs = val;
      } else {
        await this.db.doc('server_state/notification_server_checkpoint').set({
          lastProcessedEpochMs: this.checkpointMs,
          updatedAt: new Date(this.checkpointMs).toISOString(),
        });
      }
    } catch (err) {
      this.logger.warn('Could not load Firestore listener checkpoint:', err.message);
    }
  }

  async _advanceCheckpoint(epochMs) {
    if (!epochMs || epochMs <= this.checkpointMs) return;
    this.checkpointMs = epochMs;
    try {
      await this.db
        .doc('server_state/notification_server_checkpoint')
        .set(
          {
            lastProcessedEpochMs: epochMs,
            updatedAt: new Date(epochMs).toISOString(),
          },
          { merge: true },
        );
    } catch (_) {}
  }

  async start() {
    this.stopped = false;
    await this._loadCheckpoint();

    const specs = [
      {
        name: 'visits',
        query: () => this.db.collectionGroup('visits'),
        classifier: (id, before, after, path) =>
          classifyVisitChange(id, before, after, path),
      },
      {
        name: 'meetings',
        query: () => this.db.collectionGroup('meetings'),
        classifier: (id, before, after, path) =>
          classifyMeetingChange(id, before, after, path),
      },
      {
        name: 'followups',
        query: () => this.db.collectionGroup('followups'),
        classifier: (id, before, after, path) =>
          classifyFollowupChange(id, before, after, path),
      },
      {
        name: 'clients',
        query: () => this.db.collectionGroup('clients'),
        classifier: (id, before, after, path) =>
          classifyClientChange(id, before, after, path),
      },
      {
        name: 'calendar_invitations',
        query: () => this.db.collection('calendar_invitations'),
        classifier: (id, before, after) =>
          classifyCalendarChange(id, before, after),
      },
      {
        name: 'attachments',
        query: () => this.db.collection('attachments'),
        classifier: (id, before, after) =>
          classifyAttachmentDoc(id, before, after),
      },
    ];

    for (const spec of specs) {
      this._attachWithRecovery(spec, 0);
    }
  }

  _attachWithRecovery(spec, retryCount) {
    if (this.stopped) return;
    let initialLoaded = false;
    this.listenerStates[spec.name] = {
      status: 'connecting',
      lastEventAt: null,
      reconnectAttempts: retryCount,
      lastError: null,
    };

    const unsub = spec.query().onSnapshot(
      async (snapshot) => {
        this.listenerStates[spec.name].status = 'connected';
        this.listenerStates[spec.name].lastError = null;
        const changes = snapshot.docChanges();

        for (const change of changes) {
          const doc = change.doc;
          const path = doc.ref.path;
          const after = change.type === 'removed' ? undefined : doc.data();
          const before = this.baselines.get(path);

          if (!initialLoaded) {
            // Establish baseline without flooding historical events; still recover events
            // written after last persisted server checkpoint (atomic eventId guards dedup).
            if (after) this.baselines.set(path, after);
            const updatedMs = Date.parse(String(after?.updatedAt || ''));
            if (Number.isFinite(updatedMs) && updatedMs > this.checkpointMs) {
              const recoveredEvents = spec.classifier(doc.id, undefined, after, path);
              await this._dispatchClassifiedEvents(recoveredEvents);
            }
            continue;
          }

          if (after) {
            this.baselines.set(path, after);
          } else {
            this.baselines.delete(path);
          }

          if (change.type === 'removed') continue;

          // Prefer company-scoped path when Flutter mirrors to both company & root.
          const isCompanyScoped = path.startsWith('companies/');
          const hasCompanyId = Boolean(after?.companyId || after?.organizationId);
          if (
            !isCompanyScoped &&
            hasCompanyId &&
            spec.name !== 'calendar_invitations' &&
            spec.name !== 'attachments'
          ) {
            // Still safe because deterministic eventId deduplicates atomically,
            // but skipping redundant root mirror reduces duplicate listener work.
            continue;
          }

          const events = spec.classifier(doc.id, before, after, path);
          await this._dispatchClassifiedEvents(events);
          this.listenerStates[spec.name].lastEventAt = new Date().toISOString();
          await this._advanceCheckpoint(Date.now());
        }

        if (!initialLoaded) {
          initialLoaded = true;
          await this._advanceCheckpoint(Date.now());
        }
      },
      (err) => {
        const msg = err instanceof Error ? err.message : String(err);
        this.listenerStates[spec.name].status = 'reconnecting';
        this.listenerStates[spec.name].lastError = msg;
        this.logger.error(
          JSON.stringify({
            msg: 'Firestore listener disconnected; scheduling recovery',
            listener: spec.name,
            error: msg,
          }),
        );
        try {
          unsub();
        } catch (_) {}
        if (!this.stopped) {
          const delay = Math.min(30_000, 1000 * Math.pow(2, retryCount));
          setTimeout(() => this._attachWithRecovery(spec, retryCount + 1), delay);
        }
      },
    );

    this.unsubscribers.push(unsub);
  }

  async _dispatchClassifiedEvents(events) {
    for (const evt of events) {
      try {
        const res = await this.queue.enqueueEvent(evt);
        if (res.enqueued) {
          await this.queue.processEvent(res.eventId);
        }
      } catch (err) {
        this.logger.error(
          JSON.stringify({
            msg: 'Failed to enqueue/process classified event',
            eventId: evt?.eventId,
            error: err instanceof Error ? err.message : String(err),
          }),
        );
      }
    }
  }

  stop() {
    this.stopped = true;
    for (const unsub of this.unsubscribers) {
      try {
        unsub();
      } catch (_) {}
    }
    this.unsubscribers = [];
  }
}
