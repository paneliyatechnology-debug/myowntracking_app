import { HttpsError } from "firebase-functions/v2/https";

type RecordData = Record<string, unknown> | undefined;

export function requireActiveCompany(company: RecordData): void {
  const status = String(company?.status || "").toLowerCase();
  if (!company || company.isActive === false ||
      ["suspended", "inactive", "deactivated"].includes(status)) {
    throw new HttpsError("permission-denied", "Company access is inactive or unavailable.");
  }
}

export function requireInvitationActor(
  member: RecordData, employee: RecordData, company: RecordData,
): Record<string, unknown> {
  if (!member) throw new HttpsError("permission-denied", "You are not a member of this company.");
  requireActiveCompany(company);
  if (!employee || employee.isActive === false || member.isActive === false ||
      ["inactive", "suspended", "deactivated"].includes(String(employee.status || "").toLowerCase()) ||
      ["inactive", "suspended", "deactivated"].includes(String(member.status || "").toLowerCase())) {
    throw new HttpsError("permission-denied", "Company access is inactive or unavailable.");
  }
  if (member.role !== "owner" && member.role !== "admin") {
    throw new HttpsError("permission-denied", "Only company owners and admins can manage invitations.");
  }
  return member;
}

export function requireInvitationRevocation(actor: RecordData, invitation: RecordData): void {
  if (!actor || (actor.role !== "owner" && actor.role !== "admin")) {
    throw new HttpsError("permission-denied", "Only company owners and admins can revoke invitations.");
  }
  if (!invitation || invitation.status !== "pending") {
    throw new HttpsError("failed-precondition", "Invitation is no longer pending.");
  }
  if (invitation.role === "admin" && actor.role !== "owner") {
    throw new HttpsError("permission-denied", "Only the company owner can revoke an admin invitation.");
  }
}
