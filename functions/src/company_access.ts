import { createHash, randomBytes } from "crypto";
import * as admin from "firebase-admin";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { requireActiveCompany, requireInvitationActor, requireInvitationRevocation } from "./company_access_policy";

const db = admin.firestore();
const ownerRoles = new Set(["owner", "admin"]);
// Owner is never client-assignable.  Admin remains available only to an
// existing owner; normal employee onboarding is Manager or Employee.
const assignableRoles = new Set(["admin", "manager", "employee"]);

function requireAuth(request: { auth?: { uid: string; token: admin.auth.DecodedIdToken } }) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign-in is required.");
  return request.auth;
}

function text(value: unknown, field: string, max = 160): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  return value.trim().slice(0, max);
}

async function actorMembership(companyId: string, uid: string) {
  const [member, employee, company] = await Promise.all([
    db.doc(`organizations/${companyId}/members/${uid}`).get(),
    db.doc(`companies/${companyId}/employees/${uid}`).get(),
    db.doc(`companies/${companyId}`).get(),
  ]);
  return requireInvitationActor(member.data(), employee.data(), company.data());
}

/** Validate the authenticated user's current tenant without trusting a client company ID. */
async function validateCompanySessionForUser(uid: string, code?: string) {
  const profile = (await db.doc(`users/${uid}`).get()).data();
  const companyId = String(profile?.companyId || profile?.organizationId || "");
  if (!companyId || companyId.includes("/") || profile?.isActive === false ||
      (profile?.companyId && profile?.organizationId && profile.companyId !== profile.organizationId) ||
      ["inactive", "suspended", "deactivated"].includes(String(profile?.status || "").toLowerCase())) {
    throw new HttpsError("permission-denied", "Company access is unavailable.");
  }
  const [company, member, employee] = await Promise.all([
    db.doc(`companies/${companyId}`).get(),
    db.doc(`organizations/${companyId}/members/${uid}`).get(),
    db.doc(`companies/${companyId}/employees/${uid}`).get(),
  ]);
  requireActiveCompany(company.data());
  if (!String(company.data()?.companyCode || "").trim() ||
      (code !== undefined && String(company.data()?.companyCode || "").trim().toUpperCase() !== code) ||
      !member.exists || member.data()?.isActive === false ||
      ["inactive", "suspended", "deactivated"].includes(String(member.data()?.status || "").toLowerCase()) ||
      !employee.exists || employee.data()?.isActive === false ||
      ["inactive", "suspended", "deactivated"].includes(String(employee.data()?.status || "").toLowerCase()) ||
      !["owner", "admin", "member"].includes(String(member.data()?.role || ""))) {
    throw new HttpsError("permission-denied", "Company code or account access is invalid.");
  }
  return { companyId, role: member.data()!.role };
}

export const validateCompanyLogin = onCall(async (request) => {
  const auth = requireAuth(request);
  return validateCompanySessionForUser(auth.uid, text(request.data?.companyCode, "Company code", 64).toUpperCase());
});

export const validateCompanySession = onCall(async (request) => {
  const auth = requireAuth(request);
  return validateCompanySessionForUser(auth.uid);
});

/**
 * The only path that grants an initial owner role. The client can create an
 * Auth account, but cannot write its own company, membership, or role docs.
 */
export const provisionCompanyOwner = onCall(async (request) => {
  const auth = requireAuth(request);
  if (auth.token.smartmeetOwnerProvisioning !== true) {
    throw new HttpsError("permission-denied", "Owner provisioning requires trusted administrator approval.");
  }
  const name = text(request.data?.name, "Name");
  const companyName = text(request.data?.companyName || `${name} Workspace`, "Company name");
  const phone = typeof request.data?.phone === "string" ? request.data.phone.trim().slice(0, 40) : "";
  const photoUrl = typeof request.data?.photoUrl === "string" ? request.data.photoUrl.trim().slice(0, 2048) : "";
  const authProvider = typeof request.data?.authProvider === "string" ? request.data.authProvider.slice(0, 32) : "email";
  const email = auth.token.email || "";
  const userRef = db.collection("users").doc(auth.uid);
  const companyId = `org_${auth.uid}`;
  const now = new Date().toISOString();

  await db.runTransaction(async (tx) => {
    const existing = await tx.get(userRef);
    if (existing.exists) {
      const data = existing.data()!;
      if (data.companyId !== companyId || data.role !== "super_admin") {
        throw new HttpsError("failed-precondition", "This account already belongs to a company. Accept an invitation instead.");
      }
      return;
    }
    const profile = {
      id: auth.uid, userId: auth.uid, name, email, phone, photoUrl,
      companyName, organizationName: companyName, companyId, organizationId: companyId,
      roleTitle: "Company Owner", role: "super_admin", orgRole: "owner",
      teamId: "", managerId: "", isActive: true, authProvider,
      fcmTokens: [], joinedAt: now, createdAt: now, updatedAt: now,
      serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    tx.create(userRef, profile);
    tx.create(db.doc(`companies/${companyId}`), {
      id: companyId, companyId, name: companyName, ownerUserId: auth.uid,
      industry: "", acceptableGpsAccuracyMeters: 50, requireCheckoutSelfie: true,
      createdAt: now, updatedAt: now, serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.create(db.doc(`organizations/${companyId}`), {
      id: companyId, name: companyName, ownerUserId: auth.uid,
      createdAt: now, updatedAt: now, serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.create(db.doc(`organizations/${companyId}/members/${auth.uid}`), {
      id: auth.uid, organizationId: companyId, userId: auth.uid, name, email, photoUrl,
      role: "owner", createdAt: now, updatedAt: now,
      serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.create(db.doc(`companies/${companyId}/employees/${auth.uid}`), {
      id: auth.uid, companyId, userId: auth.uid, name, email, phone,
      designation: "Company Owner", photoUrl, role: "super_admin", teamId: "", managerId: "",
      isActive: true, permissions: {}, joinedAt: now, createdAt: now, updatedAt: now,
      serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  const profile = await userRef.get();
  return profile.data();
});

export const createEmployeeInvitation = onCall(async (request) => {
  const auth = requireAuth(request);
  const companyId = text(request.data?.companyId, "Company ID", 128);
  const actor = await actorMembership(companyId, auth.uid);
  if (!ownerRoles.has(String(actor.role))) throw new HttpsError("permission-denied", "Only company owners and admins can invite employees.");
  const role = text(request.data?.role, "Role", 32);
  if (!assignableRoles.has(role)) throw new HttpsError("invalid-argument", "Invalid invitation role.");
  if (role === "admin") throw new HttpsError("permission-denied", "Staff invitations cannot grant administrator access.");
  const email = text(request.data?.email, "Email", 320).toLowerCase();
  if (!/^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$/.test(email)) throw new HttpsError("invalid-argument", "A valid email address is required.");
  const name = text(request.data?.name, "Name");
  const company = await db.doc(`companies/${companyId}`).get();
  if (!company.exists) throw new HttpsError("not-found", "Company not found.");
  const inviteCode = randomBytes(32).toString("base64url");
  const tokenHash = createHash("sha256").update(inviteCode).digest("hex");
  const now = new Date();
  const existingPending = await db.collection(`companies/${companyId}/invitations`)
    .where("email", "==", email).where("status", "==", "pending").get();
  if (existingPending.docs.some(doc => new Date(String(doc.data().expiresAt || "")).getTime() > now.getTime())) {
    throw new HttpsError("already-exists", "A pending invitation already exists for this email.");
  }
  const invitationRef = db.collection(`companies/${companyId}/invitations`).doc();
  const inviteLockRef = db.doc(`companies/${companyId}/invitation_locks/${createHash("sha256").update(email).digest("hex")}`);
  const invitation = {
    id: invitationRef.id, companyId, companyName: String(company.data()!.name || ""), email, name,
    phone: typeof request.data?.phone === "string" ? request.data.phone.trim().slice(0, 40) : "",
    designation: typeof request.data?.designation === "string" ? request.data.designation.trim().slice(0, 100) : "Employee",
    role, teamId: typeof request.data?.teamId === "string" ? request.data.teamId.slice(0, 128) : "",
    managerId: typeof request.data?.managerId === "string" ? request.data.managerId.slice(0, 128) : "",
    invitedByUserId: auth.uid, tokenHash, status: "pending", emailDeliveryStatus: "not_sent",
    expiresAt: new Date(now.getTime() + 7 * 86400000).toISOString(), createdAt: now.toISOString(), updatedAt: now.toISOString(),
    serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  await db.runTransaction(async (tx) => {
    const [lock, currentCompany, currentMember, currentEmployee] = await Promise.all([
      tx.get(inviteLockRef), tx.get(db.doc(`companies/${companyId}`)),
      tx.get(db.doc(`organizations/${companyId}/members/${auth.uid}`)),
      tx.get(db.doc(`companies/${companyId}/employees/${auth.uid}`)),
    ]);
    requireInvitationActor(currentMember.data(), currentEmployee.data(), currentCompany.data());
    if (lock.exists && lock.data()?.status === "pending" &&
        new Date(String(lock.data()?.expiresAt || "")).getTime() > Date.now()) {
      throw new HttpsError("already-exists", "A pending invitation already exists for this email.");
    }
    tx.create(invitationRef, invitation);
    tx.set(inviteLockRef, { invitationId: invitationRef.id, status: "pending", expiresAt: invitation.expiresAt });
  });
  await db.collection("audit_logs").add({
    type: "employee_invited", companyId, actorUserId: auth.uid,
    targetEmail: email, role, createdAt: now.toISOString(),
    serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  const { tokenHash: _, ...safeInvitation } = invitation;
  return { invitation: safeInvitation, inviteCode };
});

/** Revocation is server-only so a client cannot restore or alter invite state. */
export const revokeEmployeeInvitation = onCall(async (request) => {
  const auth = requireAuth(request);
  const companyId = text(request.data?.companyId, "Company ID", 128);
  const invitationId = text(request.data?.invitationId, "Invitation ID", 128);
  const actor = await actorMembership(companyId, auth.uid);
  if (!ownerRoles.has(String(actor.role))) {
    throw new HttpsError("permission-denied", "Only company owners and admins can revoke invitations.");
  }
  const ref = db.doc(`companies/${companyId}/invitations/${invitationId}`);
  await db.runTransaction(async (tx) => {
    const invitation = await tx.get(ref);
    requireInvitationRevocation(actor, invitation.data());
    const email = String(invitation.data()?.email || "").toLowerCase();
    const lockRef = db.doc(`companies/${companyId}/invitation_locks/${createHash("sha256").update(email).digest("hex")}`);
    const lock = await tx.get(lockRef);
    if (lock.data()?.invitationId === invitationId) tx.delete(lockRef);
    tx.update(ref, {
      status: "revoked", tokenHash: admin.firestore.FieldValue.delete(),
      revokedByUserId: auth.uid, updatedAt: new Date().toISOString(),
    });
  });
  await db.collection("audit_logs").add({
    type: "invitation_revoked", companyId, actorUserId: auth.uid, invitationId,
    createdAt: new Date().toISOString(),
    serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return { revoked: true };
});

export const acceptEmployeeInvitation = onCall(async (request) => {
  const auth = requireAuth(request);
  const inviteToken = text(request.data?.inviteToken, "Invitation code", 512);
  if (auth.token.email_verified !== true) throw new HttpsError("permission-denied", "Verify your email address before accepting an invitation.");
  const hash = createHash("sha256").update(inviteToken).digest("hex");
  const invitations = await db.collectionGroup("invitations").where("tokenHash", "==", hash).limit(1).get();
  if (invitations.empty) throw new HttpsError("not-found", "Invitation not found or expired.");
  const invitationRef = invitations.docs[0].ref;
  const now = new Date().toISOString();
  let result: Record<string, string> = {};
  await db.runTransaction(async (tx) => {
    const inv = await tx.get(invitationRef);
    const data = inv.data();
    if (!data || data.tokenHash !== hash) throw new HttpsError("not-found", "Invitation not found or expired.");
    if (invitationRef.parent.parent?.id !== data.companyId ||
        typeof data.invitedByUserId !== "string" || !data.invitedByUserId || data.invitedByUserId.includes("/")) {
      throw new HttpsError("failed-precondition", "This invitation is invalid.");
    }
    if (!["employee", "manager"].includes(String(data.role))) throw new HttpsError("failed-precondition", "Invitation has an invalid staff role.");
    const expiry = new Date(data.expiresAt).getTime();
    if (data.status !== "pending" || !Number.isFinite(expiry) || expiry <= Date.now()) throw new HttpsError("failed-precondition", "This invitation is no longer valid.");
    if (String(data.email).toLowerCase() !== String(auth.token.email || "").toLowerCase()) throw new HttpsError("permission-denied", "Sign in with the invited email address.");
    const userRef = db.doc(`users/${auth.uid}`);
    const user = await tx.get(userRef);
    if (user.exists && (user.data()!.companyId !== data.companyId ||
        (user.data()!.organizationId && user.data()!.organizationId !== data.companyId))) throw new HttpsError("failed-precondition", "This account already belongs to a company.");
    if (user.exists && user.data()!.isActive === false) throw new HttpsError("permission-denied", "This account is inactive.");
    const existingMember = await tx.get(db.doc(`organizations/${data.companyId}/members/${auth.uid}`));
    const existingEmployee = await tx.get(db.doc(`companies/${data.companyId}/employees/${auth.uid}`));
    if (existingMember.exists || existingEmployee.exists || user.exists) {
      throw new HttpsError("failed-precondition", "This account already has a profile or company membership. Contact your administrator.");
    }
    const company = await tx.get(db.doc(`companies/${data.companyId}`));
    if (!company.exists) throw new HttpsError("not-found", "Company no longer exists.");
    requireActiveCompany(company.data());
    const [inviterMember, inviterEmployee] = await Promise.all([
      tx.get(db.doc(`organizations/${data.companyId}/members/${data.invitedByUserId}`)),
      tx.get(db.doc(`companies/${data.companyId}/employees/${data.invitedByUserId}`)),
    ]);
    requireInvitationActor(inviterMember.data(), inviterEmployee.data(), company.data());
    const lockRef = db.doc(`companies/${data.companyId}/invitation_locks/${createHash("sha256").update(String(data.email).toLowerCase()).digest("hex")}`);
    const lock = await tx.get(lockRef);
    if (lock.data()?.invitationId !== invitationRef.id || lock.data()?.status !== "pending") {
      throw new HttpsError("failed-precondition", "This invitation has been superseded or revoked.");
    }
    const profile = { id: auth.uid, userId: auth.uid, name: data.name, email: auth.token.email || data.email, phone: data.phone || "", photoUrl: "", companyName: company.data()!.name || "", organizationName: company.data()!.name || "", companyId: data.companyId, organizationId: data.companyId, roleTitle: data.designation, role: data.role, orgRole: data.role === "admin" ? "admin" : "member", teamId: data.teamId || "", managerId: data.managerId || "", isActive: true, authProvider: "email", joinedAt: now, createdAt: user.data()?.createdAt || now, updatedAt: now, serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp() };
    tx.set(userRef, profile, { merge: true });
    tx.set(db.doc(`organizations/${data.companyId}/members/${auth.uid}`), { id: auth.uid, organizationId: data.companyId, userId: auth.uid, name: data.name, email: auth.token.email || data.email, role: profile.orgRole, createdAt: now, updatedAt: now, serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp() });
    tx.set(db.doc(`companies/${data.companyId}/employees/${auth.uid}`), { id: auth.uid, companyId: data.companyId, userId: auth.uid, name: data.name, email: auth.token.email || data.email, phone: data.phone || "", designation: data.designation, role: data.role, teamId: data.teamId || "", managerId: data.managerId || "", isActive: true, permissions: {}, joinedAt: now, createdAt: now, updatedAt: now, serverUpdatedAt: admin.firestore.FieldValue.serverTimestamp() });
    tx.update(invitationRef, { status: "accepted", acceptedByUserId: auth.uid, updatedAt: now, tokenHash: admin.firestore.FieldValue.delete() });
    if (lock.data()?.invitationId === invitationRef.id) tx.delete(lockRef);
    result = { companyId: data.companyId, companyName: String(company.data()!.name || ""), role: data.role, designation: data.designation || "Employee", teamId: data.teamId || "", managerId: data.managerId || "" };
  });
  return result;
});
