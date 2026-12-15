import * as admin from "firebase-admin";
import { RecipientResolutionResult } from "./notification.types";

const INACTIVE_STATUSES = new Set(["inactive", "suspended", "deactivated", "deleted"]);
const SUPERVISOR_ROLES = new Set([
  "manager",
  "team_leader",
  "admin",
  "super_admin",
  "superadmin",
  "owner",
]);
const ADMIN_ROLES = new Set(["admin", "super_admin", "superadmin", "owner"]);

export interface CandidateAuthRecord {
  uid: string;
  companyId: string;
  employeeExists: boolean;
  employeeIsActive: boolean;
  employeeStatus: string;
  employeeRole: string;
  memberExists: boolean;
  memberIsActive: boolean;
  memberStatus: string;
  memberRole: string;
  userExists: boolean;
  userIsActive: boolean;
  userCompanyId: string;
  userStatus: string;
}

export function isRecordActive(
  isActive: unknown,
  status: unknown
): boolean {
  if (isActive === false) return false;
  const normalized = String(status || "").trim().toLowerCase();
  if (normalized && INACTIVE_STATUSES.has(normalized)) return false;
  return true;
}

export function isCandidateValidHeadForCompany(
  candidate: CandidateAuthRecord,
  companyId: string,
  staffId: string
): { valid: boolean; reason?: string } {
  if (!candidate.uid || candidate.uid === staffId) {
    return { valid: false, reason: "missing_or_self" };
  }
  if (!candidate.memberExists || !candidate.employeeExists) {
    return { valid: false, reason: "not_company_member" };
  }
  if (!isRecordActive(candidate.memberIsActive, candidate.memberStatus)) {
    return { valid: false, reason: "member_inactive" };
  }
  if (!isRecordActive(candidate.employeeIsActive, candidate.employeeStatus)) {
    return { valid: false, reason: "employee_inactive" };
  }
  if (candidate.userExists) {
    if (!isRecordActive(candidate.userIsActive, candidate.userStatus)) {
      return { valid: false, reason: "user_inactive" };
    }
    if (candidate.userCompanyId && candidate.userCompanyId !== companyId) {
      return { valid: false, reason: "cross_company_user" };
    }
  }
  const empRole = candidate.employeeRole.toLowerCase();
  const memRole = candidate.memberRole.toLowerCase();
  if (!SUPERVISOR_ROLES.has(empRole) && !ADMIN_ROLES.has(memRole)) {
    return { valid: false, reason: "unauthorized_role" };
  }
  return { valid: true };
}

export function isCandidateValidCompanyAdmin(
  candidate: CandidateAuthRecord,
  companyId: string,
  staffId: string
): boolean {
  if (!candidate.uid || candidate.uid === staffId) return false;
  if (!candidate.memberExists || !candidate.employeeExists) return false;
  if (!isRecordActive(candidate.memberIsActive, candidate.memberStatus)) return false;
  if (!isRecordActive(candidate.employeeIsActive, candidate.employeeStatus)) return false;
  if (candidate.userExists) {
    if (!isRecordActive(candidate.userIsActive, candidate.userStatus)) return false;
    if (candidate.userCompanyId && candidate.userCompanyId !== companyId) return false;
  }
  const empRole = candidate.employeeRole.toLowerCase();
  const memRole = candidate.memberRole.toLowerCase();
  return ADMIN_ROLES.has(empRole) || ADMIN_ROLES.has(memRole);
}

/**
 * Pure deterministic selector implementing:
 *   Assigned Active Authorized Head -> Otherwise Single Active Company Admin -> Unresolved
 * Never returns both Head and Company Admin.
 */
export function selectPrimaryNotificationRecipient(params: {
  companyId: string;
  staffId: string;
  headCandidates: CandidateAuthRecord[];
  adminCandidates: CandidateAuthRecord[];
  companyOwnerUserId?: string;
}): RecipientResolutionResult {
  const checkedCandidates: string[] = [];

  for (const head of params.headCandidates) {
    if (!head.uid) continue;
    checkedCandidates.push(head.uid);
    const check = isCandidateValidHeadForCompany(
      head,
      params.companyId,
      params.staffId
    );
    if (check.valid) {
      return {
        recipientId: head.uid,
        resolutionReason: "assigned_head",
        checkedCandidates,
      };
    }
  }

  const validAdmins = params.adminCandidates.filter((a) =>
    isCandidateValidCompanyAdmin(a, params.companyId, params.staffId)
  );
  for (const a of validAdmins) {
    if (!checkedCandidates.includes(a.uid)) checkedCandidates.push(a.uid);
  }

  if (validAdmins.length > 0) {
    // Prefer dedicated Company Admin (`admin`) over `super_admin`/`owner`, or company owner if present
    validAdmins.sort((a, b) => {
      const aIsAdmin = a.employeeRole.toLowerCase() === "admin" ? 0 : 1;
      const bIsAdmin = b.employeeRole.toLowerCase() === "admin" ? 0 : 1;
      if (aIsAdmin !== bIsAdmin) return aIsAdmin - bIsAdmin;
      if (params.companyOwnerUserId) {
        const aIsOwner = a.uid === params.companyOwnerUserId ? 0 : 1;
        const bIsOwner = b.uid === params.companyOwnerUserId ? 0 : 1;
        if (aIsOwner !== bIsOwner) return aIsOwner - bIsOwner;
      }
      return a.uid.localeCompare(b.uid);
    });
    return {
      recipientId: validAdmins[0].uid,
      resolutionReason: "company_admin_fallback",
      checkedCandidates,
    };
  }

  return {
    recipientId: null,
    resolutionReason: "unresolved",
    checkedCandidates,
    failureReason: "no_active_authorized_head_or_company_admin",
  };
}

async function loadCandidateAuthRecord(
  db: admin.firestore.Firestore,
  companyId: string,
  uid: string
): Promise<CandidateAuthRecord> {
  const [empSnap, memSnap, userSnap] = await Promise.all([
    db.doc(`companies/${companyId}/employees/${uid}`).get(),
    db.doc(`organizations/${companyId}/members/${uid}`).get(),
    db.doc(`users/${uid}`).get(),
  ]);
  const emp = empSnap.data() || {};
  const mem = memSnap.data() || {};
  const usr = userSnap.data() || {};
  return {
    uid,
    companyId,
    employeeExists: empSnap.exists,
    employeeIsActive: emp.isActive !== false,
    employeeStatus: String(emp.status || ""),
    employeeRole: String(emp.role || ""),
    memberExists: memSnap.exists,
    memberIsActive: mem.isActive !== false,
    memberStatus: String(mem.status || ""),
    memberRole: String(mem.role || ""),
    userExists: userSnap.exists,
    userIsActive: usr.isActive !== false,
    userCompanyId: String(usr.companyId || usr.organizationId || "").trim(),
    userStatus: String(usr.status || ""),
  };
}

/**
 * Resolves the single authoritative reporting recipient for a staff activity
 * strictly from Firestore data:
 *   1. Staff's assigned primary Head (employees/{staffId}.managerId -> team.managerId -> users/{staffId}.managerId -> eventManagerId)
 *   2. Active Company Admin fallback (only if Head is missing, inactive, deleted, cross-company, or unauthorized)
 *   3. Unresolved (logged & queued for retry)
 */
export async function resolveStaffNotificationRecipient(
  db: admin.firestore.Firestore,
  params: {
    companyId: string;
    staffId: string;
    eventTeamId?: string;
    eventManagerId?: string;
  }
): Promise<RecipientResolutionResult> {
  const companyId = params.companyId.trim();
  const staffId = params.staffId.trim();

  if (!companyId || !staffId) {
    return {
      recipientId: null,
      resolutionReason: "unresolved",
      checkedCandidates: [],
      failureReason: "missing_company_or_staff_id",
    };
  }

  const companySnap = await db.doc(`companies/${companyId}`).get();
  const companyData = companySnap.data();
  if (
    !companySnap.exists ||
    !isRecordActive(companyData?.isActive, companyData?.status)
  ) {
    return {
      recipientId: null,
      resolutionReason: "unresolved",
      checkedCandidates: [],
      failureReason: "company_missing_or_inactive",
    };
  }

  const [staffEmpSnap, staffUserSnap] = await Promise.all([
    db.doc(`companies/${companyId}/employees/${staffId}`).get(),
    db.doc(`users/${staffId}`).get(),
  ]);
  const staffEmp = staffEmpSnap.data() || {};
  const staffUser = staffUserSnap.data() || {};

  // Determine primary reporting Head strictly from authoritative company fields
  const rawTeamId = String(
    staffEmp.teamId || staffUser.teamId || params.eventTeamId || ""
  ).trim();
  let teamManagerId = "";
  if (rawTeamId) {
    const teamSnap = await db
      .doc(`companies/${companyId}/teams/${rawTeamId}`)
      .get();
    teamManagerId = String(teamSnap.data()?.managerId || "").trim();
  }

  const orderedHeadIds: string[] = [];
  for (const rawId of [
    staffEmp.managerId,
    teamManagerId,
    staffUser.managerId,
    params.eventManagerId,
  ]) {
    const clean = typeof rawId === "string" ? rawId.trim() : "";
    if (clean && clean !== staffId && !orderedHeadIds.includes(clean)) {
      orderedHeadIds.push(clean);
    }
  }

  const headCandidates = await Promise.all(
    orderedHeadIds.map((hid) => loadCandidateAuthRecord(db, companyId, hid))
  );

  // Only query Company Admins if no valid Head exists
  const quickValidHead = headCandidates.find(
    (h) => isCandidateValidHeadForCompany(h, companyId, staffId).valid
  );
  if (quickValidHead) {
    return selectPrimaryNotificationRecipient({
      companyId,
      staffId,
      headCandidates,
      adminCandidates: [],
      companyOwnerUserId: String(companyData?.ownerUserId || "").trim(),
    });
  }

  const adminEmployeesSnap = await db
    .collection(`companies/${companyId}/employees`)
    .where("role", "in", ["admin", "super_admin", "superAdmin", "owner"])
    .limit(20)
    .get();

  const adminIds = new Set<string>();
  for (const d of adminEmployeesSnap.docs) {
    const uid = String(d.data()?.userId || d.id).trim();
    if (uid && uid !== staffId) adminIds.add(uid);
  }
  const ownerUid = String(companyData?.ownerUserId || "").trim();
  if (ownerUid && ownerUid !== staffId) adminIds.add(ownerUid);

  const adminCandidates = await Promise.all(
    Array.from(adminIds).map((aid) => loadCandidateAuthRecord(db, companyId, aid))
  );

  return selectPrimaryNotificationRecipient({
    companyId,
    staffId,
    headCandidates,
    adminCandidates,
    companyOwnerUserId: ownerUid,
  });
}
