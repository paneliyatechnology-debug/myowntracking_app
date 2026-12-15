import { HttpsError } from "firebase-functions/v2/https";

type Data = Record<string, unknown> | undefined;
const allowedStatuses = new Set(["scheduled", "pending", "confirmed", "on_the_way", "reached_location"]);

/** Validate trusted snapshots, not values asserted by the client. */
export function requireEligibleMeetingCheckIn(
  uid: string, companyId: string, company: Data, member: Data, employee: Data, meeting: Data,
): void {
  if (!uid || !companyId || !company || !member || !employee || !meeting) {
    throw new HttpsError("permission-denied", "Company access or meeting is unavailable.");
  }
  const companyStatus = String(company.status || "").toLowerCase();
  const inactive = new Set(["inactive", "suspended", "deactivated", "disabled"]);
  if (company.isActive === false || ["suspended", "inactive", "deactivated"].includes(companyStatus) ||
      member.isActive === false || employee.isActive === false ||
      inactive.has(String(member.status || "").toLowerCase()) ||
      inactive.has(String(employee.status || "").toLowerCase())) {
    throw new HttpsError("permission-denied", "Company access is inactive.");
  }
  if (String(meeting.companyId || meeting.organizationId || "") !== companyId ||
      (meeting.companyId && meeting.organizationId && meeting.companyId !== meeting.organizationId)) {
    throw new HttpsError("permission-denied", "Meeting does not belong to this company.");
  }
  const assigned = String(meeting.assignedToUserId || meeting.userId || "");
  if (assigned !== uid) throw new HttpsError("permission-denied", "Meeting is not assigned to this account.");
  if (!allowedStatuses.has(String(meeting.status || ""))) {
    throw new HttpsError("failed-precondition", "Meeting is not eligible for check-in.");
  }
}
