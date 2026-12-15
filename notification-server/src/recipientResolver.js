const INACTIVE_STATUSES = new Set([
  'inactive',
  'suspended',
  'deactivated',
  'deleted',
]);

const SUPERVISOR_ROLES = new Set([
  'manager',
  'team_leader',
  'admin',
  'super_admin',
  'superadmin',
  'owner',
]);

const ADMIN_ROLES = new Set([
  'admin',
  'super_admin',
  'superadmin',
  'company_admin',
  'owner',
]);

export function isRecordActive(isActive, status) {
  if (isActive === false) return false;
  const normalized = String(status || '').trim().toLowerCase();
  if (normalized && INACTIVE_STATUSES.has(normalized)) return false;
  return true;
}

export function isCandidateValidHeadForCompany(candidate, companyId, staffId) {
  if (!candidate.uid || candidate.uid === staffId) {
    return { valid: false, reason: 'missing_or_self' };
  }
  if (!candidate.memberExists || !candidate.employeeExists) {
    return { valid: false, reason: 'not_company_member' };
  }
  if (!isRecordActive(candidate.memberIsActive, candidate.memberStatus)) {
    return { valid: false, reason: 'member_inactive' };
  }
  if (!isRecordActive(candidate.employeeIsActive, candidate.employeeStatus)) {
    return { valid: false, reason: 'employee_inactive' };
  }
  if (candidate.userExists) {
    if (!isRecordActive(candidate.userIsActive, candidate.userStatus)) {
      return { valid: false, reason: 'user_inactive' };
    }
    if (candidate.userCompanyId && candidate.userCompanyId !== companyId) {
      return { valid: false, reason: 'cross_company_user' };
    }
  }
  const empRole = String(candidate.employeeRole || '').toLowerCase();
  const memRole = String(candidate.memberRole || '').toLowerCase();
  if (!SUPERVISOR_ROLES.has(empRole) && !ADMIN_ROLES.has(memRole)) {
    return { valid: false, reason: 'unauthorized_role' };
  }
  return { valid: true };
}

export function isCandidateValidCompanyAdmin(candidate, companyId, staffId) {
  if (!candidate.uid || candidate.uid === staffId) return false;
  if (!candidate.memberExists || !candidate.employeeExists) return false;
  if (!isRecordActive(candidate.memberIsActive, candidate.memberStatus)) return false;
  if (!isRecordActive(candidate.employeeIsActive, candidate.employeeStatus)) return false;
  if (candidate.userExists) {
    if (!isRecordActive(candidate.userIsActive, candidate.userStatus)) return false;
    if (candidate.userCompanyId && candidate.userCompanyId !== companyId) return false;
  }
  const empRole = String(candidate.employeeRole || '').toLowerCase();
  const memRole = String(candidate.memberRole || '').toLowerCase();
  return ADMIN_ROLES.has(empRole) || ADMIN_ROLES.has(memRole);
}

/**
 * Pure deterministic selector:
 * Active Authorized Assigned Head -> Otherwise Single Active Company Admin -> Unresolved.
 * Never returns both Head and Admin.
 */
export function selectPrimaryNotificationRecipient({
  companyId,
  staffId,
  headCandidates,
  adminCandidates,
  companyOwnerUserId = '',
}) {
  const checkedCandidates = [];

  for (const head of headCandidates) {
    if (!head.uid) continue;
    checkedCandidates.push(head.uid);
    const check = isCandidateValidHeadForCompany(head, companyId, staffId);
    if (check.valid) {
      return {
        recipientId: head.uid,
        resolutionReason: 'assigned_head',
        checkedCandidates,
      };
    }
  }

  const validAdmins = adminCandidates.filter((a) =>
    isCandidateValidCompanyAdmin(a, companyId, staffId),
  );
  for (const admin of validAdmins) {
    if (!checkedCandidates.includes(admin.uid)) {
      checkedCandidates.push(admin.uid);
    }
  }

  if (validAdmins.length > 0) {
    validAdmins.sort((a, b) => {
      const aIsAdmin = String(a.employeeRole).toLowerCase() === 'admin' ? 0 : 1;
      const bIsAdmin = String(b.employeeRole).toLowerCase() === 'admin' ? 0 : 1;
      if (aIsAdmin !== bIsAdmin) return aIsAdmin - bIsAdmin;
      if (companyOwnerUserId) {
        const aIsOwner = a.uid === companyOwnerUserId ? 0 : 1;
        const bIsOwner = b.uid === companyOwnerUserId ? 0 : 1;
        if (aIsOwner !== bIsOwner) return aIsOwner - bIsOwner;
      }
      return a.uid.localeCompare(b.uid);
    });
    return {
      recipientId: validAdmins[0].uid,
      resolutionReason: 'company_admin_fallback',
      checkedCandidates,
    };
  }

  return {
    recipientId: null,
    resolutionReason: 'unresolved',
    checkedCandidates,
    failureReason: 'no_active_authorized_head_or_company_admin',
  };
}

async function loadCandidateAuthRecord(db, companyId, uid) {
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
    employeeStatus: String(emp.status || ''),
    employeeRole: String(emp.role || ''),
    memberExists: memSnap.exists,
    memberIsActive: mem.isActive !== false,
    memberStatus: String(mem.status || ''),
    memberRole: String(mem.role || ''),
    userExists: userSnap.exists,
    userIsActive: usr.isActive !== false,
    userCompanyId: String(usr.companyId || usr.organizationId || '').trim(),
    userStatus: String(usr.status || ''),
  };
}

export async function resolveStaffNotificationRecipient(
  db,
  { companyId: rawCompanyId, staffId: rawStaffId, eventTeamId = '', eventManagerId = '' },
) {
  const companyId = String(rawCompanyId || '').trim();
  const staffId = String(rawStaffId || '').trim();

  if (!companyId || !staffId) {
    return {
      recipientId: null,
      resolutionReason: 'unresolved',
      checkedCandidates: [],
      failureReason: 'missing_company_or_staff_id',
      staffName: 'Staff',
    };
  }

  const companySnap = await db.doc(`companies/${companyId}`).get();
  const companyData = companySnap.data();
  if (!companySnap.exists || !isRecordActive(companyData?.isActive, companyData?.status)) {
    return {
      recipientId: null,
      resolutionReason: 'unresolved',
      checkedCandidates: [],
      failureReason: 'company_missing_or_inactive',
      staffName: 'Staff',
    };
  }

  const [staffEmpSnap, staffUserSnap, staffMemSnap] = await Promise.all([
    db.doc(`companies/${companyId}/employees/${staffId}`).get(),
    db.doc(`users/${staffId}`).get(),
    db.doc(`organizations/${companyId}/members/${staffId}`).get(),
  ]);
  const staffEmp = staffEmpSnap.data() || {};
  const staffUser = staffUserSnap.data() || {};
  const staffMem = staffMemSnap.data() || {};

  // Verify acting staff belongs to company and is active
  if (!staffEmpSnap.exists && !staffMemSnap.exists) {
    const userComp = String(staffUser.companyId || staffUser.organizationId || '').trim();
    if (userComp && userComp !== companyId) {
      return {
        recipientId: null,
        resolutionReason: 'unresolved',
        checkedCandidates: [],
        failureReason: 'staff_cross_company_rejected',
        staffName: String(staffUser.name || 'Staff'),
      };
    }
  }

  const staffName = String(
    staffEmp.name || staffUser.name || staffMem.name || 'Staff',
  ).trim();

  const rawTeamId = String(
    staffEmp.teamId || staffUser.teamId || eventTeamId || '',
  ).trim();
  let teamManagerId = '';
  if (rawTeamId) {
    const teamSnap = await db.doc(`companies/${companyId}/teams/${rawTeamId}`).get();
    teamManagerId = String(teamSnap.data()?.managerId || '').trim();
  }

  const orderedHeadIds = [];
  for (const rawId of [
    staffEmp.managerId,
    teamManagerId,
    staffUser.managerId,
    eventManagerId,
  ]) {
    const clean = typeof rawId === 'string' ? rawId.trim() : '';
    if (clean && clean !== staffId && !orderedHeadIds.includes(clean)) {
      orderedHeadIds.push(clean);
    }
  }

  const headCandidates = await Promise.all(
    orderedHeadIds.map((hid) => loadCandidateAuthRecord(db, companyId, hid)),
  );

  const validHead = headCandidates.find(
    (h) => isCandidateValidHeadForCompany(h, companyId, staffId).valid,
  );
  if (validHead) {
    return {
      ...selectPrimaryNotificationRecipient({
        companyId,
        staffId,
        headCandidates,
        adminCandidates: [],
        companyOwnerUserId: String(companyData?.ownerUserId || '').trim(),
      }),
      staffName,
    };
  }

  const adminRoleValues = [
    'admin',
    'super_admin',
    'superAdmin',
    'company_admin',
    'owner',
    'ADMIN',
    'SUPER_ADMIN',
  ];
  const [adminEmployeesSnap, adminMembersSnap] = await Promise.all([
    db
      .collection(`companies/${companyId}/employees`)
      .where('role', 'in', adminRoleValues)
      .limit(20)
      .get(),
    db
      .collection(`organizations/${companyId}/members`)
      .where('role', 'in', adminRoleValues)
      .limit(20)
      .get(),
  ]);

  const adminIds = new Set();
  for (const d of [...adminEmployeesSnap.docs, ...adminMembersSnap.docs]) {
    const uid = String(d.data()?.userId || d.id).trim();
    if (uid && uid !== staffId) adminIds.add(uid);
  }
  const ownerUid = String(companyData?.ownerUserId || '').trim();
  if (ownerUid && ownerUid !== staffId) adminIds.add(ownerUid);

  const adminCandidates = await Promise.all(
    Array.from(adminIds).map((aid) => loadCandidateAuthRecord(db, companyId, aid)),
  );

  return {
    ...selectPrimaryNotificationRecipient({
      companyId,
      staffId,
      headCandidates,
      adminCandidates,
      companyOwnerUserId: ownerUid,
    }),
    staffName,
  };
}
