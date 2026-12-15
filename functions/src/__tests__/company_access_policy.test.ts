import { strict as assert } from "node:assert";
import { test } from "node:test";
import { requireActiveCompany, requireInvitationActor, requireInvitationRevocation } from "../company_access_policy";

const owner = { role: "owner", isActive: true };
const employee = { isActive: true };
const company = { status: "active", isActive: true };
const denied = (fn: () => unknown) => assert.throws(fn, { code: "permission-denied" });

test("active owner at an active company can manage invitations", () => {
  assert.equal(requireInvitationActor(owner, employee, company).role, "owner");
});
test("inactive membership or employee is denied", () => {
  denied(() => requireInvitationActor({ ...owner, isActive: false }, employee, company));
  denied(() => requireInvitationActor(owner, { isActive: false }, company));
});
test("suspended company is denied", () => {
  denied(() => requireInvitationActor(owner, employee, { status: "suspended" }));
});
test("inactive company is denied", () => {
  denied(() => requireActiveCompany({ status: "inactive" }));
  denied(() => requireActiveCompany({ isActive: false }));
});
test("company admin cannot revoke an admin invitation", () => {
  denied(() => requireInvitationRevocation({ role: "admin" }, { status: "pending", role: "admin" }));
});
test("owner can revoke pending admin and staff invitations", () => {
  for (const role of ["admin", "manager", "employee"]) {
    assert.doesNotThrow(() => requireInvitationRevocation(owner, { status: "pending", role }));
  }
});
test("non-admin and missing actors cannot manage or revoke invitations", () => {
  denied(() => requireInvitationActor({ role: "member" }, employee, company));
  denied(() => requireInvitationActor(undefined, undefined, company));
  denied(() => requireInvitationRevocation({ role: "member" }, { status: "pending" }));
});
test("legacy employee without membership is denied", () => {
  denied(() => requireInvitationActor(undefined, employee, company));
});
test("member without employee record is denied", () => {
  denied(() => requireInvitationActor(owner, undefined, company));
});
test("revocation requires a pending invitation", () => {
  assert.throws(() => requireInvitationRevocation(owner, { status: "accepted" }), { code: "failed-precondition" });
});
