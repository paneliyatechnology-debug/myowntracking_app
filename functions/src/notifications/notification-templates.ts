import { StaffActivityInput } from "./notification.types";

export interface RenderedNotificationTemplate {
  title: string;
  body: string;
  channelId: string;
  navigationRoute: string;
}

function subjectLabel(input: StaffActivityInput): string {
  const biz = (input.businessName || "").trim();
  const client = (input.clientName || "").trim();
  if (biz && client && biz.toLowerCase() !== client.toLowerCase()) {
    return `${biz} (${client})`;
  }
  return biz || client || "a client";
}

function actorLabel(input: StaffActivityInput): string {
  const name = (input.staffName || "").trim();
  return name || "Staff";
}

export function resolveNavigationRoute(input: StaffActivityInput): string {
  if (input.navigationRoute && input.navigationRoute.trim().length > 0) {
    return input.navigationRoute.trim();
  }
  switch (input.eventType) {
    case "visit_selfie_uploaded":
      return input.visitId ? `/visits/${input.visitId}?section=selfie` : "/visits";
    case "visit_checked_in":
    case "visit_location_captured":
      return input.visitId
        ? `/visits/${input.visitId}?section=location`
        : "/visits";
    case "visit_created":
    case "visit_accepted":
    case "visit_started":
    case "visit_completed":
    case "visit_checked_out":
    case "visit_updated":
    case "visit_rescheduled":
    case "visit_cancelled":
    case "visit_notes_added":
    case "visit_status_changed":
    case "visit_approved":
    case "visit_rejected":
      return input.visitId
        ? `/visits/${input.visitId}`
        : input.meetingId
        ? `/meetings/${input.meetingId}`
        : "/visits";
    case "visit_reminder":
      return input.visitId
        ? `/visits/${input.visitId}`
        : input.meetingId
        ? `/meetings/${input.meetingId}`
        : "/visits";
    case "meeting_created":
    case "meeting_assigned":
    case "meeting_accepted":
    case "meeting_started":
    case "meeting_completed":
    case "meeting_updated":
    case "meeting_rescheduled":
    case "meeting_cancelled":
    case "meeting_notes_added":
    case "meeting_status_changed":
    case "meeting_reminder":
    case "attachment_added":
    case "calendar_invitation_sent":
      return input.meetingId ? `/meetings/${input.meetingId}` : "/";
    case "followup_created":
    case "followup_completed":
    case "followup_updated":
    case "followup_rescheduled":
    case "followup_status_changed":
    case "followup_notes_added":
    case "followup_outcome_recorded":
    case "followup_unsuccessful":
    case "next_followup_created":
    case "followup_reminder":
      return input.followUpId
        ? `/followups?followupId=${input.followUpId}`
        : "/followups";
    case "client_created":
    case "client_updated":
      return input.clientId ? `/clients/${input.clientId}` : "/clients";
    default:
      return "/notifications";
  }
}

export function resolveChannelId(eventType: string): string {
  const key = (eventType || "").toLowerCase();
  if (key.startsWith("visit_") || key === "employee_checkin" || key === "employee_checkout") {
    return "smartmeet_visits";
  }
  if (
    key.startsWith("meeting_") ||
    key === "new_meeting_created" ||
    key === "new_meeting_assigned" ||
    key === "rescheduled_meeting" ||
    key === "cancelled_meeting" ||
    key === "upcoming_meeting" ||
    key === "attachment_added" ||
    key === "calendar_invitation_sent"
  ) {
    return "smartmeet_meetings";
  }
  if (key.startsWith("followup_") || key === "next_followup_created" || key === "overdue_reminder") {
    return "smartmeet_followups";
  }
  if (key.startsWith("client_") || key === "admin_announcement" || key === "system_notification" || key === "team_activity") {
    return "smartmeet_system";
  }
  return "smartmeet_reminders";
}

export function buildNotificationTemplate(
  input: StaffActivityInput
): RenderedNotificationTemplate {
  const staff = actorLabel(input);
  const target = subjectLabel(input);
  const noteSuffix = input.note && input.note.trim().length > 0
    ? ` (${input.note.trim().slice(0, 100)})`
    : "";
  const channelId = resolveChannelId(input.eventType);
  const navigationRoute = resolveNavigationRoute(input);

  switch (input.eventType) {
    case "visit_created":
      return {
        title: "New Visit Activity",
        body: `${staff} created a client visit for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_accepted":
      return {
        title: "Visit Accepted",
        body: `${staff} accepted the assigned visit for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_started":
      return {
        title: "Visit Started",
        body: `${staff} started the client visit for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_checked_in":
      return {
        title: "Staff Check-in",
        body: `${staff} checked in at ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_selfie_uploaded":
      return {
        title: "Visit Selfie Uploaded",
        body: `${staff} uploaded a visit selfie with location verification for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_location_captured":
      return {
        title: "Visit Location Captured",
        body: `${staff} captured GPS coordinates for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "visit_completed":
      return {
        title: "New Visit Activity",
        body: `${staff} completed a client visit for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_checked_out":
      return {
        title: "Staff Check-out",
        body: `${staff} checked out from ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "visit_updated":
      return {
        title: "Visit Updated",
        body: `${staff} updated visit details for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_rescheduled":
      return {
        title: "Visit Rescheduled",
        body: `${staff} rescheduled the visit for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "visit_cancelled":
      return {
        title: "Visit Cancelled",
        body: `${staff} cancelled the visit for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "visit_notes_added":
      return {
        title: "Visit Notes Added",
        body: `${staff} added visit notes for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "visit_status_changed":
      return {
        title: "Visit Status Updated",
        body: `${staff} changed visit status to ${input.status || "updated"} for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_reminder":
      return {
        title: "Client Visit Reminder",
        body: `Upcoming visit with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_created":
      return {
        title: "New Meeting Created",
        body: `${staff} created a meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_assigned":
      return {
        title: "Meeting Assigned",
        body: `You have a meeting with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_accepted":
      return {
        title: "Meeting Accepted",
        body: `${staff} accepted the meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_started":
      return {
        title: "Meeting Started",
        body: `${staff} started the meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_completed":
      return {
        title: "Meeting Completed",
        body: `${staff} completed the meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_updated":
      return {
        title: "Meeting Updated",
        body: `${staff} updated the meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_rescheduled":
      return {
        title: "Meeting Rescheduled",
        body: `${staff} rescheduled the meeting with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_cancelled":
      return {
        title: "Meeting Cancelled",
        body: `${staff} cancelled the meeting with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_notes_added":
      return {
        title: "Meeting Notes Added",
        body: `${staff} added notes to the meeting with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_status_changed":
      return {
        title: "Meeting Status Changed",
        body: `${staff} updated meeting status to ${input.status || "updated"} for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "meeting_reminder":
      return {
        title: "Upcoming Meeting Reminder",
        body: `Meeting with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_created":
      return {
        title: "Follow-up Created",
        body: `${staff} created a follow-up with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "next_followup_created":
      return {
        title: "Next Follow-up Scheduled",
        body: `${staff} scheduled a next follow-up with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_completed":
      return {
        title: "Follow-up Completed",
        body: `${staff} completed a follow-up with ${target}.`,
        channelId,
        navigationRoute,
      };
    case "followup_updated":
      return {
        title: "Follow-up Updated",
        body: `${staff} updated follow-up details for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "followup_rescheduled":
      return {
        title: "Follow-up Rescheduled",
        body: `${staff} rescheduled the follow-up with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_status_changed":
      return {
        title: "Follow-up Status Changed",
        body: `${staff} changed follow-up status to ${input.status || "updated"} for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "followup_notes_added":
      return {
        title: "Follow-up Notes Added",
        body: `${staff} added interaction notes for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_outcome_recorded":
      return {
        title: "Follow-up Outcome Recorded",
        body: `${staff} recorded a follow-up outcome for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_unsuccessful":
      return {
        title: "Follow-up Marked Unsuccessful",
        body: `${staff} marked the follow-up with ${target} as unsuccessful${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "followup_reminder":
      return {
        title: "Follow-up Reminder",
        body: `Follow-up scheduled with ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "client_created":
      return {
        title: "New Client Added",
        body: `${staff} added client ${target}.`,
        channelId,
        navigationRoute,
      };
    case "client_updated":
      return {
        title: "Client Details Updated",
        body: `${staff} updated client details for ${target}.`,
        channelId,
        navigationRoute,
      };
    case "attachment_added":
      return {
        title: "Meeting Attachment Added",
        body: `${staff} added an attachment for ${target}${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    case "calendar_invitation_sent":
      return {
        title: "Calendar Invitation Sent",
        body: `${staff} sent a calendar invitation to ${target}.`,
        channelId,
        navigationRoute,
      };
    case "visit_approved":
      return {
        title: "Visit Approved",
        body: `Your visit for ${target} was approved.`,
        channelId,
        navigationRoute,
      };
    case "visit_rejected":
      return {
        title: "Visit Rejected",
        body: `Your visit for ${target} was rejected${noteSuffix}.`,
        channelId,
        navigationRoute,
      };
    default:
      return {
        title: "Staff Activity Update",
        body: `${staff} recorded activity for ${target}.`,
        channelId,
        navigationRoute,
      };
  }
}
