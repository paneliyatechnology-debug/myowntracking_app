const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
let handler, abandon, db;
before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('Demo emulators required');
  if (!admin.apps.length) admin.initializeApp({ projectId: 'demo-smartmeet-security' });
  db = admin.firestore();
  handler = require('../lib/visit_checkin').authorizeVisitCheckIn;
  abandon = require('../lib/visit_checkin').abandonVisitCheckIn;
});
after(async () => { if (admin.apps.length) await admin.app().delete(); });
test('actual callable handler creates only one pending visit', async () => {
  const uid = 'checkin-staff';
  await admin.auth().createUser({ uid });
  await Promise.all([
    db.doc('companies/checkin-company').set({ status: 'active' }),
    db.doc(`organizations/checkin-company/members/${uid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/checkin-company/employees/${uid}`).set({ isActive: true }),
    db.doc('companies/checkin-company/meetings/meeting1').set({ companyId: 'checkin-company', organizationId: 'checkin-company', assignedToUserId: uid, status: 'scheduled' }),
  ]);
  const request = { auth: { uid, token: { uid } }, data: { companyId: 'checkin-company', meetingId: 'meeting1' }, rawRequest: {} };
  const [first, second] = await Promise.all([handler.run(request), handler.run(request)]);
  assert.equal(first.visitId, second.visitId);
  assert.equal(first.status, 'upload_unavailable');
  assert.equal((await db.doc(`companies/checkin-company/visits/${first.visitId}`).get()).data().visitStatus, 'pending_upload');
  assert.equal((await db.doc(`organizations/checkin-company/visit_upload_authorizations/${first.authorizationId}`).get()).data().status, 'blocked_pending_revocation_design');
  await db.doc(`organizations/checkin-company/visit_upload_authorizations/${first.authorizationId}`).update({ expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() - 1000) });
  const replacement = await handler.run(request);
  assert.notEqual(replacement.visitId, first.visitId);
  assert.equal((await db.doc(`organizations/checkin-company/visit_upload_authorizations/${first.authorizationId}`).get()).data().status, 'expired');
  assert.equal((await db.doc(`companies/checkin-company/visits/${first.visitId}`).get()).data().visitStatus, 'authorization_expired');
  const abandonRequest = { ...request, data: { ...request.data, visitId: replacement.visitId, authorizationId: replacement.authorizationId } };
  await admin.auth().createUser({ uid: 'checkin-other' });
  await assert.rejects(abandon.run({ ...abandonRequest, auth: { uid: 'checkin-other', token: { uid: 'checkin-other' } } }), { code: 'permission-denied' });
  assert.deepEqual(await abandon.run(abandonRequest), { abandoned: true });
  const next = await handler.run(request);
  assert.notEqual(next.visitId, replacement.visitId);
  assert.deepEqual(await abandon.run(abandonRequest), { abandoned: true });
  const retry = await handler.run(request);
  assert.equal(retry.visitId, next.visitId);
});
test('callable handler rejects unauthenticated request', async () => {
  await assert.rejects(handler.run({ data: {}, rawRequest: {} }), { code: 'unauthenticated' });
});
