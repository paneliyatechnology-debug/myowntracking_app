const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
let db, token, uid, otherToken;
const project = 'demo-smartmeet-security';
const base = `http://127.0.0.1:5001/${project}/us-central1`;
async function signup(email) {
  const response = await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-key', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'emulator-only-password', returnSecureToken: true }),
  });
  const json = await response.json();
  if (!response.ok) throw new Error(JSON.stringify(json));
  return json;
}
async function call(name, data, bearer) {
  const headers = { 'Content-Type': 'application/json' };
  if (bearer) headers.Authorization = `Bearer ${bearer}`;
  const response = await fetch(`${base}/${name}`, { method: 'POST', headers, body: JSON.stringify({ data }) });
  return { status: response.status, body: await response.json() };
}
before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('Demo emulators required');
  admin.initializeApp({ projectId: project }); db = admin.firestore();
  const first = await signup('staff@emulator.test'); token = first.idToken; uid = first.localId;
  otherToken = (await signup('other@emulator.test')).idToken;
  await Promise.all([
    db.doc('companies/https-company').set({ status: 'active' }),
    db.doc(`organizations/https-company/members/${uid}`).set({ role: 'member', isActive: true }),
    db.doc(`companies/https-company/employees/${uid}`).set({ isActive: true }),
    db.doc('companies/https-company/meetings/meeting1').set({ companyId: 'https-company', organizationId: 'https-company', assignedToUserId: uid, status: 'scheduled' }),
  ]);
});
after(async () => admin.app().delete());
const data = { companyId: 'https-company', meetingId: 'meeting1' };
test('unauthenticated callable request is rejected', async () => assert.equal((await call('authorizeVisitCheckIn', data)).status, 401));
test('wrong company and unassigned user cannot create a visit', async () => {
  assert.equal((await call('authorizeVisitCheckIn', { ...data, companyId: 'other' }, token)).status, 403);
  assert.equal((await call('authorizeVisitCheckIn', data, otherToken)).status, 403);
});
test('inactive membership, employee and suspended company are rejected', async () => {
  const member = db.doc(`organizations/https-company/members/${uid}`);
  const employee = db.doc(`companies/https-company/employees/${uid}`);
  const company = db.doc('companies/https-company');
  await member.update({ isActive: false }); assert.equal((await call('authorizeVisitCheckIn', data, token)).status, 403);
  await member.update({ isActive: true }); await employee.update({ isActive: false });
  assert.equal((await call('authorizeVisitCheckIn', data, token)).status, 403);
  await employee.update({ isActive: true }); await company.update({ status: 'suspended' });
  assert.equal((await call('authorizeVisitCheckIn', data, token)).status, 403);
  await company.update({ status: 'active' });
});
test('cancelled meeting is rejected', async () => {
  const meeting = db.doc('companies/https-company/meetings/meeting1');
  await meeting.update({ status: 'cancelled' }); assert.equal((await call('authorizeVisitCheckIn', data, token)).status, 400);
  await meeting.update({ status: 'scheduled' });
});
test('concurrent eligible calls share one pending attempt, wrong UID cannot abandon', async () => {
  const [a, b] = await Promise.all([call('authorizeVisitCheckIn', data, token), call('authorizeVisitCheckIn', data, token)]);
  assert.equal(a.status, 200); assert.equal(b.status, 200);
  assert.equal(a.body.result.visitId, b.body.result.visitId);
  assert.equal(a.body.result.status, 'upload_unavailable');
  const args = { ...data, visitId: a.body.result.visitId, authorizationId: a.body.result.authorizationId };
  assert.equal((await call('abandonVisitCheckIn', args, otherToken)).status, 403);
  assert.equal((await call('abandonVisitCheckIn', args, token)).status, 200);
  const next = await call('authorizeVisitCheckIn', data, token);
  assert.notEqual(next.body.result.visitId, a.body.result.visitId);
  assert.equal((await call('abandonVisitCheckIn', args, token)).status, 200);
  assert.equal((await call('authorizeVisitCheckIn', data, token)).body.result.visitId, next.body.result.visitId);
  await db.doc(`organizations/https-company/visit_upload_authorizations/${next.body.result.authorizationId}`).update({ expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() - 1000) });
  const renewed = await call('authorizeVisitCheckIn', data, token);
  assert.notEqual(renewed.body.result.visitId, next.body.result.visitId);
  assert.equal((await db.doc(`organizations/https-company/visit_upload_authorizations/${next.body.result.authorizationId}`).get()).data().status, 'expired');
  await db.doc(`companies/https-company/visits/${renewed.body.result.visitId}`).update({ visitStatus: 'checked_in' });
  const finalizedArgs = { ...data, visitId: renewed.body.result.visitId, authorizationId: renewed.body.result.authorizationId };
  assert.equal((await call('abandonVisitCheckIn', finalizedArgs, token)).status, 400);
  assert.equal((await db.doc(`organizations/https-company/visit_upload_authorizations/${renewed.body.result.authorizationId}`).get()).data().status, 'blocked_pending_revocation_design');
});
