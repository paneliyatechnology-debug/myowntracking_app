import 'dart:typed_data';
import '../models/activity_log.dart';
import '../models/app_notification.dart';
import '../models/app_settings.dart';
import '../models/calendar_invitation.dart';
import '../models/client.dart';
import '../models/company.dart';
import '../models/enums.dart';
import '../models/followup.dart';
import '../models/meeting.dart';
import '../models/organization.dart';
import '../models/user_profile.dart';
import '../models/visit.dart';

abstract class SmartMeetRepository {
  Stream<UserProfile?> watchUserProfile(String userId);
  Stream<Company?> watchCompany(String companyId);
  Stream<List<EmployeeRecord>> watchEmployees(
    String companyId, {
    UserProfile? actor,
  });
  Stream<List<TeamRecord>> watchTeams(String companyId);
  Stream<List<EmployeeInvitation>> watchEmployeeInvitations(String companyId);

  Stream<Organization?> watchOrganization(String organizationId);
  Stream<List<TeamMember>> watchTeamMembers(String organizationId);

  Stream<List<Client>> watchClients(
    String userId, {
    String? companyId,
    UserProfile? actor,
  });
  Stream<List<Meeting>> watchMeetings(
    String userId, {
    String? companyId,
    UserProfile? actor,
  });
  Stream<List<Visit>> watchVisits(
    String userId, {
    String? companyId,
    UserProfile? actor,
  });
  Stream<List<Followup>> watchFollowups(
    String userId, {
    String? companyId,
    UserProfile? actor,
  });
  Stream<List<AppNotification>> watchNotifications(String userId,
      {String? companyId});
  Stream<List<CalendarInvitation>> watchCalendarInvitations(String userId);
  Stream<List<EmailLog>> watchEmailLogs(String userId);
  Stream<List<ActivityLog>> watchActivityLogs(
    String userId, {
    String? companyId,
    String? meetingId,
  });
  Stream<AppSettings> watchSettings(String userId);

  Future<Company> saveCompany(Company company);
  Future<EmployeeRecord> saveEmployee(EmployeeRecord employee);
  Future<EmployeeProvisionResult> createEmployeeAccount({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String password = '',
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  });
  Future<TeamRecord> saveTeam(TeamRecord team);
  Future<void> deleteTeam(String companyId, String teamId);

  Future<EmployeeInvitation> createEmployeeInvitation({
    required Company company,
    required UserProfile actor,
    required String email,
    required String name,
    String phone = '',
    String designation = 'Sales Executive',
    required UserRole role,
    String teamId = '',
    String managerId = '',
  });

  Future<UserProfile> acceptEmployeeInvitation({
    required UserProfile user,
    required String inviteToken,
  });

  Future<void> saveTeamMember(TeamMember member);
  Future<List<Meeting>> fetchMeetingsPage(
    String userId, {
    String? companyId,
    int limit = 15,
    DateTime? startAfterMeetingDate,
  });

  Future<List<Client>> getClients(String userId, {String? companyId});
  Future<Client> saveClient(Client client);
  Future<void> deleteClient(String userId, String clientId,
      {String? companyId});
  Future<void> mergeClients({
    required String userId,
    String? companyId,
    required Client primaryClient,
    required Client duplicateClient,
  });

  Future<List<Meeting>> getMeetings(String userId, {String? companyId});
  Future<Meeting> saveMeeting(Meeting meeting);
  Future<void> deleteMeeting(String userId, String meetingId,
      {String? companyId});

  Future<List<Visit>> getVisits(String userId, {String? companyId});
  Future<Visit> saveVisit(Visit visit);
  Future<Visit> reviewVisit({
    required Visit visit,
    required UserProfile reviewer,
    required VisitVerificationStatus status,
    String note = '',
  });

  Future<List<Followup>> getFollowups(String userId, {String? companyId});
  Future<Followup> saveFollowup(Followup followup);
  Future<void> deleteFollowup(String userId, String followupId,
      {String? companyId});

  Future<AppNotification> saveNotification(AppNotification notification);
  Future<void> markNotificationRead(
    String userId,
    String notificationId, {
    String? companyId,
  });
  Future<void> markAllNotificationsRead(String userId, {String? companyId});
  Future<void> deleteNotification(
    String userId,
    String notificationId, {
    String? companyId,
  });
  Future<void> refreshNotifications() async {}
  Future<int> sendAdminAnnouncement({
    required UserProfile actor,
    required String title,
    required String body,
    List<String>? targetUserIds,
  });

  Future<CalendarInvitation> saveCalendarInvitation(
      CalendarInvitation invitation);
  Future<EmailLog> saveEmailLog(EmailLog log);

  Future<void> addActivityLog(ActivityLog log);

  Future<AppSettings> getSettings(String userId);
  Future<void> saveSettings(AppSettings settings);

  Future<String?> uploadAttachmentBytes({
    required String userId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
  });

  /// Uploads visit selfie securely to private Firebase Storage path
  /// and returns the Storage path (never a public URL).
  Future<String> uploadVisitSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  });

  /// Uploads visit check-out selfie securely to private Firebase Storage path.
  Future<String> uploadVisitCheckOutSelfie({
    required String userId,
    String companyId = '',
    required String visitId,
    required Uint8List bytes,
    void Function(double progress)? onProgress,
  });

  /// Reads private visit selfie bytes via authenticated Storage access.
  Future<Uint8List?> loadPrivateStorageBytes(String storagePath);

  Future<void> restoreBackup({
    required String userId,
    String? companyId,
    required List<Client> clients,
    required List<Meeting> meetings,
    required List<Followup> followups,
  });
}
