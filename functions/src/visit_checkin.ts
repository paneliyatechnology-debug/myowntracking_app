import { createHash, randomBytes } from "crypto";
import * as admin from "firebase-admin";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { requireEligibleMeetingCheckIn } from "./visit_checkin_policy";

function id(value: unknown, label: string): string {
  if (typeof value !== "string" || !value || value.length > 128 || value.includes("/") || value === "." || value === "..") {
    throw new HttpsError("invalid-argument", `Invalid ${label}.`);
  }
  return value;
}

/** Creates a server-owned pending visit. Upload remains disabled until revocation is implemented. */
export const authorizeVisitCheckIn = onCall(async request => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in is required.");
  const uid = request.auth.uid;
  const companyId = id(request.data?.companyId, "company ID");
  const meetingId = id(request.data?.meetingId, "meeting ID");
  const account = await admin.auth().getUser(uid);
  if (account.disabled) throw new HttpsError("permission-denied", "Account is disabled.");
  const db = admin.firestore();
  const company = db.doc(`companies/${companyId}`);
  const member = db.doc(`organizations/${companyId}/members/${uid}`);
  const employee = db.doc(`companies/${companyId}/employees/${uid}`);
  const meeting = db.doc(`companies/${companyId}/meetings/${meetingId}`);
  const lockId = createHash("sha256").update(meetingId).digest("hex");
  const lock = db.doc(`companies/${companyId}/visit_checkin_locks/${lockId}`);
  const visitId = db.collection("_ids").doc().id;
  const authorizationId = randomBytes(24).toString("hex");
  const visit = db.doc(`companies/${companyId}/visits/${visitId}`);
  const authorization = db.doc(`organizations/${companyId}/visit_upload_authorizations/${authorizationId}`);
  const path = `companies/${companyId}/visits/${visitId}/checkin_selfie.jpg`;
  const expiresAt = Timestamp.fromMillis(Date.now() + 5 * 60 * 1000);
  return db.runTransaction(async tx => {
    const [companySnap, memberSnap, employeeSnap, meetingSnap, existingLock] = await Promise.all([
      tx.get(company), tx.get(member), tx.get(employee), tx.get(meeting), tx.get(lock),
    ]);
    requireEligibleMeetingCheckIn(uid, companyId, companySnap.data(), memberSnap.data(), employeeSnap.data(), meetingSnap.data());
    if (existingLock.exists) {
      const prior = existingLock.data()!;
      const priorVisitId = id(prior.visitId, "existing visit ID");
      const priorAuthId = id(prior.authorizationId, "existing authorization ID");
      const priorVisitRef = db.doc(`companies/${companyId}/visits/${priorVisitId}`);
      const priorAuthRef = db.doc(`organizations/${companyId}/visit_upload_authorizations/${priorAuthId}`);
      const [priorVisit, priorAuth] = await Promise.all([tx.get(priorVisitRef), tx.get(priorAuthRef)]);
      const priorData = priorAuth.data();
      if (!priorVisit.exists || !priorData || priorData.visitId !== priorVisitId ||
          priorData.meetingId !== meetingId || priorData.authorizedUid !== prior.uid ||
          priorVisit.data()?.meetingId !== meetingId || priorVisit.data()?.userId !== prior.uid ||
          priorData.status !== "blocked_pending_revocation_design" || priorVisit.data()?.visitStatus !== "pending_upload" ||
          !(priorData.expiresAt instanceof Timestamp)) {
        throw new HttpsError("failed-precondition", "Existing check-in requires review.");
      }
      if (priorData.expiresAt.toMillis() > Date.now()) {
        if (prior.uid !== uid) throw new HttpsError("failed-precondition", "Another check-in is pending.");
        return { visitId: priorVisitId, authorizationId: priorAuthId, status: "upload_unavailable" };
      }
      tx.update(priorVisitRef, { visitStatus: "authorization_expired", updatedAt: FieldValue.serverTimestamp() });
      tx.update(priorAuthRef, { status: "expired", updatedAt: FieldValue.serverTimestamp() });
    }
    const now = FieldValue.serverTimestamp();
    tx.create(visit, { id: visitId, visitId, companyId, organizationId: companyId, userId: uid,
      employeeId: uid, meetingId, clientId: meetingSnap.data()!.clientId || "", visitStatus: "pending_upload", createdAt: now, updatedAt: now });
    tx.create(authorization, { authorizationId, companyId, meetingId, visitId, authorizedUid: uid,
      status: "blocked_pending_revocation_design", storagePath: path, expiresAt, createdAt: now,
      allowedContentType: "image/jpeg", maxSizeBytes: 5 * 1024 * 1024 });
    tx.set(lock, { uid, meetingId, visitId, authorizationId, expiresAt, createdAt: now });
    return { visitId, authorizationId, status: "upload_unavailable" };
  });
});

/** Abandon only the caller's exact blocked attempt; never releases a newer lock. */
export const abandonVisitCheckIn = onCall(async request => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in is required.");
  const uid = request.auth.uid;
  const companyId = id(request.data?.companyId, "company ID");
  const meetingId = id(request.data?.meetingId, "meeting ID");
  const visitId = id(request.data?.visitId, "visit ID");
  const authorizationId = id(request.data?.authorizationId, "authorization ID");
  const account = await admin.auth().getUser(uid);
  if (account.disabled) throw new HttpsError("permission-denied", "Account is disabled.");
  const db = admin.firestore();
  const lock = db.doc(`companies/${companyId}/visit_checkin_locks/${createHash("sha256").update(meetingId).digest("hex")}`);
  const visit = db.doc(`companies/${companyId}/visits/${visitId}`);
  const authorization = db.doc(`organizations/${companyId}/visit_upload_authorizations/${authorizationId}`);
  return db.runTransaction(async tx => {
    const [lockSnap, visitSnap, authSnap] = await Promise.all([tx.get(lock), tx.get(visit), tx.get(authorization)]);
    const v = visitSnap.data();
    const a = authSnap.data();
    if (!v || !a || v.userId !== uid || v.meetingId !== meetingId ||
        a.authorizedUid !== uid || a.companyId !== companyId || a.meetingId !== meetingId || a.visitId !== visitId) {
      throw new HttpsError("permission-denied", "Check-in attempt does not belong to this account.");
    }
    if (v.visitStatus === "cancelled" && a.status === "revoked") {
      return { abandoned: true };
    }
    const current = lockSnap.data();
    if (!current || current.uid !== uid || current.meetingId !== meetingId ||
        current.visitId !== visitId || current.authorizationId !== authorizationId ||
        v.visitStatus !== "pending_upload" || a.status !== "blocked_pending_revocation_design") {
      throw new HttpsError("failed-precondition", "Check-in attempt is no longer pending.");
    }
    const now = FieldValue.serverTimestamp();
    tx.update(visit, { visitStatus: "cancelled", updatedAt: now });
    tx.update(authorization, { status: "revoked", updatedAt: now });
    tx.delete(lock);
    return { abandoned: true };
  });
});
