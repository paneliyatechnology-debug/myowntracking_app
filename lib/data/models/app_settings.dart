import '../../core/constants/app_constants.dart';

class AppSettings {
  const AppSettings({
    this.id = 'default',
    this.userId = '',
    this.darkMode = false,
    this.dateFormat = 'dd MMM yyyy',
    this.use24HourTime = false,
    this.timezone = 'Asia/Kolkata',
    this.pushRemindersEnabled = true,
    this.inAppRemindersEnabled = true,
    this.defaultReminderMinutesBefore = 15,
    this.acceptableGpsAccuracyMeters =
        AppConstants.defaultAcceptableGpsAccuracyMeters,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final bool darkMode;
  final String dateFormat;
  final bool use24HourTime;
  final String timezone;
  final bool pushRemindersEnabled;
  final bool inAppRemindersEnabled;
  final int defaultReminderMinutesBefore;
  final double acceptableGpsAccuracyMeters;
  final DateTime createdAt;
  final DateTime updatedAt;

  AppSettings copyWith({
    String? id,
    String? userId,
    bool? darkMode,
    String? dateFormat,
    bool? use24HourTime,
    String? timezone,
    bool? pushRemindersEnabled,
    bool? inAppRemindersEnabled,
    int? defaultReminderMinutesBefore,
    double? acceptableGpsAccuracyMeters,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AppSettings(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      darkMode: darkMode ?? this.darkMode,
      dateFormat: dateFormat ?? this.dateFormat,
      use24HourTime: use24HourTime ?? this.use24HourTime,
      timezone: timezone ?? this.timezone,
      pushRemindersEnabled: pushRemindersEnabled ?? this.pushRemindersEnabled,
      inAppRemindersEnabled:
          inAppRemindersEnabled ?? this.inAppRemindersEnabled,
      defaultReminderMinutesBefore:
          defaultReminderMinutesBefore ?? this.defaultReminderMinutesBefore,
      acceptableGpsAccuracyMeters:
          acceptableGpsAccuracyMeters ?? this.acceptableGpsAccuracyMeters,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'darkMode': darkMode,
      'dateFormat': dateFormat,
      'use24HourTime': use24HourTime,
      'timezone': timezone,
      'pushRemindersEnabled': pushRemindersEnabled,
      'inAppRemindersEnabled': inAppRemindersEnabled,
      'defaultReminderMinutesBefore': defaultReminderMinutesBefore,
      'acceptableGpsAccuracyMeters': acceptableGpsAccuracyMeters,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    return AppSettings(
      id: map['id']?.toString() ?? 'default',
      userId: map['userId']?.toString() ?? '',
      darkMode: map['darkMode'] == true,
      dateFormat: map['dateFormat']?.toString() ?? 'dd MMM yyyy',
      use24HourTime: map['use24HourTime'] == true,
      timezone: map['timezone']?.toString() ?? 'Asia/Kolkata',
      pushRemindersEnabled: map['pushRemindersEnabled'] != false,
      inAppRemindersEnabled: map['inAppRemindersEnabled'] != false,
      defaultReminderMinutesBefore:
          (map['defaultReminderMinutesBefore'] as num?)?.toInt() ?? 15,
      acceptableGpsAccuracyMeters:
          (map['acceptableGpsAccuracyMeters'] as num?)?.toDouble() ??
              AppConstants.defaultAcceptableGpsAccuracyMeters,
      createdAt: (DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
      updatedAt: (DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
              DateTime.now())
          .toLocal(),
    );
  }
}
