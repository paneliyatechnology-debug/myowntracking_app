import test from 'node:test';
import assert from 'node:assert/strict';
import {
  selectPrimaryNotificationRecipient,
  resolveStaffNotificationRecipient,
} from '../src/recipientResolver.js';
import {
  classifyVisitChange,
  classifyMeetingChange,
  classifyFollowupChange,
  classifyClientChange,
} from '../src/eventClassifier.js';
import { PersistentNotificationQueue } from '../src/persistentQueue.js';

function createInMemoryFirestore(seedDocs = {}) {
  const docs = new Map();
  for (const [k, v] of Object.entries(seedDocs)) {
    docs.set(k, structuredClone(v));
  }

  function makeDocSnap(path, data) {
    return {
      id: path.split('/').pop(),
      exists: data !== undefined,
      ref: makeDocRef(path),
      data: () => (data === undefined ? undefined : structuredClone(data)),
    };
  }

  function makeDocRef(path) {
    return {
      id: path.split('/').pop(),
      path,
      async get() {
        return makeDocSnap(path, docs.get(path));
      },
      async create(value) {
        if (docs.has(path)) {
          const err = new Error(`ALREADY_EXISTS: ${path}`);
          err.code = 6;
          throw err;
        }
        docs.set(path, structuredClone(value));
      },
      async set(value, opts = {}) {
        const cur = docs.get(path) || {};
        docs.set(path, opts.merge ? { ...cur, ...structuredClone(value) } : structuredClone(value));
      },
      async update(patch) {
        if (!docs.has(path)) {
          const err = new Error(`NOT_FOUND: ${path}`);
          err.code = 5;
          throw err;
        }
        const cur = docs.get(path);
        docs.set(path, { ...cur, ...structuredClone(patch) });
      },
    };
  }

  function matchWhere(data, field, op, val) {
    const cur = data?.[field];
    if (op === '==') return cur === val;
    if (op === 'in') return Array.isArray(val) && val.includes(cur);
    return false;
  }

  function makeCollectionRef(colPath, filters = [], limitVal = 100) {
    return {
      where(field, op, val) {
        return makeCollectionRef(colPath, [...filters, { field, op, val }], limitVal);
      },
      limit(n) {
        return makeCollectionRef(colPath, filters, n);
      },
      doc(id) {
        return makeDocRef(`${colPath}/${id}`);
      },
      async get() {
        const prefix = `${colPath}/`;
        const matched = [];
        for (const [p, d] of docs.entries()) {
          if (!p.startsWith(prefix)) continue;
          const rest = p.slice(prefix.length);
          if (rest.includes('/')) continue;
          if (filters.every((f) => matchWhere(d, f.field, f.op, f.val))) {
            matched.push(makeDocSnap(p, d));
          }
          if (matched.length >= limitVal) break;
        }
        return { docs: matched, size: matched.length };
      },
    };
  }

  return {
    _docs: docs,
    doc: makeDocRef,
    collection: (path) => makeCollectionRef(path),
    async runTransaction(fn) {
      const tx = {
        get: (ref) => ref.get(),
        update: (ref, patch) => ref.update(patch),
        set: (ref, val, opts) => ref.set(val, opts),
      };
      return fn(tx);
    },
    batch() {
      const ops = [];
      return {
        set(ref, val, opts) {
          ops.push(() => ref.set(val, opts));
        },
        update(ref, patch) {
          ops.push(() => ref.update(patch));
        },
        async commit() {
          for (const op of ops) await op();
        },
      };
    },
  };
}

function makeSeedCompanyA() {
  return {
    'companies/compA': { id: 'compA', isActive: true, ownerUserId: 'adminA' },
    'companies/compB': { id: 'compB', isActive: true, ownerUserId: 'adminB' },
    'companies/compA/employees/staffA': {
      userId: 'staffA',
      name: 'Rahul Staff',
      role: 'employee',
      managerId: 'headA',
      isActive: true,
    },
    'organizations/compA/members/staffA': { userId: 'staffA', role: 'member', isActive: true },
    'users/staffA': { id: 'staffA', companyId: 'compA', name: 'Rahul Staff', isActive: true },

    'companies/compA/employees/headA': {
      userId: 'headA',
      name: 'Vikram Head',
      role: 'manager',
      isActive: true,
    },
    'organizations/compA/members/headA': { userId: 'headA', role: 'manager', isActive: true },
    'users/headA': { id: 'headA', companyId: 'compA', name: 'Vikram Head', isActive: true },
    'users/headA/devices/d1': {
      deviceId: 'd1',
      fcmToken: 'token_head_device_1_aaaaaaaaaaaaaaaaaaaaaaaa',
      isActive: true,
    },
    'users/headA/devices/d2': {
      deviceId: 'd2',
      fcmToken: 'token_head_device_2_bbbbbbbbbbbbbbbbbbbbbbbb',
      isActive: true,
    },

    'companies/compA/employees/adminA': {
      userId: 'adminA',
      name: 'Admin A',
      role: 'admin',
      isActive: true,
    },
    'organizations/compA/members/adminA': { userId: 'adminA', role: 'admin', isActive: true },
    'users/adminA': { id: 'adminA', companyId: 'compA', name: 'Admin A', isActive: true },
    'users/adminA/devices/da1': {
      deviceId: 'da1',
      fcmToken: 'token_admin_a_1_cccccccccccccccccccccccccccc',
      isActive: true,
    },

    'companies/compB/employees/adminB': {
      userId: 'adminB',
      name: 'Admin B',
      role: 'admin',
      isActive: true,
    },
    'organizations/compB/members/adminB': { userId: 'adminB', role: 'admin', isActive: true },
    'users/adminB': { id: 'adminB', companyId: 'compB', name: 'Admin B', isActive: true },
  };
}

test('TEST A & TEST I: Visit completion notifies ONLY active assigned Head on ALL active Head devices (and never Admin)', async () => {
  const db = createInMemoryFirestore(makeSeedCompanyA());
  const sentPayloads = [];
  const messaging = {
    async sendEachForMulticast(msg) {
      sentPayloads.push(msg);
      return {
        successCount: msg.tokens.length,
        failureCount: 0,
        responses: msg.tokens.map((_, i) => ({ success: true, messageId: `fcm_${i}` })),
      };
    },
  };
  const queue = new PersistentNotificationQueue({ db, messaging });

  const events = classifyVisitChange(
    'vis_101',
    { visitStatus: 'checked_in', notes: 'On site' },
    {
      userId: 'staffA',
      employeeName: 'Rahul Staff',
      companyId: 'compA',
      clientName: 'Raj',
      businessName: 'ABC Traders',
      visitStatus: 'completed',
      notes: 'Done',
    },
    'companies/compA/visits/vis_101',
  );
  assert.equal(events.length, 1);
  assert.equal(events[0].eventType, 'visit_completed');

  await queue.enqueueEvent(events[0]);
  const res = await queue.processEvent(events[0].eventId);

  assert.equal(res.status, 'sent');
  assert.equal(res.recipientId, 'headA');
  assert.equal(res.resolutionReason, 'assigned_head');
  assert.equal(res.successCount, 2);
  assert.equal(sentPayloads.length, 1);
  assert.deepEqual(sentPayloads[0].tokens.sort(), [
    'token_head_device_1_aaaaaaaaaaaaaaaaaaaaaaaa',
    'token_head_device_2_bbbbbbbbbbbbbbbbbbbbbbbb',
  ]);
  assert.equal(sentPayloads[0].notification.title, 'New Visit Activity');
  assert.equal(sentPayloads[0].android.notification.channelId, 'smartmeet_visits');
  assert.equal(sentPayloads[0].data.navigationRoute, '/visits/vis_101');
  assert.equal(db._docs.has(`companies/compA/notifications/${events[0].eventId}`), true);
  assert.equal(db._docs.has(`companies/compB/notifications/${events[0].eventId}`), false);
});

test('TEST B: Staff with NO Head falls back to active Company Admin', async () => {
  const seed = makeSeedCompanyA();
  seed['companies/compA/employees/staffA'].managerId = '';
  const db = createInMemoryFirestore(seed);

  const res = await resolveStaffNotificationRecipient(db, {
    companyId: 'compA',
    staffId: 'staffA',
  });
  assert.equal(res.recipientId, 'adminA');
  assert.equal(res.resolutionReason, 'company_admin_fallback');
});

test('TEST C: Inactive Head falls back to active Company Admin', async () => {
  const seed = makeSeedCompanyA();
  seed['companies/compA/employees/headA'].isActive = false;
  const db = createInMemoryFirestore(seed);

  const res = await resolveStaffNotificationRecipient(db, {
    companyId: 'compA',
    staffId: 'staffA',
  });
  assert.equal(res.recipientId, 'adminA');
  assert.equal(res.resolutionReason, 'company_admin_fallback');
});

test('TEST J: Cross-company Head rejected; Company B never notified', async () => {
  const seed = makeSeedCompanyA();
  seed['companies/compA/employees/staffA'].managerId = 'adminB';
  const db = createInMemoryFirestore(seed);

  const res = await resolveStaffNotificationRecipient(db, {
    companyId: 'compA',
    staffId: 'staffA',
  });
  assert.equal(res.recipientId, 'adminA');
  assert.equal(res.resolutionReason, 'company_admin_fallback');
});

test('TEST D, E, F: Meeting completed, Follow-up completed, Selfie uploaded all emit distinct notifications', () => {
  const mEvents = classifyMeetingChange(
    'mtg_1',
    { status: 'meeting_started', businessName: 'ABC' },
    { userId: 'staffA', companyId: 'compA', status: 'completed', businessName: 'ABC' },
    'companies/compA/meetings/mtg_1',
  );
  assert.equal(mEvents[0].eventType, 'meeting_completed');

  const fEvents = classifyFollowupChange(
    'fup_1',
    { status: 'scheduled', clientName: 'Raj' },
    { userId: 'staffA', companyId: 'compA', status: 'completed', clientName: 'Raj' },
    'companies/compA/followups/fup_1',
  );
  assert.equal(fEvents[0].eventType, 'followup_completed');

  const sEvents = classifyVisitChange(
    'vis_2',
    { visitStatus: 'checked_in', selfieStoragePath: '' },
    {
      userId: 'staffA',
      companyId: 'compA',
      visitStatus: 'checked_in',
      selfieStoragePath: 'companies/compA/visits/vis_2/checkin_selfie.jpg',
    },
    'companies/compA/visits/vis_2',
  );
  assert.equal(sEvents[0].eventType, 'visit_selfie_uploaded');

  const cEvents = classifyClientChange(
    'cli_1',
    undefined,
    { userId: 'staffA', companyId: 'compA', name: 'New Client' },
    'companies/compA/clients/cli_1',
  );
  assert.equal(cEvents[0].eventType, 'client_created');
});

test('TEST K: Duplicate suppression, expired lease recovery after restart, and invalid token cleanup', async () => {
  const db = createInMemoryFirestore(makeSeedCompanyA());
  let sendCalls = 0;
  const messaging = {
    async sendEachForMulticast(msg) {
      sendCalls += 1;
      return {
        successCount: 1,
        failureCount: 1,
        responses: [
          { success: true, messageId: 'fcm_ok_1' },
          { success: false, error: { code: 'messaging/registration-token-not-registered' } },
        ],
      };
    },
  };
  const queue1 = new PersistentNotificationQueue({ db, messaging, leaseMs: 10 });

  const evt = {
    eventId: 'vis_500_complete',
    eventType: 'visit_completed',
    activityType: 'visit',
    companyId: 'compA',
    staffId: 'staffA',
    entityType: 'visit',
    entityId: 'vis_500',
    visitId: 'vis_500',
  };

  const first = await queue1.enqueueEvent(evt);
  const dup = await queue1.enqueueEvent(evt);
  assert.equal(first.enqueued, true);
  assert.equal(dup.deduplicated, true);

  // Simulate crash mid-processing with an expired lease
  await db.doc(`notification_events/${evt.eventId}`).update({
    status: 'processing',
    leaseOwner: 'crashed_worker',
    leaseExpiresAtMs: Date.now() - 5000,
  });

  // New server instance boots and recovers due events
  const queue2 = new PersistentNotificationQueue({ db, messaging });
  const recovered = await queue2.processDueEvents(20);
  assert.equal(recovered.length, 1);
  assert.equal(recovered[0].status, 'partially_sent');
  assert.equal(sendCalls, 1);

  // Subsequent recovery passes must NOT double-send terminal events
  const secondSweep = await queue2.processDueEvents(20);
  assert.equal(secondSweep.length, 0);
  assert.equal(sendCalls, 1);

  // Invalid token on device d2 was deactivated
  const d2 = (await db.doc('users/headA/devices/d2').get()).data();
  assert.equal(d2.isActive, false);
});

test('Recipient edge cases: Missing Admin, Inactive Admin, Multiple Admins (single selection), no_recipient & no_tokens', async () => {
  // 1. Multiple Admins -> selects exactly one deterministically (admin rank / owner priority)
  const seedMulti = makeSeedCompanyA();
  seedMulti['companies/compA/employees/staffA'].managerId = '';
  seedMulti['companies/compA/employees/adminA2'] = {
    userId: 'adminA2',
    name: 'Admin A2',
    role: 'admin',
    isActive: true,
  };
  seedMulti['organizations/compA/members/adminA2'] = {
    userId: 'adminA2',
    role: 'admin',
    isActive: true,
  };
  seedMulti['users/adminA2'] = { id: 'adminA2', companyId: 'compA', name: 'Admin A2', isActive: true };
  const dbMulti = createInMemoryFirestore(seedMulti);
  const resMulti = await resolveStaffNotificationRecipient(dbMulti, {
    companyId: 'compA',
    staffId: 'staffA',
  });
  assert.equal(resMulti.resolutionReason, 'company_admin_fallback');
  assert.equal(resMulti.recipientId, 'adminA'); // company owner preferred deterministically

  // 2. Inactive Admin + Inactive Head -> unresolved / no_recipient
  const seedInactive = makeSeedCompanyA();
  seedInactive['companies/compA/employees/headA'].isActive = false;
  seedInactive['companies/compA/employees/adminA'].isActive = false;
  const dbInactive = createInMemoryFirestore(seedInactive);
  const queueInactive = new PersistentNotificationQueue({ db: dbInactive, messaging: {} });
  await queueInactive.enqueueEvent({
    eventId: 'vis_no_rec_1',
    eventType: 'visit_completed',
    activityType: 'visit',
    companyId: 'compA',
    staffId: 'staffA',
    entityType: 'visit',
    entityId: 'vis_no_rec',
    visitId: 'vis_no_rec',
  });
  const noRecRes = await queueInactive.processEvent('vis_no_rec_1');
  assert.equal(noRecRes.status, 'no_recipient');
  assert.equal(noRecRes.deliveryStatus, 'no_recipient');

  // 3. Valid Admin fallback with 0 device tokens -> no_tokens, STILL persists in-app notification for Admin!
  const seedNoTok = makeSeedCompanyA();
  seedNoTok['companies/compA/employees/staffA'].managerId = '';
  seedNoTok._docs?.delete?.('users/adminA/devices/da1');
  delete seedNoTok['users/adminA/devices/da1'];
  const dbNoTok = createInMemoryFirestore(seedNoTok);
  const queueNoTok = new PersistentNotificationQueue({ db: dbNoTok, messaging: {} });
  await queueNoTok.enqueueEvent({
    eventId: 'vis_no_tok_1',
    eventType: 'visit_completed',
    activityType: 'visit',
    companyId: 'compA',
    staffId: 'staffA',
    entityType: 'visit',
    entityId: 'vis_no_tok',
    visitId: 'vis_no_tok',
  });
  const noTokRes = await queueNoTok.processEvent('vis_no_tok_1');
  assert.equal(noTokRes.status, 'no_tokens');
  assert.equal(noTokRes.recipientId, 'adminA');
  const persistedAdminNotif = dbNoTok._docs.get('companies/compA/notifications/vis_no_tok_1');
  assert.ok(persistedAdminNotif, 'Admin in-app notification must still be persisted');
  assert.equal(persistedAdminNotif.userId, 'adminA');
  assert.equal(persistedAdminNotif.recipientId, 'adminA');
  assert.equal(persistedAdminNotif.deliveryStatus, 'no_tokens');
  assert.equal(persistedAdminNotif.navigationRoute, '/visits/vis_no_tok');
});

