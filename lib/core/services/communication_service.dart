import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/validators.dart';

class CommunicationService {
  CommunicationService._();

  static Future<void> callClient(BuildContext context, String mobile) async {
    final cleaned = Validators.normalizePhone(mobile);
    if (cleaned.isEmpty) {
      _showSnack(context, 'No valid phone number available.');
      return;
    }
    final uri = Uri(scheme: 'tel', path: cleaned);
    if (!await launchUrl(uri)) {
      if (context.mounted) {
        _showSnack(context, 'Unable to open phone dialer for $mobile');
      }
    }
  }

  static Future<void> openWhatsApp(
    BuildContext context,
    String mobile, {
    String message = '',
  }) async {
    var digits = mobile.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10) {
      digits = '91$digits';
    }
    if (digits.isEmpty) {
      _showSnack(context, 'No valid mobile number for WhatsApp.');
      return;
    }
    final encoded = Uri.encodeComponent(message);
    final uri = Uri.parse(
      message.isEmpty
          ? 'https://wa.me/$digits'
          : 'https://wa.me/$digits?text=$encoded',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (context.mounted) {
        _showSnack(context, 'Unable to open WhatsApp for $mobile');
      }
    }
  }

  static Future<void> sendEmail(
    BuildContext context,
    String email, {
    String subject = '',
    String body = '',
  }) async {
    if (email.trim().isEmpty) {
      _showSnack(context, 'No email address saved for this client.');
      return;
    }
    final uri = Uri(
      scheme: 'mailto',
      path: email.trim(),
      queryParameters: {
        if (subject.isNotEmpty) 'subject': subject,
        if (body.isNotEmpty) 'body': body,
      },
    );
    if (!await launchUrl(uri)) {
      if (context.mounted) {
        _showSnack(context, 'Unable to open email client.');
      }
    }
  }

  static Future<void> copyClientDetails(
    BuildContext context, {
    required String clientName,
    String businessName = '',
    required String mobile,
    String email = '',
    String address = '',
    String city = '',
  }) async {
    final buffer = StringBuffer()..writeln(clientName);
    if (businessName.isNotEmpty) buffer.writeln(businessName);
    buffer.writeln('Mobile: $mobile');
    if (email.isNotEmpty) buffer.writeln('Email: $email');
    if (address.isNotEmpty || city.isNotEmpty) {
      buffer.writeln(
        'Address: ${[address, city].where((s) => s.isNotEmpty).join(', ')}',
      );
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString().trim()));
    if (context.mounted) {
      _showSnack(context, 'Client details copied to clipboard');
    }
  }

  static void _showSnack(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }
}
