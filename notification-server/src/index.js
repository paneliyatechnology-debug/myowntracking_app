import { readFileSync } from 'node:fs';
import admin from 'firebase-admin';
import { PersistentNotificationQueue } from './persistentQueue.js';
import { FirestoreNotificationListeners } from './firestoreListeners.js';
import { startDiagnosticHttpServer } from './server.js';

function loadServiceAccount() {
  const jsonInline = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (jsonInline && jsonInline.trim().startsWith('{')) {
    return JSON.parse(jsonInline);
  }
  const saPath =
    process.env.FIREBASE_SERVICE_ACCOUNT_PATH ||
    '/home/dell/Jaydeep/SmartMeet Backend /firebase-adminsdk.json';
  return JSON.parse(readFileSync(saPath, 'utf8'));
}

async function main() {
  const serviceAccount = loadServiceAccount();
  const projectId = serviceAccount.project_id || 'smartmeet-client-manager';
  const dryRun = String(process.env.FIREBASE_DRY_RUN || 'false').toLowerCase() === 'true';
  const port = Number(process.env.NOTIFICATION_SERVER_PORT || 3099);
  const pollMs = Number(process.env.QUEUE_POLL_INTERVAL_MS || 5000);
  const leaseMs = Number(process.env.PROCESSING_LEASE_MS || 30000);
  const maxRetries = Number(process.env.MAX_DELIVERY_RETRIES || 5);

  if (admin.apps.length === 0) {
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
      projectId,
    });
  }

  const db = admin.firestore();
  const messaging = admin.messaging();

  const queue = new PersistentNotificationQueue({
    db,
    messaging,
    dryRun,
    leaseMs,
    maxRetries,
  });

  const listeners = new FirestoreNotificationListeners({ db, queue });
  await listeners.start();

  // Immediately recover any pending/retrying/expired-lease events from prior runs
  await queue.processDueEvents(50);

  const pollTimer = setInterval(() => {
    queue.processDueEvents(25).catch((err) => {
      console.error('Queue poll error:', err instanceof Error ? err.message : String(err));
    });
  }, pollMs);

  const httpServer = await startDiagnosticHttpServer({
    port,
    host: process.env.HOST || '127.0.0.1',
    projectId,
    queue,
    listeners,
    dryRun,
  });

  console.log(
    JSON.stringify({
      msg: 'MyOwnFollow standalone Node.js 22 notification-server started',
      nodeVersion: process.version,
      projectId,
      dryRun,
      port,
      pollMs,
    }),
  );

  const shutdown = () => {
    clearInterval(pollTimer);
    listeners.stop();
    httpServer.close(() => process.exit(0));
  };

  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

main().catch((err) => {
  console.error('Fatal startup error:', err);
  process.exit(1);
});
