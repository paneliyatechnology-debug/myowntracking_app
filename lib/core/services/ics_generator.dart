import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../data/models/meeting.dart';

/// Standards-compliant RFC 5545 iCalendar (.ics) generator compatible with
/// Google Calendar, Apple Calendar, and Microsoft Outlook.
class IcsGenerator {
  IcsGenerator._();

  static String generateMeetingIcs({
    required Meeting meeting,
    required String organizerName,
    required String organizerEmail,
    required String timezoneName,
    bool isCancelled = false,
  }) {
    final uid = meeting.calendarEventUid.isNotEmpty
        ? meeting.calendarEventUid
        : '${meeting.id}@smartmeet.app';
    final method = isCancelled ? 'CANCEL' : 'REQUEST';
    final status = isCancelled ? 'CANCELLED' : 'CONFIRMED';

    final nowUtc = DateTime.now().toUtc();
    final dtStamp = _formatUtc(nowUtc);

    final startLocal = meeting.startDateTime;
    final endLocal = meeting.endDateTime;

    String dtStartLine;
    String dtEndLine;
    try {
      final loc = tz.getLocation(timezoneName);
      final tzStart = tz.TZDateTime(
        loc,
        startLocal.year,
        startLocal.month,
        startLocal.day,
        startLocal.hour,
        startLocal.minute,
      );
      final tzEnd = tz.TZDateTime(
        loc,
        endLocal.year,
        endLocal.month,
        endLocal.day,
        endLocal.hour,
        endLocal.minute,
      );
      dtStartLine = 'DTSTART;TZID=$timezoneName:${_formatLocal(tzStart)}';
      dtEndLine = 'DTEND;TZID=$timezoneName:${_formatLocal(tzEnd)}';
    } catch (_) {
      dtStartLine = 'DTSTART:${_formatUtc(startLocal.toUtc())}';
      dtEndLine = 'DTEND:${_formatUtc(endLocal.toUtc())}';
    }

    final summaryTitle = meeting.businessName.isNotEmpty
        ? '${meeting.meetingType.label} — ${meeting.businessName}'
        : '${meeting.meetingType.label} — ${meeting.clientName}';
    final summary =
        isCancelled ? 'Cancelled: $summaryTitle' : summaryTitle;

    final descParts = <String>[
      if (meeting.purpose.isNotEmpty) 'Purpose: ${meeting.purpose}',
      if (meeting.meetingDescription.isNotEmpty) meeting.meetingDescription,
      'Client: ${meeting.clientName}',
      if (meeting.mobile.isNotEmpty) 'Mobile: ${meeting.mobile}',
    ];

    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//SmartMeet//Client Meeting & Visit Manager//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:$method',
      'BEGIN:VEVENT',
      'UID:$uid',
      'DTSTAMP:$dtStamp',
      dtStartLine,
      dtEndLine,
      'SEQUENCE:${meeting.calendarSequence}',
      'SUMMARY:${_escapeText(summary)}',
      'DESCRIPTION:${_escapeText(descParts.join('\n'))}',
      if (meeting.location.isNotEmpty)
        'LOCATION:${_escapeText(meeting.location)}',
      'ORGANIZER;CN=${_escapeParam(organizerName)}:mailto:${organizerEmail.isNotEmpty ? organizerEmail : 'noreply@smartmeet.app'}',
      if (meeting.email.isNotEmpty)
        'ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;CN=${_escapeParam(meeting.clientName)}:mailto:${meeting.email}',
      'STATUS:$status',
      'END:VEVENT',
      'END:VCALENDAR',
    ];

    return '${lines.map(_foldLine).join('\r\n')}\r\n';
  }

  static String _formatUtc(DateTime utc) {
    return DateFormat("yyyyMMdd'T'HHmmss'Z'").format(utc);
  }

  static String _formatLocal(DateTime dt) {
    return DateFormat("yyyyMMdd'T'HHmmss").format(dt);
  }

  static String _escapeText(String input) {
    return input
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\r\n', r'\n')
        .replaceAll('\n', r'\n');
  }

  static String _escapeParam(String input) {
    return input.replaceAll('"', '').replaceAll(':', ' ').replaceAll(';', ' ');
  }

  static String _foldLine(String line) {
    if (line.length <= 75) return line;
    final buffer = StringBuffer();
    var idx = 0;
    while (idx < line.length) {
      final end = (idx + (idx == 0 ? 75 : 74)).clamp(0, line.length);
      if (idx > 0) buffer.write('\r\n ');
      buffer.write(line.substring(idx, end));
      idx = end;
    }
    return buffer.toString();
  }
}

