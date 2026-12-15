import '../../data/models/client.dart';
import '../../data/models/company.dart';
import '../../data/models/enums.dart';
import '../../data/models/followup.dart';
import '../../data/models/meeting.dart';
import '../../data/models/user_profile.dart';
import '../../data/models/visit.dart';

/// Centralized RBAC + company/team scope verification service.
/// Security rules on Firestore and Firebase Functions mirror every check here;
/// UI uses this strictly for presentation and pre-flight validation.
class PermissionService {
  const PermissionService();

  bool isActive(UserProfile? user) => user != null && user.isActive;

  bool canAccessAdminDashboard(UserProfile? user) =>
      isActive(user) && user!.role.isManagerOrAbove;

  bool canManageEmployees(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  bool canManageTeams(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  bool canManageCompanySettings(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  bool canTransferOwnership(UserProfile? user) =>
      isActive(user) && user!.role == UserRole.superAdmin;

  bool canViewAuditLogs(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  bool canSendAnnouncements(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  bool canApproveVisits(UserProfile? user) =>
      isActive(user) && user!.role.isManagerOrAbove;

  bool canAssignClientsAndFollowups(UserProfile? user) =>
      isActive(user) && user!.role.isManagerOrAbove;

  bool canViewAllCompanyData(UserProfile? user) =>
      isActive(user) && user!.role.isAdminOrAbove;

  /// Admins may invite/assign Manager or Employee only — never Super Admin or Admin escalation.
  /// Super Admin may assign Admin, Manager, or Employee.
  /// Managers and Employees cannot assign roles.
  bool canAssignRole(UserProfile? actor, UserRole targetRole) {
    if (!isActive(actor)) return false;
    switch (actor!.role) {
      case UserRole.superAdmin:
        return targetRole != UserRole.superAdmin;
      case UserRole.admin:
        return targetRole == UserRole.manager || targetRole == UserRole.employee;
      case UserRole.manager:
      case UserRole.employee:
        return false;
    }
  }

  bool canEditEmployee(UserProfile? actor, EmployeeRecord target) {
    if (!isActive(actor)) return false;
    if (actor!.effectiveCompanyId != target.companyId) return false;
    if (target.userId == actor.userId) return false;
    if (actor.role == UserRole.superAdmin) return true;
    if (actor.role == UserRole.admin) {
      return target.role != UserRole.superAdmin;
    }
    return false;
  }

  bool canViewEmployee(
    UserProfile? actor,
    EmployeeRecord target, {
    Set<String> managedTeamMemberIds = const {},
  }) {
    if (!isActive(actor)) return false;
    if (actor!.effectiveCompanyId != target.companyId) return false;
    if (target.userId == actor.userId) return true;
    if (actor.role.isAdminOrAbove) return true;
    if (actor.role == UserRole.manager) {
      return target.managerId == actor.userId ||
          (actor.teamId.isNotEmpty && target.teamId == actor.teamId) ||
          managedTeamMemberIds.contains(target.userId);
    }
    return false;
  }

  bool canViewVisit(
    UserProfile? actor,
    Visit visit, {
    Set<String> managedTeamMemberIds = const {},
  }) {
    if (!isActive(actor)) return false;
    final visitComp = visit.effectiveCompanyId;
    if (visitComp.isNotEmpty && visitComp != actor!.effectiveCompanyId) {
      return false;
    }
    if (visit.userId == actor!.userId || visit.effectiveEmployeeId == actor.userId) {
      return true;
    }
    if (actor.role.isAdminOrAbove) return true;
    if (actor.role == UserRole.manager) {
      return visit.managerId == actor.userId ||
          (actor.teamId.isNotEmpty && visit.teamId == actor.teamId) ||
          managedTeamMemberIds.contains(visit.effectiveEmployeeId) ||
          managedTeamMemberIds.contains(visit.userId);
    }
    return false;
  }

  bool canViewMeeting(
    UserProfile? actor,
    Meeting meeting, {
    Set<String> managedTeamMemberIds = const {},
  }) {
    if (!isActive(actor)) return false;
    final compId = meeting.effectiveCompanyId;
    if (compId.isNotEmpty && compId != actor!.effectiveCompanyId) {
      return false;
    }
    if (meeting.userId == actor!.userId ||
        meeting.assignedToUserId == actor.userId) {
      return true;
    }
    if (actor.role.isAdminOrAbove) return true;
    if (actor.role == UserRole.manager) {
      return meeting.managerId == actor.userId ||
          (actor.teamId.isNotEmpty && meeting.teamId == actor.teamId) ||
          managedTeamMemberIds.contains(meeting.userId) ||
          managedTeamMemberIds.contains(meeting.assignedToUserId);
    }
    return false;
  }

  bool canViewClient(
    UserProfile? actor,
    Client client, {
    Set<String> managedTeamMemberIds = const {},
  }) {
    if (!isActive(actor)) return false;
    final compId = client.effectiveCompanyId;
    if (compId.isNotEmpty && compId != actor!.effectiveCompanyId) {
      return false;
    }
    if (actor!.role.isAdminOrAbove) return true;
    if (client.userId == actor.userId ||
        client.assignedToUserId == actor.userId) {
      return true;
    }
    if (actor.role == UserRole.manager) {
      return (actor.teamId.isNotEmpty && client.teamId == actor.teamId) ||
          managedTeamMemberIds.contains(client.userId) ||
          managedTeamMemberIds.contains(client.assignedToUserId);
    }
    return false;
  }

  bool canViewFollowup(
    UserProfile? actor,
    Followup followup, {
    Set<String> managedTeamMemberIds = const {},
  }) {
    if (!isActive(actor)) return false;
    final compId = followup.effectiveCompanyId;
    if (compId.isNotEmpty && compId != actor!.effectiveCompanyId) {
      return false;
    }
    if (actor!.role.isAdminOrAbove) return true;
    if (followup.userId == actor.userId ||
        followup.assignedToUserId == actor.userId) {
      return true;
    }
    if (actor.role == UserRole.manager) {
      return (actor.teamId.isNotEmpty && followup.teamId == actor.teamId) ||
          managedTeamMemberIds.contains(followup.userId) ||
          managedTeamMemberIds.contains(followup.assignedToUserId);
    }
    return false;
  }

  List<Meeting> filterAccessibleMeetings(
    UserProfile? actor,
    List<Meeting> items, {
    Set<String> managedTeamMemberIds = const {},
  }) =>
      items
          .where((m) => canViewMeeting(
                actor,
                m,
                managedTeamMemberIds: managedTeamMemberIds,
              ))
          .toList();

  List<Visit> filterAccessibleVisits(
    UserProfile? actor,
    List<Visit> items, {
    Set<String> managedTeamMemberIds = const {},
  }) =>
      items
          .where((v) => canViewVisit(
                actor,
                v,
                managedTeamMemberIds: managedTeamMemberIds,
              ))
          .toList();

  List<Client> filterAccessibleClients(
    UserProfile? actor,
    List<Client> items, {
    Set<String> managedTeamMemberIds = const {},
  }) =>
      items
          .where((c) => canViewClient(
                actor,
                c,
                managedTeamMemberIds: managedTeamMemberIds,
              ))
          .toList();

  List<Followup> filterAccessibleFollowups(
    UserProfile? actor,
    List<Followup> items, {
    Set<String> managedTeamMemberIds = const {},
  }) =>
      items
          .where((f) => canViewFollowup(
                actor,
                f,
                managedTeamMemberIds: managedTeamMemberIds,
              ))
          .toList();

  /// Verified check-in/check-out GPS coordinates & timestamps are immutable.
  bool canModifyVerifiedGpsOrTimestamp(UserProfile? actor, Visit visit) => false;
}
