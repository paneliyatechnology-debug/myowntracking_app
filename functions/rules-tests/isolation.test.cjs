const { before, beforeEach, after, test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, collection, getDocs } = require('firebase/firestore');
const { ref, uploadBytes, getBytes, deleteObject } = require('firebase/storage');

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-smartmeet-security',
    firestore: { rules: readFileSync(join(__dirname, '../../firestore.rules'), 'utf8') },
    storage: { rules: readFileSync(join(__dirname, '../../storage.rules'), 'utf8') },
  });
});
beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
  await env.withSecurityRulesDisabled(async ctx => {
    const db = ctx.firestore();
    for (const id of ['a', 'b']) {
      await setDoc(doc(db, `companies/${id}`), { status: 'active', isActive: true });
      for (const [uid, role] of [[`${id}-admin`, 'admin'], [`${id}-staff`, 'member']]) {
        await setDoc(doc(db, `organizations/${id}/members/${uid}`), { role, isActive: true });
        await setDoc(doc(db, `companies/${id}/employees/${uid}`), { userId: uid, companyId: id, isActive: true });
      }
    }
    await setDoc(doc(db, 'clients/private'), { id: 'private', userId: 'a-admin', companyId: 'a', organizationId: 'a', assignedToUserId: 'a-admin', createdAt: 'x', updatedAt: 'x' });
    await setDoc(doc(db, 'companies/a/visits/visit1'), { id: 'visit1', companyId: 'a', userId: 'a-staff', assignedToUserId: 'a-staff' });
  });
});
after(async () => { if (env) await env.cleanup(); });
const user = uid => env.authenticatedContext(uid);
test('anonymous private read denied', async () => assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'clients/private'))));
test('company admin reads own company but not another', async () => {
  await assertSucceeds(getDoc(doc(user('a-admin').firestore(), 'companies/a')));
  await assertFails(getDoc(doc(user('a-admin').firestore(), 'companies/b')));
});
test('staff cannot read or update another staff private record', async () => {
  const target = doc(user('a-staff').firestore(), 'clients/private');
  await assertFails(getDoc(target));
  await assertFails(updateDoc(target, { assignedToUserId: 'a-staff' }));
});
test('missing or inactive membership and suspended company are denied', async () => {
  await assertFails(getDoc(doc(user('outsider').firestore(), 'companies/a')));
  await env.withSecurityRulesDisabled(async ctx => updateDoc(doc(ctx.firestore(), 'organizations/a/members/a-staff'), { isActive: false }));
  await assertFails(getDoc(doc(user('a-staff').firestore(), 'companies/a')));
  await env.withSecurityRulesDisabled(async ctx => {
    await updateDoc(doc(ctx.firestore(), 'organizations/a/members/a-staff'), { isActive: true });
    await updateDoc(doc(ctx.firestore(), 'companies/a'), { status: 'suspended' });
  });
  await assertFails(getDoc(doc(user('a-staff').firestore(), 'companies/a')));
});
test('client cannot promote own profile', async () => {
  await env.withSecurityRulesDisabled(async ctx => setDoc(doc(ctx.firestore(), 'users/a-staff'), { role: 'employee' }));
  await assertFails(updateDoc(doc(user('a-staff').firestore(), 'users/a-staff'), { role: 'super_admin' }));
});
test('admin cannot change company status, identity, or promote their own role', async () => {
  const db = user('a-admin').firestore();
  await assertFails(updateDoc(doc(db, 'companies/a'), { status: 'suspended' }));
  await assertFails(updateDoc(doc(db, 'companies/a'), { companyId: 'b' }));
  await assertFails(updateDoc(doc(db, 'organizations/a/members/a-admin'), { role: 'owner' }));
  await assertFails(setDoc(doc(db, 'users/a-admin'), { role: 'super_admin' }));
});
test('staff cannot create staff records or invitations', async () => {
  const db = user('a-staff').firestore();
  await assertFails(setDoc(doc(db, 'companies/a/employees/new'), { userId: 'new', companyId: 'a' }));
  await assertFails(setDoc(doc(db, 'companies/a/invitations/new'), { email: 'new@example.com' }));
});
test('inactive or suspended staff cannot read their own protected visit', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    await setDoc(doc(ctx.firestore(), 'visits/own'), { id: 'own', userId: 'a-staff', organizationId: 'a', companyId: 'a' });
    await updateDoc(doc(ctx.firestore(), 'organizations/a/members/a-staff'), { isActive: false });
  });
  await assertFails(getDoc(doc(user('a-staff').firestore(), 'visits/own')));
  await env.withSecurityRulesDisabled(async ctx => {
    await updateDoc(doc(ctx.firestore(), 'organizations/a/members/a-staff'), { isActive: true });
    await updateDoc(doc(ctx.firestore(), 'companies/a'), { status: 'suspended' });
  });
  await assertFails(getDoc(doc(user('a-staff').firestore(), 'visits/own')));
});
test('cross-tenant collection read denied', async () => assertFails(getDocs(collection(user('b-staff').firestore(), 'companies/a/employees'))));
test('assigned staff can create private selfie; other company cannot read or delete', async () => {
  const path = 'companies/a/visits/visit1/checkin_selfie.jpg';
  const own = ref(user('a-staff').storage(), path);
  await assertSucceeds(uploadBytes(own, new Uint8Array([1, 2, 3]), { contentType: 'image/jpeg' }));
  await assertFails(getBytes(ref(user('b-staff').storage(), path)));
  await assertFails(deleteObject(ref(user('b-staff').storage(), path)));
});
test('missing member cannot upload a selfie', async () => assertFails(uploadBytes(ref(user('outsider').storage(), 'companies/a/visits/visit1/checkin_selfie.jpg'), new Uint8Array([1]), { contentType: 'image/jpeg' })));
test('inactive member cannot upload through the legacy path used by check-in', async () => {
  await env.withSecurityRulesDisabled(async ctx => updateDoc(doc(ctx.firestore(), 'organizations/a/members/a-staff'), { isActive: false }));
  await assertFails(uploadBytes(ref(user('a-staff').storage(), 'users/a-staff/visits/visit1/selfie.jpg'), new Uint8Array([1]), { contentType: 'image/jpeg' }));
});
test('active member cannot upload through deprecated legacy path without trusted authorization', async () => {
  await assertFails(uploadBytes(ref(user('a-staff').storage(), 'users/a-staff/visits/visit1/selfie.jpg'), new Uint8Array([1]), { contentType: 'image/jpeg' }));
});
test('client cannot create a visit upload authorization', async () => {
  await assertFails(setDoc(doc(user('a-staff').firestore(), 'organizations/a/visit_upload_authorizations/visit1'), { authorizedUid: 'a-staff', companyId: 'a', visitId: 'visit1', status: 'active' }));
});
test('users can manage only their own FCM device tokens and cannot read/write another user tokens', async () => {
  const ownDevice = doc(user('a-staff').firestore(), 'users/a-staff/devices/dev_1');
  await assertSucceeds(setDoc(ownDevice, {
    deviceId: 'dev_1',
    userId: 'a-staff',
    fcmToken: 'fcm_token_valid_1234567890',
    platform: 'android',
    isActive: true,
    createdAt: '2026-12-12T00:00:00Z',
    updatedAt: '2026-12-12T00:00:00Z',
    lastSeenAt: '2026-12-12T00:00:00Z',
  }));
  await assertSucceeds(getDoc(ownDevice));
  await assertFails(getDoc(doc(user('a-admin').firestore(), 'users/a-staff/devices/dev_1')));
  await assertFails(getDoc(doc(user('b-staff').firestore(), 'users/a-staff/devices/dev_1')));
  await assertFails(setDoc(doc(user('b-staff').firestore(), 'users/a-staff/devices/dev_2'), {
    deviceId: 'dev_2',
    fcmToken: 'hijack_token_1234567890',
  }));
});
test('company-scoped notifications enforce owner-only reads and prevent cross-user creation', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    await setDoc(doc(ctx.firestore(), 'companies/a/notifications/n1'), {
      id: 'n1',
      userId: 'a-staff',
      companyId: 'a',
      organizationId: 'a',
      title: 'Meeting Assigned',
      body: 'Check schedule',
      isRead: false,
      createdAt: 'x',
      updatedAt: 'x',
    });
  });
  await assertSucceeds(getDoc(doc(user('a-staff').firestore(), 'companies/a/notifications/n1')));
  await assertFails(getDoc(doc(user('a-admin').firestore(), 'companies/a/notifications/n1')));
  await assertFails(getDoc(doc(user('b-staff').firestore(), 'companies/a/notifications/n1')));
  await assertFails(setDoc(doc(user('a-staff').firestore(), 'companies/a/notifications/n2'), {
    id: 'n2',
    userId: 'a-admin',
    companyId: 'a',
    organizationId: 'a',
    createdAt: 'x',
    updatedAt: 'x',
  }));
});
