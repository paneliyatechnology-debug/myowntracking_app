const { before, beforeEach, after, test } = require('node:test');
const assert = require('node:assert/strict');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const admin = require('firebase-admin');
const run = promisify(execFile);
const project = 'demo-smartmeet-security';
let db, auth;
const bootstrap = (...args) => run(process.execPath, ['scripts/bootstrap-platform-admin.cjs', ...args], { env: process.env });
before(() => {
  if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('Both emulators are required.');
  admin.initializeApp({ projectId: project });
  db = admin.firestore(); auth = admin.auth();
});
beforeEach(async () => {
  await Promise.all(['platform_settings/initial_admin_bootstrap', 'platform_admins/test-user', 'platform_admins/other-user', 'platform_audit_logs/initial_admin_bootstrap', 'users/test-user'].map(path => db.doc(path).delete()));
  for (const uid of ['test-user', 'other-user']) {
    try { await auth.deleteUser(uid); } catch (e) { if (e.code !== 'auth/user-not-found') throw e; }
  }
});
after(async () => admin.app().delete());
const create = (uid = 'test-user', extra = {}) => auth.createUser({ uid, email: `${uid}@example.test`, ...extra });
const invoke = (uid = 'test-user') => bootstrap(project, uid, 'test-operator');
test('existing Auth account receives trusted claim and audit', async () => {
  await create(); await invoke();
  assert.equal((await auth.getUser('test-user')).customClaims.platform_super_admin, true);
  assert.equal((await db.doc('platform_audit_logs/initial_admin_bootstrap').get()).data().targetUid, 'test-user');
});
test('nonexistent UID is rejected', async () => { await assert.rejects(invoke()); });
test('missing project ID is rejected', async () => { await assert.rejects(bootstrap()); });
test('missing UID is rejected', async () => { await assert.rejects(bootstrap(project)); });
test('disabled account is rejected', async () => { await create('test-user', { disabled: true }); await assert.rejects(invoke()); });
test('unrelated claims and legacy company owner role are preserved', async () => {
  await create(); await auth.setCustomUserClaims('test-user', { unrelated: 'retained' });
  await db.doc('users/test-user').set({ role: 'super_admin', companyId: 'legacy' });
  await invoke();
  assert.equal((await auth.getUser('test-user')).customClaims.unrelated, 'retained');
  assert.equal((await db.doc('users/test-user').get()).data().role, 'super_admin');
});
test('repeat for same UID is idempotent', async () => { await create(); await invoke(); await invoke(); });
test('a revoked active claim is not silently restored', async () => {
  await create(); await invoke(); await auth.setCustomUserClaims('test-user', {});
  await assert.rejects(invoke());
  assert.notEqual((await auth.getUser('test-user')).customClaims?.platform_super_admin, true);
});
test('conflicting admin record is not overwritten', async () => {
  await create(); await db.doc('platform_admins/test-user').set({ uid: 'other', status: 'active' });
  await assert.rejects(invoke());
  assert.equal((await db.doc('platform_admins/test-user').get()).data().uid, 'other');
});
test('an existing different platform admin prevents initial bootstrap', async () => {
  await create(); await db.doc('platform_admins/other-user').set({ uid: 'other-user', status: 'active' });
  await assert.rejects(invoke());
  assert.equal((await db.doc('platform_admins/other-user').get()).data().status, 'active');
});
test('pending reservation can resume after interruption', async () => {
  await create();
  await db.doc('platform_settings/initial_admin_bootstrap').set({ uid: 'test-user', status: 'pending' });
  await db.doc('platform_admins/test-user').set({ uid: 'test-user', status: 'pending' });
  await invoke();
  assert.equal((await db.doc('platform_admins/test-user').get()).data().status, 'active');
});
test('concurrent different UIDs cannot both bootstrap', async () => {
  await create(); await create('other-user');
  const results = await Promise.allSettled([invoke(), invoke('other-user')]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  const accounts = await Promise.all([auth.getUser('test-user'), auth.getUser('other-user')]);
  assert.equal(accounts.filter(a => a.customClaims?.platform_super_admin === true).length, 1);
});
test('partial emulator configuration is rejected', async () => {
  const env = { ...process.env }; delete env.FIRESTORE_EMULATOR_HOST;
  await assert.rejects(run(process.execPath, ['scripts/bootstrap-platform-admin.cjs', project, 'test-user', 'operator'], { env }));
});
test('live execution is rejected even with confirmation', async () => {
  const env = { ...process.env };
  delete env.FIRESTORE_EMULATOR_HOST;
  delete env.FIREBASE_AUTH_EMULATOR_HOST;
  await assert.rejects(run(process.execPath, ['scripts/bootstrap-platform-admin.cjs', 'demo-smartmeet-security', 'test-user', 'operator', '--confirm-live'], { env }), /Live bootstrap is disabled/);
});
