import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

class DateTimeUtils {
  DateTimeUtils._();

  static DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool isToday(DateTime dt) => isSameDay(dt, DateTime.now());

  static DateTime combineDateAndTime(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);

  static TimeOfDay parseTimeString(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return const TimeOfDay(hour: 10, minute: 0);
    final h = int.tryParse(parts[0]) ?? 10;
    final m = int.tryParse(parts[1]) ?? 0;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  static String formatTimeStorage(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static String formatDateTimeAsStorageTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  static String formatDate(DateTime date, {String pattern = 'dd MMM yyyy'}) {
    return DateFormat(pattern).format(date);
  }

  static String formatHeaderDate(DateTime date) {
    return DateFormat('EEEE, d MMMM yyyy').format(date);
  }

  static String formatTimeDisplay(TimeOfDay time, {bool use24Hour = false}) {
    final dt = DateTime(2026, 1, 1, time.hour, time.minute);
    return DateFormat(use24Hour ? 'HH:mm' : 'hh:mm a').format(dt);
  }

  static String formatTimeStringDisplay(String hhmm, {bool use24Hour = false}) {
    return formatTimeDisplay(parseTimeString(hhmm), use24Hour: use24Hour);
  }

  static String formatDateTime(DateTime dt,
      {String datePattern = 'dd MMM yyyy', bool use24Hour = false}) {
    final timePattern = use24Hour ? 'HH:mm' : 'hh:mm a';
    return DateFormat('$datePattern • $timePattern').format(dt);
  }

  static String greetingForHour(int hour) {
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  static String relativeDueLabel(DateTime target) {
    final now = DateTime.now();
    final diff = target.difference(now);
    if (diff.isNegative) {
      final abs = diff.abs();
      if (abs.inMinutes < 60) return '${abs.inMinutes}m overdue';
      if (abs.inHours < 24) return '${abs.inHours}h overdue';
      return '${abs.inDays}d overdue';
    }
    if (diff.inMinutes < 60) return 'In ${diff.inMinutes}m';
    if (diff.inHours < 24) return 'In ${diff.inHours}h';
    return 'In ${diff.inDays}d';
  }
}
