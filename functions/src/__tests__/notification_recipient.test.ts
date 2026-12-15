import test = require("node:test");
import assert = require("node:assert/strict");
import {
  CandidateAuthRecord,
  selectPrimaryNotificationRecipient,
} from "../notifications/notification-recipient.service";
import { buildNotificationTemplate } from "../notifications/notification-templates";

function makeCandidate(
  overrides: Partial<CandidateAuthRecord> & { uid: string }
): CandidateAuthRecord {
  return {
    companyId: "comp_a",
    employeeExists: true,
    employeeIsActive: true,
    employeeStatus: "active",
    employeeRole: "manager",
    memberExists: true,
    memberIsActive: true,
    memberStatus: "active",
    memberRole: "member",
    userExists: true,
    userIsActive: true,
    userCompanyId: "comp_a",
    userStatus: "active",
    ...overrides,
  };
}

test("Scenario 1 & 5: Active authorized Head receives notification alone; Company Admin is excluded", () => {
  const head = makeCandidate({ uid: "head_1", employeeRole: "manager" });
  const admin = makeCandidate({
    uid: "admin_1",
    employeeRole: "admin",
    memberRole: "admin",
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [head],
    adminCandidates: [admin],
  });
  assert.equal(res.recipientId, "head_1");
  assert.equal(res.resolutionReason, "assigned_head");
});

test("Scenario 2: Missing Head falls back to active Company Admin", () => {
  const admin = makeCandidate({
    uid: "admin_1",
    employeeRole: "admin",
    memberRole: "admin",
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [],
    adminCandidates: [admin],
  });
  assert.equal(res.recipientId, "admin_1");
  assert.equal(res.resolutionReason, "company_admin_fallback");
});

test("Scenario 3: Inactive or suspended Head falls back to active Company Admin", () => {
  const inactiveHead = makeCandidate({
    uid: "head_1",
    employeeIsActive: false,
    employeeStatus: "inactive",
  });
  const admin = makeCandidate({
    uid: "admin_1",
    employeeRole: "super_admin",
    memberRole: "owner",
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [inactiveHead],
    adminCandidates: [admin],
  });
  assert.equal(res.recipientId, "admin_1");
  assert.equal(res.resolutionReason, "company_admin_fallback");
});

test("Scenario 4: Cross-company Head is rejected and falls back to Company Admin", () => {
  const crossCompanyHead = makeCandidate({
    uid: "head_b",
    employeeExists: false,
    memberExists: false,
    userCompanyId: "comp_b",
  });
  const admin = makeCandidate({
    uid: "admin_1",
    employeeRole: "admin",
    memberRole: "admin",
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [crossCompanyHead],
    adminCandidates: [admin],
  });
  assert.equal(res.recipientId, "admin_1");
  assert.equal(res.resolutionReason, "company_admin_fallback");
});

test("Unauthorized employee role as Head is rejected in favor of Company Admin", () => {
  const peerEmployee = makeCandidate({
    uid: "staff_2",
    employeeRole: "employee",
    memberRole: "member",
  });
  const admin = makeCandidate({
    uid: "admin_1",
    employeeRole: "admin",
    memberRole: "admin",
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [peerEmployee],
    adminCandidates: [admin],
  });
  assert.equal(res.recipientId, "admin_1");
  assert.equal(res.resolutionReason, "company_admin_fallback");
});

test("Scenario 13: Unresolved when neither valid Head nor active Company Admin exists", () => {
  const inactiveAdmin = makeCandidate({
    uid: "admin_1",
    employeeRole: "admin",
    memberRole: "admin",
    employeeIsActive: false,
  });
  const res = selectPrimaryNotificationRecipient({
    companyId: "comp_a",
    staffId: "staff_1",
    headCandidates: [],
    adminCandidates: [inactiveAdmin],
  });
  assert.equal(res.recipientId, null);
  assert.equal(res.resolutionReason, "unresolved");
  assert.equal(res.failureReason, "no_active_authorized_head_or_company_admin");
});

test("Notification templates produce concise messages and exact section routes", () => {
  const visitDone = buildNotificationTemplate({
    eventId: "e1",
    eventType: "visit_completed",
    activityType: "visit",
    companyId: "comp_a",
    staffId: "s1",
    staffName: "Rahul",
    entityType: "visit",
    entityId: "v1",
    visitId: "v1",
    businessName: "ABC Traders",
  });
  assert.equal(visitDone.title, "New Visit Activity");
  assert.equal(visitDone.body, "Rahul completed a client visit for ABC Traders.");
  assert.equal(visitDone.navigationRoute, "/visits/v1");

  const selfie = buildNotificationTemplate({
    eventId: "e2",
    eventType: "visit_selfie_uploaded",
    activityType: "visit_selfie",
    companyId: "comp_a",
    staffId: "s1",
    staffName: "Rahul",
    entityType: "visit",
    entityId: "v1",
    visitId: "v1",
    businessName: "ABC Traders",
  });
  assert.equal(selfie.title, "Visit Selfie Uploaded");
  assert.equal(selfie.navigationRoute, "/visits/v1?section=selfie");

  const checkin = buildNotificationTemplate({
    eventId: "e3",
    eventType: "visit_checked_in",
    activityType: "visit",
    companyId: "comp_a",
    staffId: "s1",
    staffName: "Rahul",
    entityType: "visit",
    entityId: "v1",
    visitId: "v1",
    businessName: "ABC Traders",
  });
  assert.equal(checkin.title, "Staff Check-in");
  assert.equal(checkin.body, "Rahul checked in at ABC Traders.");
  assert.equal(checkin.navigationRoute, "/visits/v1?section=location");

  const fupDone = buildNotificationTemplate({
    eventId: "e4",
    eventType: "followup_completed",
    activityType: "followup",
    companyId: "comp_a",
    staffId: "s1",
    staffName: "Rahul",
    entityType: "followup",
    entityId: "f1",
    followUpId: "f1",
    businessName: "ABC Traders",
  });
  assert.equal(fupDone.title, "Follow-up Completed");
  assert.equal(fupDone.body, "Rahul completed a follow-up with ABC Traders.");
  assert.equal(fupDone.navigationRoute, "/followups?followupId=f1");
});
