/* Trusted operator tool. Never exposed as a callable function. */
const admin = require('firebase-admin');
const os = require('node:os');

async function main() {
  const [projectId, uid, operator, confirmation] = process.argv.slice(2);
  if (!projectId || !uid || !operator || process.argv.length > 6 ||
      !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId) ||
      uid.trim() !== uid || uid.length > 128 || uid.includes('/') || !operator.trim()) {
    throw new Error('Usage: node scripts/bootstrap-platform-admin.cjs PROJECT_ID EXISTING_AUTH_UID OPERATOR_ID [--confirm-live]');
  }
  const authEmulator = Boolean(process.env.FIREBASE_AUTH_EMULATOR_HOST);
  const firestoreEmulator = Boolean(process.env.FIRESTORE_EMULATOR_HOST);
  if (authEmulator !== firestoreEmulator) throw new Error('Both Auth and Firestore must use emulators together.');
  if (authEmulator && projectId !== 'demo-smartmeet-security') throw new Error('Emulator bootstrap is restricted to demo-smartmeet-security.');
  if (!authEmulator && confirmation !== '--confirm-live') throw new Error('Live execution requires --confirm-live and explicit authorization.');
  if (confirmation && confirmation !== '--confirm-live') throw new Error('Invalid confirmation argument.');
  if (!authEmulator) throw new Error('Live bootstrap is disabled until custom-claim writers are coordinated and verified.');
  const localOperator = { user: os.userInfo().username, hostname: os.hostname() };
  admin.initializeApp({ projectId });
  const auth = admin.auth();
  const db = admin.firestore();
  const account = await auth.getUser(uid);
  if (account.disabled) throw new Error('The selected Auth account is disabled.');
  const marker = db.doc('platform_settings/initial_admin_bootstrap');
  const record = db.doc(`platform_admins/${uid}`);
  const audit = db.doc('platform_audit_logs/initial_admin_bootstrap');

  // Reserve a single UID transactionally. A failed run may be resumed only for
  // that same UID; no company owner is selected automatically.
  const initialStatus = await db.runTransaction(async tx => {
    const [current, existingRecord, existingAudit, existingAdmins] = await Promise.all([
      tx.get(marker), tx.get(record), tx.get(audit), tx.get(db.collection('platform_admins').limit(1)),
    ]);
    if (current.exists && current.data().uid !== uid) {
      throw new Error('Initial platform administrator is already reserved for a different UID.');
    }
    if (!current.exists) {
      if (!existingAdmins.empty || existingRecord.exists || existingAudit.exists) throw new Error('Platform admin record or audit already exists; review it manually.');
      tx.create(marker, { uid, operator, localOperator, status: 'pending', createdAt: admin.firestore.FieldValue.serverTimestamp() });
      tx.create(record, { uid, status: 'pending', createdBy: operator, localOperator, createdAt: admin.firestore.FieldValue.serverTimestamp() });
      return 'pending';
    } else {
      const status = current.data().status;
      if (!['pending', 'active'].includes(status) || !existingRecord.exists ||
          existingRecord.data().uid !== uid || existingRecord.data().status !== status ||
          (status === 'pending' && existingAudit.exists) ||
          (status === 'active' && (!existingAudit.exists || existingAudit.data().targetUid !== uid))) {
        throw new Error('Bootstrap records conflict; review them manually.');
      }
      return status;
    }
  });

  // Auth and Firestore are separate services. Merge existing claims and allow a
  // retry after interruption. Concurrent claim writers must be stopped by the operator.
  const fresh = await auth.getUser(uid);
  if (fresh.disabled) throw new Error('The selected Auth account is disabled.');
  if (initialStatus === 'active' && fresh.customClaims?.platform_super_admin !== true) {
    throw new Error('Active bootstrap claim is missing; review revocation manually.');
  }
  if (fresh.customClaims?.platform_super_admin !== true) {
    await auth.setCustomUserClaims(uid, { ...fresh.customClaims, platform_super_admin: true });
  }
  await db.runTransaction(async tx => {
    const current = await tx.get(marker);
    if (!current.exists || current.data().uid !== uid) throw new Error('Bootstrap reservation changed.');
    if (current.data().status === 'active') return;
    const now = admin.firestore.FieldValue.serverTimestamp();
    tx.update(marker, { status: 'active', completedAt: now });
    tx.update(record, { status: 'active', updatedAt: now });
    tx.create(audit, { action: 'initial_platform_admin_bootstrapped', targetUid: uid, operator, localOperator, createdAt: now });
  });
  process.stdout.write('Platform administrator bootstrap completed. Refresh the account ID token.\n');
}

main().catch(error => { process.stderr.write(`${error.message}\n`); process.exitCode = 1; });
