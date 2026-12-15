import { strict as assert } from "node:assert";
import { test } from "node:test";
import { requireEligibleMeetingCheckIn } from "../visit_checkin_policy";

const company = { status: "active" };
const member = { role: "member", isActive: true };
const employee = { isActive: true };
const meeting = { companyId: "a", organizationId: "a", assignedToUserId: "staff", status: "scheduled" };
const check = (c = company, m = member, e = employee, v = meeting) => requireEligibleMeetingCheckIn("staff", "a", c, m, e, v);
test("active assigned staff can pass the eligibility check", () => assert.doesNotThrow(() => check()));
test("unassigned staff cannot pass", () => assert.throws(() => check(company, member, employee, { ...meeting, assignedToUserId: "other" }), { code: "permission-denied" }));
test("inactive company or membership cannot pass", () => {
  assert.throws(() => check({ status: "suspended" }), { code: "permission-denied" });
  assert.throws(() => check(company, { ...member, isActive: false }), { code: "permission-denied" });
});
test("inactive employee status cannot pass even if isActive is missing", () => {
  assert.throws(() => requireEligibleMeetingCheckIn("staff", "a", company, member, { status: "inactive" }, meeting), { code: "permission-denied" });
});
test("missing membership is denied", () => {
  assert.throws(() => requireEligibleMeetingCheckIn("staff", "a", company, undefined, employee, meeting), { code: "permission-denied" });
});
test("cross-company and conflicting company identifiers are denied", () => {
  assert.throws(() => check(company, member, employee, { ...meeting, companyId: "b" }), { code: "permission-denied" });
});
test("cancelled, completed and unknown states fail closed", () => {
  for (const status of ["cancelled", "completed", "unknown"]) {
    assert.throws(() => check(company, member, employee, { ...meeting, status }), { code: "failed-precondition" });
  }
});
