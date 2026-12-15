import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart' as xl;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../data/models/client.dart';
import '../../data/models/enums.dart';
import '../../data/models/followup.dart';
import '../../data/models/meeting.dart';
import '../../data/models/visit.dart';
import '../utils/date_time_utils.dart';
import '../utils/file_download_helper.dart';

class EmployeeReportSummary {
  const EmployeeReportSummary({
    required this.employeeId,
    required this.employeeName,
    required this.roleLabel,
    required this.totalVisits,
    required this.successfulVisits,
    required this.approvedVisits,
    required this.followups,
    required this.completedFollowups,
  });

  final String employeeId;
  final String employeeName;
  final String roleLabel;
  final int totalVisits;
  final int successfulVisits;
  final int approvedVisits;
  final int followups;
  final int completedFollowups;

  int get successRatePercent =>
      totalVisits == 0 ? 0 : ((successfulVisits / totalVisits) * 100).round();
}

class ExportService {
  ExportService._();

  static const PdfColor _brandDark = PdfColor.fromInt(0xFF1E293B);
  static const PdfColor _brandAccent = PdfColor.fromInt(0xFF312E81);
  static const PdfColor _softTint = PdfColor.fromInt(0xFFF8FAFC);

  static bool isVisitSuccessful(Visit v) =>
      v.visitStatus == VisitStatus.completed ||
      v.verificationStatus == VisitVerificationStatus.approved ||
      v.verificationStatus == VisitVerificationStatus.verified;

  static String formatVisitOutcome(Visit v) {
    if (v.verificationStatus == VisitVerificationStatus.approved) {
      return 'Approved';
    }
    if (v.verificationStatus == VisitVerificationStatus.rejected) {
      return 'Rejected';
    }
    if (v.visitStatus == VisitStatus.completed) {
      return v.verificationStatus == VisitVerificationStatus.verified
          ? 'Completed (Verified)'
          : 'Completed';
    }
    return v.visitStatus.label;
  }

  static Future<String> exportReportPdf({
    required List<Meeting> meetings,
    required List<Followup> followups,
    required List<Client> clients,
    required String dateRangeLabel,
    List<Visit> visits = const [],
    List<EmployeeReportSummary> employeeSummaries = const [],
    String reportTitle = 'Visiting & Activity Report',
    String companyName = '',
    String employeeName = '',
    String employeeRoleLabel = '',
    bool isAdminReport = false,
  }) async {
    final doc = pw.Document();
    final linkedVisitMeetingIds = visits
        .map((v) => v.meetingId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final standaloneVisitMeetings = meetings
        .where(
          (m) =>
              m.meetingType.isVisit && !linkedVisitMeetingIds.contains(m.id),
        )
        .toList();
    final totalVisitsCount = visits.length + standaloneVisitMeetings.length;
    final successVisitsCount =
        visits.where(isVisitSuccessful).length +
        standaloneVisitMeetings.where((m) => m.status.isCompleted).length;
    final approvedVisitsCount = visits
        .where((v) => v.verificationStatus == VisitVerificationStatus.approved)
        .length;
    final successRate = totalVisitsCount == 0
        ? 0
        : ((successVisitsCount / totalVisitsCount) * 100).round();
    final doneFollowups = followups
        .where((f) => f.status == FollowupStatus.completed)
        .length;
    final nonVisitMeetings = meetings.where((m) => !m.meetingType.isVisit).toList();
    final subtitle = employeeName.isNotEmpty
        ? 'Employee: $employeeName${employeeRoleLabel.isNotEmpty ? ' ($employeeRoleLabel)' : ''}'
        : (isAdminReport
              ? 'Company Admin Report · ${employeeSummaries.length} Staff'
              : 'Personal Visiting Report');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                companyName.isNotEmpty ? companyName : 'SmartMeet Report',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: _brandDark,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (companyName.isNotEmpty)
                        pw.Text(
                          companyName.toUpperCase(),
                          style: const pw.TextStyle(
                            fontSize: 9,
                            color: PdfColors.grey300,
                            letterSpacing: 1,
                          ),
                        ),
                      if (companyName.isNotEmpty) pw.SizedBox(height: 3),
                      pw.Text(
                        reportTitle,
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        subtitle,
                        style: const pw.TextStyle(
                          fontSize: 10,
                          color: PdfColors.grey200,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      dateRangeLabel,
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Generated ${DateTimeUtils.formatDateTime(DateTime.now())}',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey300,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _pdfStat('Total Visits', '$totalVisitsCount'),
              _pdfStat('Success / Completed', '$successVisitsCount'),
              _pdfStat('Approved Visits', '$approvedVisitsCount'),
              _pdfStat('Success Rate', '$successRate%'),
              _pdfStat('Follow-ups', '${followups.length} ($doneFollowups done)'),
              if (nonVisitMeetings.isNotEmpty)
                _pdfStat('Meetings', '${nonVisitMeetings.length}'),
            ],
          ),
          if (isAdminReport && employeeSummaries.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              'Employee-Wise Visiting Summary',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            _styledPdfTable(
              headers: const [
                'Employee',
                'Role',
                'Visits',
                'Success',
                'Approved',
                'Success %',
                'Follow-ups',
              ],
              data: employeeSummaries
                  .map(
                    (e) => [
                      e.employeeName,
                      e.roleLabel,
                      '${e.totalVisits}',
                      '${e.successfulVisits}',
                      '${e.approvedVisits}',
                      '${e.successRatePercent}%',
                      '${e.followups} (${e.completedFollowups} done)',
                    ],
                  )
                  .toList(),
            ),
          ],
          if (visits.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              employeeName.isNotEmpty
                  ? 'Visiting Details — $employeeName'
                  : 'Visiting Details Log',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            _styledPdfTable(
              headers: [
                'Date & Time',
                'Shop / Office',
                'Client',
                if (isAdminReport && employeeName.isEmpty) 'Employee',
                'Status',
                'Discussion Notes',
              ],
              data: visits
                  .map(
                    (v) => [
                      DateTimeUtils.formatDateTime(v.checkInTime),
                      v.businessName.isNotEmpty ? v.businessName : v.clientName,
                      v.clientName,
                      if (isAdminReport && employeeName.isEmpty)
                        (v.employeeName.isNotEmpty ? v.employeeName : 'Staff'),
                      formatVisitOutcome(v),
                      v.notes.trim().isNotEmpty ? v.notes.trim() : '-',
                    ],
                  )
                  .toList(),
            ),
          ] else if (meetings.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              'Activity Summary',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            _styledPdfTable(
              headers: const ['Date', 'Time', 'Client', 'Shop / Office', 'Type', 'Status'],
              data: meetings
                  .map(
                    (m) => [
                      DateTimeUtils.formatDate(m.meetingDate),
                      DateTimeUtils.formatTimeStringDisplay(m.startTime),
                      m.clientName,
                      m.businessName,
                      m.meetingType.label,
                      m.status.label,
                    ],
                  )
                  .toList(),
            ),
          ],
          if (followups.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              'Follow-ups Summary',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            _styledPdfTable(
              headers: const ['Date', 'Time', 'Client / Shop', 'Discussion', 'Status'],
              data: followups
                  .map(
                    (f) => [
                      DateTimeUtils.formatDate(f.followupDate),
                      DateTimeUtils.formatTimeStringDisplay(f.followupTime),
                      f.businessName.isNotEmpty
                          ? '${f.clientName} (${f.businessName})'
                          : f.clientName,
                      f.description.trim().isNotEmpty ? f.description.trim() : '-',
                      f.status.label,
                    ],
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );

    final bytes = await doc.save();
    final safeTag = employeeName.isNotEmpty
        ? employeeName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        : (isAdminReport ? 'company_admin' : 'my_visits');
    return FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(bytes),
      filename: 'visit_report_${safeTag}_${DateTime.now().millisecondsSinceEpoch}.pdf',
      mimeType: 'application/pdf',
    );
  }

  static pw.Widget _styledPdfTable({
    required List<String> headers,
    required List<List<String>> data,
  }) {
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
      headerDecoration: const pw.BoxDecoration(color: _brandAccent),
      headerStyle: pw.TextStyle(
        fontWeight: pw.FontWeight.bold,
        fontSize: 9,
        color: PdfColors.white,
      ),
      cellStyle: const pw.TextStyle(fontSize: 8.5, color: PdfColors.black),
      oddRowDecoration: const pw.BoxDecoration(color: _softTint),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      headerAlignment: pw.Alignment.centerLeft,
      cellAlignment: pw.Alignment.centerLeft,
    );
  }

  static pw.Widget _pdfStat(String label, String value) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: pw.BoxDecoration(
        color: _softTint,
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 13.5,
              fontWeight: pw.FontWeight.bold,
              color: _brandDark,
            ),
          ),
        ],
      ),
    );
  }

  static Future<String> exportReportExcel({
    required List<Meeting> meetings,
    required List<Followup> followups,
  }) async {
    final workbook = xl.Excel.createExcel();
    final sheet = workbook['Meetings'];
    sheet.appendRow([
      xl.TextCellValue('Date'),
      xl.TextCellValue('Start Time'),
      xl.TextCellValue('Client Name'),
      xl.TextCellValue('Business Name'),
      xl.TextCellValue('Mobile'),
      xl.TextCellValue('Type'),
      xl.TextCellValue('Purpose'),
      xl.TextCellValue('Priority'),
      xl.TextCellValue('Status'),
      xl.TextCellValue('Notes'),
    ]);

    for (final m in meetings) {
      sheet.appendRow([
        xl.TextCellValue(DateTimeUtils.formatDate(m.meetingDate)),
        xl.TextCellValue(m.startTime),
        xl.TextCellValue(m.clientName),
        xl.TextCellValue(m.businessName),
        xl.TextCellValue(m.mobile),
        xl.TextCellValue(m.meetingType.label),
        xl.TextCellValue(m.purpose),
        xl.TextCellValue(m.priority.label),
        xl.TextCellValue(m.status.label),
        xl.TextCellValue(m.meetingDescription),
      ]);
    }

    final fSheet = workbook['Follow-ups'];
    fSheet.appendRow([
      xl.TextCellValue('Date'),
      xl.TextCellValue('Time'),
      xl.TextCellValue('Client'),
      xl.TextCellValue('Business'),
      xl.TextCellValue('Type'),
      xl.TextCellValue('Status'),
      xl.TextCellValue('Description'),
    ]);
    for (final f in followups) {
      fSheet.appendRow([
        xl.TextCellValue(DateTimeUtils.formatDate(f.followupDate)),
        xl.TextCellValue(f.followupTime),
        xl.TextCellValue(f.clientName),
        xl.TextCellValue(f.businessName),
        xl.TextCellValue(f.followupType.label),
        xl.TextCellValue(f.status.label),
        xl.TextCellValue(f.description),
      ]);
    }

    if (workbook.sheets.containsKey('Sheet1')) {
      workbook.delete('Sheet1');
    }

    final encoded = workbook.encode();
    if (encoded == null) {
      throw Exception('Failed to encode Excel file.');
    }

    return FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(encoded),
      filename: 'smartmeet_report_${DateTime.now().millisecondsSinceEpoch}.xlsx',
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  static Future<String> exportClientsAndMeetingsCsv({
    required List<Client> clients,
    required List<Meeting> meetings,
  }) async {
    final rows = <List<dynamic>>[
      [
        'RecordType',
        'Name',
        'Business',
        'Mobile',
        'Email',
        'City',
        'Date',
        'Time',
        'Type',
        'Status',
        'PurposeOrNotes',
      ],
      ...clients.map((c) => [
            'CLIENT',
            c.name,
            c.businessName,
            c.mobile,
            c.email,
            c.city,
            '',
            '',
            '',
            '',
            c.notes,
          ]),
      ...meetings.map((m) => [
            'MEETING',
            m.clientName,
            m.businessName,
            m.mobile,
            m.email,
            m.city,
            DateTimeUtils.dateOnly(m.meetingDate).toIso8601String(),
            m.startTime,
            m.meetingType.key,
            m.status.key,
            m.purpose,
          ]),
    ];

    final content = csv.encode(rows);
    return FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(utf8.encode(content)),
      filename: 'smartmeet_export_${DateTime.now().millisecondsSinceEpoch}.csv',
      mimeType: 'text/csv',
    );
  }

  static List<List<dynamic>> parseCsv(String rawCsv) {
    return csv.decode(rawCsv);
  }

  static Future<String> exportVisitVerificationReportPdf({
    required List<Visit> visits,
    required String filterLabel,
  }) async {
    final doc = pw.Document();
    final verified = visits.where((v) => v.verificationStatus.name == 'verified').length;
    final completed = visits.where((v) => v.visitStatus.name == 'completed').length;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'SmartMeet Visit Verification Report',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(filterLabel, style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _pdfStat('Total Visits', '${visits.length}'),
              _pdfStat('Verified GPS+Selfie', '$verified'),
              _pdfStat('Checked Out', '$completed'),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Client',
              'Check-in',
              'Check-out',
              'Coordinates',
              'Accuracy',
              'Status',
            ],
            data: visits
                .map((v) => [
                      v.clientName,
                      DateTimeUtils.formatDateTime(v.checkInTime),
                      v.checkOutTime != null
                          ? DateTimeUtils.formatDateTime(v.checkOutTime!)
                          : '-',
                      '${v.latitude.toStringAsFixed(4)}, ${v.longitude.toStringAsFixed(4)}',
                      '±${v.accuracyMeters.toStringAsFixed(0)}m',
                      v.verificationStatus.label,
                    ])
                .toList(),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    return FileDownloadHelper.saveAndShareBytes(
      bytes: bytes,
      filename: 'smartmeet_visits_${DateTime.now().millisecondsSinceEpoch}.pdf',
      mimeType: 'application/pdf',
    );
  }

  static Future<String> exportVisitsCsv({required List<Visit> visits}) async {
    final rows = <List<dynamic>>[
      [
        'VisitId',
        'Client',
        'Business',
        'CheckInTime',
        'CheckOutTime',
        'DurationMinutes',
        'Latitude',
        'Longitude',
        'AccuracyMeters',
        'Address',
        'VisitStatus',
        'VerificationStatus',
      ],
      ...visits.map((v) => [
            v.visitId,
            v.clientName,
            v.businessName,
            v.checkInTime.toIso8601String(),
            v.checkOutTime?.toIso8601String() ?? '',
            v.durationSeconds > 0 ? (v.durationSeconds / 60).round() : '',
            v.latitude,
            v.longitude,
            v.accuracyMeters.toStringAsFixed(1),
            v.reverseGeocodedAddress,
            v.visitStatus.label,
            v.verificationStatus.label,
          ]),
    ];
    final content = csv.encode(rows);
    return FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(utf8.encode(content)),
      filename: 'smartmeet_visits_${DateTime.now().millisecondsSinceEpoch}.csv',
      mimeType: 'text/csv',
    );
  }

  static Future<String> exportJsonBackup({
    required List<Client> clients,
    required List<Meeting> meetings,
    required List<Followup> followups,
  }) async {
    final payload = {
      'app': 'SmartMeet',
      'exportedAt': DateTime.now().toIso8601String(),
      'clients': clients.map((c) => c.toMap()).toList(),
      'meetings': meetings.map((m) => m.toMap()).toList(),
      'followups': followups.map((f) => f.toMap()).toList(),
    };
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(payload));
    return FileDownloadHelper.saveAndShareBytes(
      bytes: Uint8List.fromList(bytes),
      filename: 'smartmeet_backup_${DateTime.now().millisecondsSinceEpoch}.json',
      mimeType: 'application/json',
    );
  }
}
