export type EntityType = "visit" | "meeting" | "followup" | "client" | "system";

export type StaffActivityEventType =
  // Visit activities
  | "visit_created"
  | "visit_accepted"
  | "visit_started"
  | "visit_checked_in"
  | "visit_selfie_uploaded"
  | "visit_location_captured"
  | "visit_completed"
  | "visit_checked_out"
  | "visit_updated"
  | "visit_rescheduled"
  | "visit_cancelled"
  | "visit_notes_added"
  | "visit_status_changed"
  | "visit_reminder"
  // Meeting activities
  | "meeting_created"
  | "meeting_assigned"
  | "meeting_accepted"
  | "meeting_started"
  | "meeting_completed"
  | "meeting_updated"
  | "meeting_rescheduled"
  | "meeting_cancelled"
  | "meeting_notes_added"
  | "meeting_status_changed"
  | "meeting_reminder"
  // Follow-up activities
  | "followup_created"
  | "followup_completed"
  | "followup_updated"
  | "followup_rescheduled"
  | "followup_status_changed"
  | "followup_notes_added"
  | "followup_outcome_recorded"
  | "followup_unsuccessful"
  | "next_followup_created"
  | "followup_reminder"
  // Other staff activities
  | "client_created"
  | "client_updated"
  | "attachment_added"
  | "calendar_invitation_sent"
  // System / Admin / Review
  | "visit_approved"
  | "visit_rejected"
  | "admin_announcement"
  | "system_notification";

export interface StaffActivityInput {
  eventId: string;
  eventType: StaffActivityEventType;
  activityType: string;
  companyId: string;
  staffId: string;
  staffName?: string;
  entityType: EntityType;
  entityId: string;
  visitId?: string;
  meetingId?: string;
  followUpId?: string;
  clientId?: string;
  clientName?: string;
  businessName?: string;
  note?: string;
  status?: string;
  eventTeamId?: string;
  eventManagerId?: string;
  navigationRoute?: string;
  createdAt?: string;
  extraData?: Record<string, string>;
}

export type RecipientResolutionReason =
  | "assigned_head"
  | "company_admin_fallback"
  | "unresolved";

export interface RecipientResolutionResult {
  recipientId: string | null;
  resolutionReason: RecipientResolutionReason;
  checkedCandidates: string[];
  failureReason?: string;
}

export type DeliveryStatus =
  | "pending"
  | "sent"
  | "partial"
  | "no_tokens"
  | "failed"
  | "blocked_cross_company"
  | "duplicate_skipped"
  | "unresolved_recipient"
  | "self_actor_skipped";

export interface NotificationRecord {
  id: string;
  eventId: string;
  companyId: string;
  organizationId: string;
  recipientId: string | null;
  userId: string;
  actorStaffId: string;
  actorStaffName: string;
  eventType: StaffActivityEventType | string;
  activityType: string;
  title: string;
  body: string;
  entityType: EntityType;
  entityId: string;
  visitId: string | null;
  meetingId: string | null;
  followUpId: string | null;
  followupId: string | null;
  clientId: string | null;
  navigationRoute: string;
  isRead: boolean;
  createdAt: string;
  updatedAt: string;
  scheduledAt: string;
  deliveryStatus: DeliveryStatus;
  fcmDeliveryStatus: DeliveryStatus;
  fcmMessageIds: string[];
  resolutionReason: RecipientResolutionReason;
  retryable: boolean;
  retryCount: number;
  failureReason?: string;
}

export interface SendStaffActivityResult {
  eventId: string;
  recipientId: string | null;
  resolutionReason: RecipientResolutionReason;
  deliveryStatus: DeliveryStatus;
  messageIds: string[];
  invalidTokensRemoved: number;
  duplicateSkipped: boolean;
  retryableQueued: boolean;
}
