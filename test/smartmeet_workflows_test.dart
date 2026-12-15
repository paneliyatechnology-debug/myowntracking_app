import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_own_follow/core/services/local_storage_service.dart';
import 'package:my_own_follow/core/services/notification_service.dart';
import 'package:my_own_follow/core/services/reminder_engine.dart';
import 'package:my_own_follow/core/utils/date_time_utils.dart';
import 'package:my_own_follow/core/utils/validators.dart';
import 'package:my_own_follow/data/models/client.dart';
import 'package:my_own_follow/data/models/enums.dart';
import 'package:my_own_follow/data/models/followup.dart';
import 'package:my_own_follow/data/models/meeting.dart';
import 'package:my_own_follow/data/repositories/local_smart_meet_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStorageService storage;
  late LocalSmartMeetRepository repo;
  late NotificationService notifService;
  late ReminderEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await LocalStorageService.create();
    repo = LocalSmartMeetRepository(storage);
    notifService = NotificationService();
    engine = ReminderEngine(
      repository: repo,
      notificationService: notifService,
    );
  });

  tearDown(() {
    engine.stopMonitoring();
  });

  test('Validators and phone normalization detect duplicates reliably', () {
    expect(Validators.requiredField('', 'Client Name'), isNotNull);
    expect(Validators.requiredField('Ramesh', 'Client Name'), isNull);
    expect(Validators.mobileNumber('123'), isNotNull);
    expect(Validators.mobileNumber('+91 98250 11223'), isNull);
    expect(
      Validators.phoneMatchKey('+91 98250-11223'),
      Validators.phoneMatchKey('9825011223'),
    );
  });

  test('Meeting, Visit, Client CRUD and user data isolation', () async {
    final now = DateTime.now();
    const userA = 'user_a';
    const userB = 'user_b';

    final clientA = Client(
      id: 'c1',
      userId: userA,
      name: 'Patel Store',
      businessName: 'Patel Electronics',
      mobile: '9825011223',
      city: 'Ahmedabad',
      createdAt: now,
      updatedAt: now,
    );
    final clientB = Client(
      id: 'c2',
      userId: userB,
      name: 'Other User Client',
      mobile: '9999988888',
      createdAt: now,
      updatedAt: now,
    );

    await repo.saveClient(clientA);
    await repo.saveClient(clientB);

    final clientsA = await repo.getClients(userA);
    final clientsB = await repo.getClients(userB);

    expect(clientsA.length, 1);
    expect(clientsA.first.id, 'c1');
    expect(clientsB.length, 1);
    expect(clientsB.first.id, 'c2');

    final visit = Meeting(
      id: 'm1',
      userId: userA,
      clientId: 'c1',
      clientName: 'Patel Store',
      businessName: 'Patel Electronics',
      mobile: '9825011223',
      meetingType: EntryType.shopVisit,
      meetingDate: DateTimeUtils.dateOnly(now),
      startTime: '14:00',
      purpose: 'Catalog review',
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveMeeting(visit);

    expect((await repo.getMeetings(userA)).length, 1);
    expect((await repo.getMeetings(userB)).length, 0);
  });

  test('Reminder engine triggers due reminders once, supports snooze & reschedule',
      () async {
    final now = DateTime.now();
    const uid = 'user_rem';

    final meeting = Meeting(
      id: 'm_due',
      userId: uid,
      clientId: 'c1',
      clientName: 'Vikram Raj',
      businessName: 'Raj Enterprise',
      mobile: '9879144556',
      meetingType: EntryType.meeting,
      meetingDate: DateTimeUtils.dateOnly(now.add(const Duration(days: 1))),
      startTime: '11:00',
      purpose: 'Contract discussion',
      reminderEnabled: true,
      reminders: [
        ReminderConfig(
          id: 'r1',
          notificationId: 5001,
          reminderDateTime: now.subtract(const Duration(minutes: 2)),
          offsetOption: ReminderOffsetOption.custom,
          channelType: NotificationChannelType.inApp,
        ),
      ],
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveMeeting(meeting);

    await engine.evaluateDueReminders(uid);
    // Second run must NOT duplicate notification
    await engine.evaluateDueReminders(uid);

    final notifications = await repo.watchNotifications(uid).first;
    expect(notifications.length, 1);
    expect(notifications.first.meetingId, 'm_due');

    final updatedMeeting = (await repo.getMeetings(uid)).first;
    expect(updatedMeeting.reminders.first.triggered, isTrue);

    // Snooze for 30 minutes
    final snoozed = await engine.snoozeReminder(
      meeting: updatedMeeting,
      reminderId: 'r1',
      duration: const Duration(minutes: 30),
    );
    expect(snoozed.reminders.first.triggered, isFalse);
    expect(snoozed.reminders.first.snoozedUntil, isNotNull);

    // Reschedule to tomorrow
    final newTime = now.add(const Duration(days: 1));
    final rescheduled = await engine.rescheduleReminder(
      meeting: snoozed,
      reminderId: 'r1',
      newDateTime: newTime,
    );
    expect(rescheduled.reminders.first.snoozedUntil, isNull);
    expect(rescheduled.reminders.first.reminderDateTime, newTime);
  });

  test('Completed and cancelled meetings never trigger reminders', () async {
    final now = DateTime.now();
    const uid = 'user_closed';

    await repo.saveMeeting(
      Meeting(
        id: 'm_done',
        userId: uid,
        clientId: 'c1',
        clientName: 'Closed Client',
        mobile: '9825011223',
        meetingType: EntryType.meeting,
        meetingDate: DateTimeUtils.dateOnly(now),
        startTime: '10:00',
        status: MeetingStatus.completed,
        reminderEnabled: true,
        reminders: [
          ReminderConfig(
            id: 'r_done',
            notificationId: 6001,
            reminderDateTime: now.subtract(const Duration(minutes: 5)),
          ),
        ],
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repo.saveMeeting(
      Meeting(
        id: 'm_cancel',
        userId: uid,
        clientId: 'c2',
        clientName: 'Cancelled Client',
        mobile: '9825011224',
        meetingType: EntryType.shopVisit,
        meetingDate: DateTimeUtils.dateOnly(now),
        startTime: '11:00',
        status: MeetingStatus.cancelled,
        reminderEnabled: true,
        reminders: [
          ReminderConfig(
            id: 'r_cancel',
            notificationId: 6002,
            reminderDateTime: now.subtract(const Duration(minutes: 5)),
          ),
        ],
        createdAt: now,
        updatedAt: now,
      ),
    );

    await engine.evaluateDueReminders(uid);
    final notifications = await repo.watchNotifications(uid).first;
    expect(notifications, isEmpty);
  });

  test('Multiple reminders & repeating reminders trigger reliably without collisions',
      () async {
    final now = DateTime.now();
    const uid = 'user_multi';

    await repo.saveMeeting(
      Meeting(
        id: 'm_multi',
        userId: uid,
        clientId: 'c1',
        clientName: 'Repeat Client',
        mobile: '9825011223',
        meetingType: EntryType.meeting,
        meetingDate: DateTimeUtils.dateOnly(now.add(const Duration(days: 5))),
        startTime: '15:00',
        reminderEnabled: true,
        reminders: [
          ReminderConfig(
            id: 'rem_a',
            notificationId: 7001,
            reminderDateTime: now.subtract(const Duration(days: 1, minutes: 5)),
            repeatFrequency: RepeatFrequency.daily,
          ),
          ReminderConfig(
            id: 'rem_b',
            notificationId: 7002,
            reminderDateTime: now.subtract(const Duration(minutes: 1)),
            repeatFrequency: RepeatFrequency.never,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      ),
    );

    // First evaluation fires yesterday's daily occurrence + rem_b
    await engine.evaluateDueReminders(uid);
    // Second evaluation fires today's daily occurrence
    await engine.evaluateDueReminders(uid);

    final notifications = await repo.watchNotifications(uid).first;
    expect(notifications.length, 3);
  });

  test('ReminderConfig serializes UTC ISO timestamps and restores local DateTime',
      () {
    final localDt = DateTime(2026, 12, 15, 18, 0);
    final rem = ReminderConfig(
      id: 'r_tz',
      notificationId: 8001,
      reminderDateTime: localDt,
    );
    final map = rem.toMap();
    expect(map['reminderDateTime'].toString().endsWith('Z'), isTrue);
    final restored = ReminderConfig.fromMap(map);
    expect(restored.reminderDateTime.millisecondsSinceEpoch,
        localDt.millisecondsSinceEpoch);
  });

  test('Overdue follow-ups trigger reminder notification and remain visible until completed',
      () async {
    final now = DateTime.now();
    const uid = 'user_fup';

    final overdueFollowup = Followup(
      id: 'f1',
      userId: uid,
      meetingId: 'm1',
      clientId: 'c1',
      clientName: 'Meera Shah',
      businessName: 'Shah Traders',
      mobile: '9909077889',
      followupDate: DateTimeUtils.dateOnly(now.subtract(const Duration(days: 1))),
      followupTime: '10:00',
      description: 'Send signed contract',
      reminderDateTime: now.subtract(const Duration(days: 1)),
      status: FollowupStatus.pending,
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveFollowup(overdueFollowup);

    await engine.evaluateDueReminders(uid);
    final notifs = await repo.watchNotifications(uid).first;
    expect(notifs.length, 1);
    expect(notifs.first.followupId, 'f1');

    final list = await repo.getFollowups(uid);
    expect(list.first.isOverdue, isTrue);

    await repo.saveFollowup(
      list.first.copyWith(status: FollowupStatus.completed, updatedAt: now),
    );
    final after = await repo.getFollowups(uid);
    expect(after.first.status, FollowupStatus.completed);
    expect(after.first.isOverdue, isFalse);
  });
}
