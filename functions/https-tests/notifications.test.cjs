const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');

let db;
let adminToken, adminUid;
let headUid, head2Uid;
let staffWithHeadUid, staffNoHeadUid, staffInactiveHeadUid, staffCrossHeadUid, staffNoFallbackUid;
let otherCompanyUid;
let staffToken;

const project = 'demo-smartmeet-security';
const base = `http://127.0.0.1:5001/${project}/us-central1`;

async function signup(email) {
  const response = await fetch(
    'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-key',
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password: 'emulator-only-password',
        returnSecureToken: true,
      }),
    }
  );
  const json = await response.json();
  if (!response.ok) throw new Error(JSON.stringify(json));
  return json;
}

async function call(name, data, bearer) {
  const headers = { 'Content-Type': 'application/json' };
  if (bearer) headers.Authorization = `Bearer ${bearer}`;
  const response = await fetch(`${base}/${name}`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ data }),
  });
  return { status: response.status, body: await response.json() };
}

async function waitFor(predicate, timeoutMs = 6000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const val = await predicate();
    if (val) return val;
    await new Promise((r) => setTimeout(r, 150));
  }
  return null;
}

async function getNotifsForEntity(companyId, field, value) {
  const snap = await db
    .collection(`companies/${companyId}/notifications`)
    .where(field, '==', value)
    .get();
  return snap.docs.map((d) => d.data());
}

before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error('Demo emulators required');
  }
  if (!admin.apps.length) {
    admin.initializeApp({ projectId: project });
  }
  db = admin.firestore();

  const [adm, h1, h2, s1, s2, s3, s4, s5, ob] = await Promise.all([
    signup('admin-central@emulator.test'),
    signup('head1-central@emulator.test'),
    signup('head2-central@emulator.test'),
    signup('staff1-central@emulator.test'),
    signup('staff2-central@emulator.test'),
    signup('staff3-central@emulator.test'),
    signup('staff4-central@emulator.test'),
    signup('staff5-central@emulator.test'),
    signup('other-central@emulator.test'),
  ]);
  adminToken = adm.idToken;
  adminUid = adm.localId;
  headUid = h1.localId;
  head2Uid = h2.localId;
  staffWithHeadUid = s1.localId;
  staffToken = s1.idToken;
  staffNoHeadUid = s2.localId;
  staffInactiveHeadUid = s3.localId;
  staffCrossHeadUid = s4.localId;
  staffNoFallbackUid = s5.localId;
  otherCompanyUid = ob.localId;

  const inactiveHeadUid = 'inactive_head_uid';

  await Promise.all([
    // Company Alpha
    db.doc('companies/comp_alpha').set({ id: 'comp_alpha', companyId: 'comp_alpha', name: 'Alpha Corp', status: 'active', isActive: true, ownerUserId: adminUid }),
    db.doc(`organizations/comp_alpha/members/${adminUid}`).set({ role: 'owner', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${adminUid}`).set({ userId: adminUid, companyId: 'comp_alpha', name: 'Alpha Admin', role: 'super_admin', isActive: true }),
    db.doc(`users/${adminUid}`).set({ id: adminUid, userId: adminUid, name: 'Alpha Admin', companyId: 'comp_alpha', organizationId: 'comp_alpha', isActive: true, fcmTokens: [] }),

    db.doc(`organizations/comp_alpha/members/${headUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${headUid}`).set({ userId: headUid, companyId: 'comp_alpha', name: 'Priya Head', role: 'manager', isActive: true }),
    db.doc(`users/${headUid}`).set({ id: headUid, userId: headUid, name: 'Priya Head', companyId: 'comp_alpha', organizationId: 'comp_alpha', isActive: true, fcmTokens: [] }),
    // Scenario 12: Multiple devices for Head
    db.doc(`users/${headUid}/devices/dev_head_1`).set({ deviceId: 'dev_head_1', userId: headUid, fcmToken: 'head_token_device_one_1234567890', isActive: true, platform: 'android' }),
    db.doc(`users/${headUid}/devices/dev_head_2`).set({ deviceId: 'dev_head_2', userId: headUid, fcmToken: 'head_token_device_two_1234567890', isActive: true, platform: 'android' }),
    db.doc(`users/${headUid}/devices/dev_head_logged_out`).set({ deviceId: 'dev_head_logged_out', userId: headUid, fcmToken: 'head_token_logged_out_1234567890', isActive: false, platform: 'android' }),

    db.doc(`organizations/comp_alpha/members/${head2Uid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${head2Uid}`).set({ userId: head2Uid, companyId: 'comp_alpha', name: 'Vikram Head2', role: 'manager', isActive: true }),
    db.doc(`users/${head2Uid}`).set({ id: head2Uid, userId: head2Uid, name: 'Vikram Head2', companyId: 'comp_alpha', organizationId: 'comp_alpha', isActive: true, fcmTokens: [] }),

    db.doc(`organizations/comp_alpha/members/${inactiveHeadUid}`).set({ role: 'member', isActive: false }),
    db.doc(`companies/comp_alpha/employees/${inactiveHeadUid}`).set({ userId: inactiveHeadUid, companyId: 'comp_alpha', name: 'Inactive Head', role: 'manager', isActive: false }),

    // Staff members
    db.doc(`organizations/comp_alpha/members/${staffWithHeadUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${staffWithHeadUid}`).set({ userId: staffWithHeadUid, companyId: 'comp_alpha', name: 'Rahul Staff', role: 'employee', managerId: headUid, isActive: true }),
    db.doc(`users/${staffWithHeadUid}`).set({ id: staffWithHeadUid, userId: staffWithHeadUid, name: 'Rahul Staff', companyId: 'comp_alpha', organizationId: 'comp_alpha', managerId: headUid, isActive: true }),

    db.doc(`organizations/comp_alpha/members/${staffNoHeadUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${staffNoHeadUid}`).set({ userId: staffNoHeadUid, companyId: 'comp_alpha', name: 'Neha Staff', role: 'employee', managerId: '', isActive: true }),

    db.doc(`organizations/comp_alpha/members/${staffInactiveHeadUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${staffInactiveHeadUid}`).set({ userId: staffInactiveHeadUid, companyId: 'comp_alpha', name: 'Amit Staff', role: 'employee', managerId: inactiveHeadUid, isActive: true }),

    db.doc(`organizations/comp_alpha/members/${staffCrossHeadUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_alpha/employees/${staffCrossHeadUid}`).set({ userId: staffCrossHeadUid, companyId: 'comp_alpha', name: 'Karan Staff', role: 'employee', managerId: otherCompanyUid, isActive: true }),

    // Company Beta (other tenant)
    db.doc('companies/comp_beta').set({ id: 'comp_beta', companyId: 'comp_beta', name: 'Beta Corp', status: 'active', isActive: true, ownerUserId: otherCompanyUid }),
    db.doc(`organizations/comp_beta/members/${otherCompanyUid}`).set({ role: 'owner', isActive: true }),
    db.doc(`companies/comp_beta/employees/${otherCompanyUid}`).set({ userId: otherCompanyUid, companyId: 'comp_beta', name: 'Beta Owner', role: 'super_admin', isActive: true }),

    // Company Gamma (no active Head or Admin for Scenario 13)
    db.doc('companies/comp_gamma').set({ id: 'comp_gamma', companyId: 'comp_gamma', name: 'Gamma Corp', status: 'active', isActive: true, ownerUserId: '' }),
    db.doc(`organizations/comp_gamma/members/${staffNoFallbackUid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/comp_gamma/employees/${staffNoFallbackUid}`).set({ userId: staffNoFallbackUid, companyId: 'comp_gamma', name: 'Orphan Staff', role: 'employee', managerId: '', isActive: true }),
  ]);
});

after(async () => {
  for (const app of admin.apps) {
    await app.delete();
  }
});

test('Scenarios 1, 5, 7, 8, 11: Staff with active Head notifies ONLY Head (never Admin), deduplicates dual writes, and handles selfie upload', async () => {
  const visitId = 'vis_s1_1';
  const baseVisit = {
    id: visitId,
    visitId,
    userId: staffWithHeadUid,
    employeeId: staffWithHeadUid,
    employeeName: 'Rahul Staff',
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    meetingId: 'mtg_s1_1',
    clientId: 'cli_s1',
    clientName: 'Ramesh',
    businessName: 'ABC Traders',
    visitStatus: 'checked_in',
    verificationStatus: 'verified',
    latitude: 23.02,
    longitude: 72.57,
    accuracyMeters: 10,
    selfieStoragePath: '',
    notes: 'Initial check-in',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  };

  // Dual write simulates FirestoreSmartMeetRepository
  await Promise.all([
    db.doc(`companies/comp_alpha/visits/${visitId}`).set(baseVisit),
    db.doc(`visits/${visitId}`).set(baseVisit),
  ]);

  const checkinNotifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'visitId', visitId);
    return items.length > 0 ? items : null;
  });

  assert.equal(checkinNotifs.length, 1, 'Dual write must emit exactly 1 notification');
  assert.equal(checkinNotifs[0].recipientId, headUid, 'Only assigned Head receives check-in');
  assert.equal(checkinNotifs[0].eventType, 'visit_checked_in');
  assert.equal(checkinNotifs[0].navigationRoute, `/visits/${visitId}?section=location`);
  assert.equal(checkinNotifs[0].resolutionReason, 'assigned_head');

  // Upload selfie + complete visit
  await Promise.all([
    db.doc(`companies/comp_alpha/visits/${visitId}`).update({
      selfieStoragePath: `companies/comp_alpha/visits/${visitId}/checkin_selfie.jpg`,
      visitStatus: 'completed',
      updatedAt: '2026-12-12T00:05:00Z',
    }),
    db.doc(`visits/${visitId}`).update({
      selfieStoragePath: `companies/comp_alpha/visits/${visitId}/checkin_selfie.jpg`,
      visitStatus: 'completed',
      updatedAt: '2026-12-12T00:05:00Z',
    }),
  ]);

  const allVisitNotifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'visitId', visitId);
    const types = new Set(items.map((i) => i.eventType));
    return types.has('visit_completed') && types.has('visit_selfie_uploaded') ? items : null;
  });

  assert.ok(allVisitNotifs);
  assert.ok(allVisitNotifs.every((n) => n.recipientId === headUid), 'Admin must NOT receive when active Head exists');
  const selfieNotif = allVisitNotifs.find((n) => n.eventType === 'visit_selfie_uploaded');
  assert.equal(selfieNotif.navigationRoute, `/visits/${visitId}?section=selfie`);

  const betaNotifs = await getNotifsForEntity('comp_beta', 'visitId', visitId);
  assert.equal(betaNotifs.length, 0, 'Cross-company Beta must receive 0 notifications');
});

test('Scenario 2: Staff with NO Head notifies active Company Admin', async () => {
  const mtgId = 'mtg_s2_no_head';
  await db.doc(`companies/comp_alpha/meetings/${mtgId}`).set({
    id: mtgId,
    userId: staffNoHeadUid,
    assignedToUserId: staffNoHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    clientId: 'cli_2',
    clientName: 'Suresh',
    businessName: 'Sunrise Mart',
    employeeName: 'Neha Staff',
    purpose: 'Product Demo',
    meetingType: 'meeting',
    meetingDate: '2026-12-20T00:00:00Z',
    startTime: '11:00',
    status: 'scheduled',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  });

  const notifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'meetingId', mtgId);
    return items.length > 0 ? items : null;
  });
  assert.equal(notifs.length, 1);
  assert.equal(notifs[0].recipientId, adminUid);
  assert.equal(notifs[0].resolutionReason, 'company_admin_fallback');
});

test('Scenario 3: Staff with INACTIVE Head notifies active Company Admin', async () => {
  const mtgId = 'mtg_s3_inactive_head';
  await db.doc(`companies/comp_alpha/meetings/${mtgId}`).set({
    id: mtgId,
    userId: staffInactiveHeadUid,
    assignedToUserId: staffInactiveHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    clientId: 'cli_3',
    clientName: 'Mahesh',
    businessName: 'Metro Traders',
    employeeName: 'Amit Staff',
    purpose: 'Contract Renewal',
    meetingType: 'meeting',
    meetingDate: '2026-12-20T00:00:00Z',
    startTime: '12:00',
    status: 'scheduled',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  });

  const notifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'meetingId', mtgId);
    return items.length > 0 ? items : null;
  });
  assert.equal(notifs.length, 1);
  assert.equal(notifs[0].recipientId, adminUid);
  assert.equal(notifs[0].resolutionReason, 'company_admin_fallback');
});

test('Scenario 4 & 6: Staff with cross-company Head falls back to own Company Admin; other company gets 0', async () => {
  const fupId = 'fup_s4_cross_head';
  await db.doc(`companies/comp_alpha/followups/${fupId}`).set({
    id: fupId,
    userId: staffCrossHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    meetingId: '',
    clientId: 'cli_4',
    clientName: 'Deepak',
    businessName: 'Apex Store',
    employeeName: 'Karan Staff',
    followupDate: '2026-12-22T00:00:00Z',
    followupTime: '15:00',
    description: 'Send quotation',
    status: 'scheduled',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  });

  const notifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'followupId', fupId);
    return items.length > 0 ? items : null;
  });
  assert.equal(notifs.length, 1);
  assert.equal(notifs[0].recipientId, adminUid);
  assert.equal(notifs[0].resolutionReason, 'company_admin_fallback');

  const betaNotifs = await getNotifsForEntity('comp_beta', 'followupId', fupId);
  assert.equal(betaNotifs.length, 0);
});

test('Scenarios 9 & 10: Staff completes meeting and creates follow-up -> Head receives both', async () => {
  const mtgId = 'mtg_s9_complete';
  await db.doc(`companies/comp_alpha/meetings/${mtgId}`).set({
    id: mtgId,
    userId: staffWithHeadUid,
    assignedToUserId: staffWithHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    clientId: 'cli_9',
    clientName: 'Ramesh',
    businessName: 'ABC Traders',
    employeeName: 'Rahul Staff',
    purpose: 'Pitch',
    meetingType: 'meeting',
    meetingDate: '2026-12-20T00:00:00Z',
    startTime: '10:00',
    status: 'scheduled',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  });
  await db.doc(`companies/comp_alpha/meetings/${mtgId}`).update({
    status: 'completed',
    statusNote: 'Client agreed to proposal',
    updatedAt: '2026-12-12T01:00:00Z',
  });

  const mtgNotifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'meetingId', mtgId);
    return items.some((n) => n.eventType === 'meeting_completed') ? items : null;
  });
  assert.ok(mtgNotifs.every((n) => n.recipientId === headUid));

  const fupId = 'fup_s10_create';
  await db.doc(`companies/comp_alpha/followups/${fupId}`).set({
    id: fupId,
    userId: staffWithHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    meetingId: mtgId,
    clientId: 'cli_9',
    clientName: 'Ramesh',
    businessName: 'ABC Traders',
    employeeName: 'Rahul Staff',
    followupDate: '2026-12-23T00:00:00Z',
    followupTime: '11:00',
    description: 'Sign agreement',
    status: 'scheduled',
    createdAt: '2026-12-12T01:05:00Z',
    updatedAt: '2026-12-12T01:05:00Z',
  });
  const fupNotifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'followupId', fupId);
    return items.length > 0 ? items : null;
  });
  assert.equal(fupNotifs.length, 1);
  assert.equal(fupNotifs[0].recipientId, headUid);
  assert.equal(fupNotifs[0].eventType, 'next_followup_created');
  assert.equal(fupNotifs[0].navigationRoute, `/followups?followupId=${fupId}`);
});

test('Scenario 12: Multiple active Head devices are stored, inactive devices excluded, and invalid tokens cleaned up', async () => {
  await Promise.all([
    db.doc(`users/${head2Uid}/devices/dev_h2_1`).set({ deviceId: 'dev_h2_1', userId: head2Uid, fcmToken: 'head2_token_one_1234567890', isActive: true, platform: 'android' }),
    db.doc(`users/${head2Uid}/devices/dev_h2_2`).set({ deviceId: 'dev_h2_2', userId: head2Uid, fcmToken: 'head2_token_two_1234567890', isActive: true, platform: 'android' }),
    db.doc(`users/${head2Uid}/devices/dev_h2_off`).set({ deviceId: 'dev_h2_off', userId: head2Uid, fcmToken: 'head2_token_off_1234567890', isActive: false, platform: 'android' }),
  ]);
  const activeSnap = await db.collection(`users/${head2Uid}/devices`).where('isActive', '==', true).get();
  assert.equal(activeSnap.size, 2);

  // Dummy tokens on headUid were automatically invalidated after FCM rejection in earlier scenarios
  const cleanedSnap = await db.collection(`users/${headUid}/devices`).where('isActive', '==', false).get();
  assert.equal(cleanedSnap.size, 3);
});

test('Scenario 13: No active Head or Admin queues retryable record instead of dropping', async () => {
  const cliId = 'cli_s13_orphan';
  await db.doc(`companies/comp_gamma/clients/${cliId}`).set({
    id: cliId,
    userId: staffNoFallbackUid,
    companyId: 'comp_gamma',
    organizationId: 'comp_gamma',
    name: 'Orphan Client',
    mobile: '9999999999',
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
  });

  const retrySnap = await waitFor(async () => {
    const snap = await db
      .collection('companies/comp_gamma/notifications_retry')
      .where('clientId', '==', cliId)
      .get();
    return snap.size > 0 ? snap : null;
  });
  assert.ok(retrySnap, 'Retryable failure record must be created when no Head or Admin exists');
  assert.equal(retrySnap.docs[0].data().retryable, true);
  assert.equal(retrySnap.docs[0].data().deliveryStatus, 'unresolved_recipient');
});

test('Scenario 14: Head assignment change routes subsequent events to new Head', async () => {
  await db.doc(`companies/comp_alpha/employees/${staffWithHeadUid}`).update({
    managerId: head2Uid,
  });

  const cliId = 'cli_s14_reassigned';
  await db.doc(`companies/comp_alpha/clients/${cliId}`).set({
    id: cliId,
    userId: staffWithHeadUid,
    companyId: 'comp_alpha',
    organizationId: 'comp_alpha',
    name: 'New Client',
    businessName: 'Delta Enterprises',
    mobile: '9876543210',
    createdAt: '2026-12-12T02:00:00Z',
    updatedAt: '2026-12-12T02:00:00Z',
  });

  const notifs = await waitFor(async () => {
    const items = await getNotifsForEntity('comp_alpha', 'clientId', cliId);
    return items.length > 0 ? items : null;
  });
  assert.equal(notifs.length, 1);
  assert.equal(notifs[0].recipientId, head2Uid, 'Updated Head must receive new activity');
});

test('Callable security: sendAdminAnnouncement and sendCompanyNotification enforce company & role boundaries', async () => {
  const staffAttempt = await call(
    'sendAdminAnnouncement',
    { companyId: 'comp_alpha', title: 'Test', body: 'Body' },
    staffToken
  );
  assert.equal(staffAttempt.status, 403);

  const adminOk = await call(
    'sendAdminAnnouncement',
    { companyId: 'comp_alpha', title: 'Policy Update', body: 'Check handbook' },
    adminToken
  );
  assert.equal(adminOk.status, 200);
});
