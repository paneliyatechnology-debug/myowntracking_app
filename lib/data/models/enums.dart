enum EntryType {
  meeting('Meeting', 'meeting'),
  shopVisit('Shop Visit', 'shop_visit'),
  officeVisit('Office Visit', 'office_visit'),
  clientVisit('Client Visit', 'client_visit'),
  phoneCall('Phone Call', 'phone_call'),
  followup('Follow-up', 'followup'),
  other('Other', 'other');

  const EntryType(this.label, this.key);
  final String label;
  final String key;

  bool get isVisit =>
      this == EntryType.shopVisit ||
      this == EntryType.officeVisit ||
      this == EntryType.clientVisit;

  bool get isMeetingLike =>
      this == EntryType.meeting ||
      this == EntryType.phoneCall ||
      this == EntryType.other;

  static EntryType fromKey(String? key) {
    return EntryType.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => EntryType.meeting,
    );
  }
}

enum MeetingPriority {
  low('Low', 'low'),
  medium('Medium', 'medium'),
  high('High', 'high'),
  urgent('Urgent', 'urgent');

  const MeetingPriority(this.label, this.key);
  final String label;
  final String key;

  static MeetingPriority fromKey(String? key) {
    return MeetingPriority.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => MeetingPriority.medium,
    );
  }
}

enum MeetingStatus {
  scheduled('Scheduled', 'scheduled'),
  pending('Pending', 'pending'),
  confirmed('Confirmed', 'confirmed'),
  onTheWay('On The Way', 'on_the_way'),
  reachedLocation('Reached', 'reached_location'),
  meetingStarted('In Progress', 'meeting_started'),
  completed('Completed', 'completed'),
  notAvailable('Not Available', 'not_available'),
  cancelled('Cancelled', 'cancelled'),
  rescheduled('Rescheduled', 'rescheduled'),
  followupRequired('Follow-up Required', 'followup_required');

  const MeetingStatus(this.label, this.key);
  final String label;
  final String key;

  bool get isCompleted => this == MeetingStatus.completed;
  bool get isCancelled => this == MeetingStatus.cancelled;
  bool get isMissed => this == MeetingStatus.notAvailable;
  bool get isClosed =>
      this == MeetingStatus.completed || this == MeetingStatus.cancelled;

  static List<MeetingStatus> get initialOptions => [
    MeetingStatus.scheduled,
    MeetingStatus.pending,
    MeetingStatus.confirmed,
  ];

  static MeetingStatus fromKey(String? key) {
    return MeetingStatus.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => MeetingStatus.scheduled,
    );
  }
}

enum VisitStatus {
  scheduled('Scheduled', 'scheduled'),
  checkedIn('Checked In', 'checked_in'),
  completed('Completed', 'completed'),
  cancelled('Cancelled', 'cancelled');

  const VisitStatus(this.label, this.key);
  final String label;
  final String key;

  static VisitStatus fromKey(String? key) {
    return VisitStatus.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => VisitStatus.checkedIn,
    );
  }
}

enum VisitVerificationStatus {
  unverified('Pending Review', 'unverified'),
  pendingReview('Pending Review', 'pending_review'),
  pendingUpload('Pending Upload', 'pending_upload'),
  verified('Verified', 'verified'),
  approved('Approved', 'approved'),
  rejected('Rejected', 'rejected'),
  poorAccuracy('Location Accuracy Low', 'poor_accuracy'),
  locationPermissionDenied(
    'Location Permission Denied',
    'location_permission_denied',
  ),
  selfieMissing('Selfie Missing', 'selfie_missing'),
  failed('Failed', 'failed');

  const VisitVerificationStatus(this.label, this.key);
  final String label;
  final String key;

  static VisitVerificationStatus fromKey(String? key) {
    if (key == 'location_accuracy_low') {
      return VisitVerificationStatus.poorAccuracy;
    }
    return VisitVerificationStatus.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => VisitVerificationStatus.pendingReview,
    );
  }
}

enum InvitationStatus {
  notSent('Not Sent', 'not_sent'),
  sending('Sending', 'sending'),
  sent('Sent', 'sent'),
  delivered('Delivered', 'delivered'),
  accepted('Accepted', 'accepted'),
  declined('Declined', 'declined'),
  failed('Failed', 'failed');

  const InvitationStatus(this.label, this.key);
  final String label;
  final String key;

  static InvitationStatus fromKey(String? key) {
    return InvitationStatus.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => InvitationStatus.notSent,
    );
  }
}

enum ReminderOffsetOption {
  atTime('At scheduled time', 'at_time', Duration.zero),
  min5('5 minutes before', '5_min', Duration(minutes: 5)),
  min15('15 minutes before', '15_min', Duration(minutes: 15)),
  min30('30 minutes before', '30_min', Duration(minutes: 30)),
  hour1('1 hour before', '1_hour', Duration(hours: 1)),
  day1('1 day before', '1_day', Duration(days: 1)),
  custom('Custom date & time', 'custom', Duration.zero);

  const ReminderOffsetOption(this.label, this.key, this.offset);
  final String label;
  final String key;
  final Duration offset;

  static ReminderOffsetOption fromKey(String? key) {
    return ReminderOffsetOption.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => ReminderOffsetOption.custom,
    );
  }
}

enum RepeatFrequency {
  never('Never', 'never'),
  daily('Daily', 'daily'),
  weekly('Weekly', 'weekly'),
  monthly('Monthly', 'monthly'),
  custom('Custom', 'custom');

  const RepeatFrequency(this.label, this.key);
  final String label;
  final String key;

  static RepeatFrequency fromKey(String? key) {
    return RepeatFrequency.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => RepeatFrequency.never,
    );
  }
}

enum NotificationChannelType {
  push('Push Notification', 'push'),
  inApp('In-app Notification', 'in_app');

  const NotificationChannelType(this.label, this.key);
  final String label;
  final String key;

  static NotificationChannelType fromKey(String? key) {
    return NotificationChannelType.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => NotificationChannelType.push,
    );
  }
}

enum FollowupStatus {
  pending('Pending', 'pending'),
  scheduled('Scheduled', 'scheduled'),
  inProgress('In Progress', 'in_progress'),
  overdue('Overdue', 'overdue'),
  completed('Completed', 'completed'),
  cancelled('Cancelled', 'cancelled'),
  rescheduled('Rescheduled', 'rescheduled');

  const FollowupStatus(this.label, this.key);
  final String label;
  final String key;

  bool get isActive =>
      this == FollowupStatus.pending ||
      this == FollowupStatus.scheduled ||
      this == FollowupStatus.inProgress ||
      this == FollowupStatus.overdue ||
      this == FollowupStatus.rescheduled;

  bool get isClosed =>
      this == FollowupStatus.completed || this == FollowupStatus.cancelled;

  static FollowupStatus fromKey(String? key) {
    final normalized = (key ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'in_progress':
      case 'inprogress':
        return FollowupStatus.inProgress;
      case 'overdue':
        return FollowupStatus.overdue;
      case 'completed':
        return FollowupStatus.completed;
      case 'cancelled':
      case 'canceled':
        return FollowupStatus.cancelled;
      case 'rescheduled':
        return FollowupStatus.rescheduled;
      case 'pending':
        return FollowupStatus.pending;
      case 'scheduled':
        return FollowupStatus.scheduled;
      default:
        return FollowupStatus.values.firstWhere(
          (e) => e.key == normalized || e.name.toLowerCase() == normalized,
          orElse: () => FollowupStatus.scheduled,
        );
    }
  }
}

enum UserRole {
  superAdmin('Super Admin', 'super_admin', 4),
  admin('Admin', 'admin', 3),
  manager('Manager', 'manager', 2),
  employee('Employee', 'employee', 1);

  const UserRole(this.label, this.key, this.level);
  final String label;
  final String key;
  final int level;

  bool get isAdminOrAbove =>
      this == UserRole.superAdmin || this == UserRole.admin;
  bool get isManagerOrAbove => level >= UserRole.manager.level;

  OrgRole toOrgRole() {
    switch (this) {
      case UserRole.superAdmin:
        return OrgRole.owner;
      case UserRole.admin:
        return OrgRole.admin;
      case UserRole.manager:
      case UserRole.employee:
        return OrgRole.member;
    }
  }

  static UserRole fromKey(String? key) {
    switch ((key ?? '').toLowerCase()) {
      case 'super_admin':
      case 'superadmin':
      case 'owner':
        return UserRole.superAdmin;
      case 'admin':
        return UserRole.admin;
      case 'manager':
      case 'team_leader':
        return UserRole.manager;
      case 'employee':
      case 'member':
      case 'sales_executive':
        return UserRole.employee;
      default:
        return UserRole.employee;
    }
  }
}

enum OrgRole {
  owner('Owner', 'owner'),
  admin('Admin', 'admin'),
  member('Member', 'member');

  const OrgRole(this.label, this.key);
  final String label;
  final String key;

  UserRole toUserRole() {
    switch (this) {
      case OrgRole.owner:
        return UserRole.superAdmin;
      case OrgRole.admin:
        return UserRole.admin;
      case OrgRole.member:
        return UserRole.employee;
    }
  }

  static OrgRole fromKey(String? key) {
    return OrgRole.values.firstWhere(
      (e) => e.key == key || e.name == key,
      orElse: () => OrgRole.member,
    );
  }
}

enum AppNotificationType {
  employeeInvitation('Employee Invitation', 'employee_invitation'),
  newMeetingCreated('New Meeting Created', 'new_meeting_created'),
  newMeetingAssigned('Visit / Meeting Assigned', 'new_meeting_assigned'),
  meetingReminder('Meeting Reminder', 'meeting_reminder'),
  visitReminder('Visit Reminder', 'visit_reminder'),
  followupReminder('Follow-up Reminder', 'followup_reminder'),
  overdueReminder('Overdue Reminder', 'overdue_reminder'),
  upcomingMeeting('Upcoming Meeting', 'upcoming_meeting'),
  rescheduledMeeting('Rescheduled', 'rescheduled_meeting'),
  cancelledMeeting('Cancelled', 'cancelled_meeting'),
  employeeCheckIn('Employee Checked In', 'employee_checkin'),
  employeeCheckOut('Employee Checked Out', 'employee_checkout'),
  visitSelfieUploaded('Visit Selfie Uploaded', 'visit_selfie_uploaded'),
  visitLocationCaptured('Visit Location Captured', 'visit_location_captured'),
  visitCompleted('Visit Completed', 'visit_completed'),
  visitApproved('Visit Approved', 'visit_approved'),
  visitRejected('Visit Rejected', 'visit_rejected'),
  teamActivity('Team Activity', 'team_activity'),
  adminAnnouncement('Announcement', 'admin_announcement'),
  systemNotification('System Notification', 'system_notification');

  const AppNotificationType(this.label, this.key);
  final String label;
  final String key;

  static AppNotificationType fromKey(String? key) {
    final norm = (key ?? '').trim().toLowerCase();
    switch (norm) {
      case 'followup_created':
      case 'next_followup_created':
      case 'followup_updated':
      case 'followup_rescheduled':
      case 'followup_completed':
      case 'followup_cancelled':
      case 'followup_notes_added':
      case 'followup_outcome_recorded':
      case 'followup_unsuccessful':
      case 'followup_status_changed':
        return AppNotificationType.followupReminder;
      case 'overdue_alert':
      case 'overdue_reminder':
        return AppNotificationType.overdueReminder;
      case 'meeting_created':
      case 'new_meeting_created':
        return AppNotificationType.newMeetingCreated;
      case 'meeting_assigned':
      case 'visit_assigned':
      case 'new_meeting_assigned':
        return AppNotificationType.newMeetingAssigned;
      case 'meeting_rescheduled':
      case 'visit_rescheduled':
      case 'rescheduled_meeting':
        return AppNotificationType.rescheduledMeeting;
      case 'meeting_cancelled':
      case 'visit_cancelled':
      case 'cancelled_meeting':
        return AppNotificationType.cancelledMeeting;
      case 'visit_checked_in':
      case 'employee_checkin':
        return AppNotificationType.employeeCheckIn;
      case 'visit_checked_out':
      case 'employee_checkout':
        return AppNotificationType.employeeCheckOut;
      case 'visit_created':
      case 'visit_accepted':
      case 'visit_started':
      case 'visit_updated':
      case 'visit_notes_added':
      case 'visit_status_changed':
      case 'visit_reminder':
        return AppNotificationType.visitReminder;
      case 'meeting_completed':
      case 'meeting_started':
      case 'meeting_updated':
      case 'meeting_notes_added':
      case 'meeting_status_changed':
      case 'client_created':
      case 'client_updated':
      case 'attachment_added':
      case 'calendar_invitation_sent':
      case 'team_activity':
        return AppNotificationType.teamActivity;
      case 'system':
      case 'system_notification':
        return AppNotificationType.systemNotification;
      default:
        return AppNotificationType.values.firstWhere(
          (e) => e.key == norm || e.name.toLowerCase() == norm,
          orElse: () => AppNotificationType.meetingReminder,
        );
    }
  }
}
