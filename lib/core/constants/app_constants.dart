class AppConstants {
  AppConstants._();

  static const String appName = 'SmartMeet';
  static const String appTagline = 'Client Meetings, Visits & Follow-ups';
  static const String appVersion = '1.1.0';
  static const String firebaseWebVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
  );

  // Firestore Collection Names
  static const String colUsers = 'users';
  static const String colCompanies = 'companies';
  static const String colOrganizations = 'organizations';
  static const String colEmployees = 'employees';
  static const String colTeams = 'teams';
  static const String colInvitations = 'invitations';
  static const String colClients = 'clients';
  static const String colMeetings = 'meetings';
  static const String colVisits = 'visits';
  static const String colFollowups = 'followups';
  static const String colReminders = 'reminders';
  static const String colNotifications = 'notifications';
  static const String colCalendarInvitations = 'calendar_invitations';
  static const String colEmailLogs = 'email_logs';
  static const String colAttachments = 'attachments';
  static const String colActivityLogs = 'activity_logs';
  static const String colSettings = 'settings';

  // Local Storage Keys
  static const String prefUser = 'smartmeet_user_v1';
  static const String prefCompanies = 'smartmeet_companies_v1';
  static const String prefEmployees = 'smartmeet_employees_v1';
  static const String prefTeams = 'smartmeet_teams_v1';
  static const String prefCompanyInvitations = 'smartmeet_company_invites_v1';
  static const String prefOrganizations = 'smartmeet_organizations_v1';
  static const String prefTeamMembers = 'smartmeet_team_v1';
  static const String prefDeviceId = 'smartmeet_device_id_v1';
  static const String prefClients = 'smartmeet_clients_v1';
  static const String prefMeetings = 'smartmeet_meetings_v1';
  static const String prefVisits = 'smartmeet_visits_v1';
  static const String prefFollowups = 'smartmeet_followups_v1';
  static const String prefNotifications = 'smartmeet_notifications_v1';
  static const String prefInvitations = 'smartmeet_invitations_v1';
  static const String prefEmailLogs = 'smartmeet_email_logs_v1';
  static const String prefActivityLogs = 'smartmeet_logs_v1';
  static const String prefSettings = 'smartmeet_settings_v1';
  static const String prefSeeded = 'smartmeet_seeded_v1';
  static const String prefAuthMode = 'smartmeet_auth_mode_v1'; // rest | demo | firebase
  static const String prefAccessToken = 'smartmeet_access_token_v1';
  static const String prefRefreshToken = 'smartmeet_refresh_token_v1';
  static const String prefApiBaseUrl = 'smartmeet_api_base_url_v1';

  // Android Notification Channels
  static const String androidChannelId = 'smartmeet_reminders';
  static const String androidChannelName = 'SmartMeet Reminders';
  static const String androidChannelDesc =
      'Scheduled reminders for client meetings, visits, and follow-ups';

  static const String androidChannelMeetingsId = 'smartmeet_meetings';
  static const String androidChannelMeetingsName = 'Meetings & Assignments';
  static const String androidChannelMeetingsDesc =
      'Meeting creation, assignment, reschedule, and cancellation alerts';

  static const String androidChannelVisitsId = 'smartmeet_visits';
  static const String androidChannelVisitsName = 'Client Visits';
  static const String androidChannelVisitsDesc =
      'Upcoming client visits and visit verification alerts';

  static const String androidChannelFollowupsId = 'smartmeet_followups';
  static const String androidChannelFollowupsName = 'Follow-up Alerts';
  static const String androidChannelFollowupsDesc =
      'High-priority due and overdue follow-up notifications';

  static const String androidChannelSystemId = 'smartmeet_system';
  static const String androidChannelSystemName = 'Team & System Activity';
  static const String androidChannelSystemDesc =
      'Team collaboration and system updates';

  // Pagination & Defaults
  static const int historyPageSize = 15;
  static const double defaultAcceptableGpsAccuracyMeters = 50.0;

  // Common Timezones
  static const List<String> commonTimezones = [
    'Asia/Kolkata',
    'UTC',
    'America/New_York',
    'America/Chicago',
    'America/Denver',
    'America/Los_Angeles',
    'Europe/London',
    'Europe/Berlin',
    'Asia/Dubai',
    'Asia/Singapore',
    'Asia/Tokyo',
    'Australia/Sydney',
  ];
}
