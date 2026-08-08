import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';
import 'package:printing/printing.dart';

import '../config/pos_config.dart';

/// Gets a printed receipt to the customer without a printer: e-mail (SMTP),
/// SMS (Africa's Talking) or the OS share sheet as a credential-free fallback.
///
/// Every send returns `null` on success or a human-readable error string, so
/// callers can toast the outcome directly.
class ReceiptDelivery {
  ReceiptDelivery._();

  /// Hand the PDF to the OS share/save dialog — always available, no set-up.
  static Future<void> share(Uint8List pdf, String filename) =>
      Printing.sharePdf(bytes: pdf, filename: filename);

  /// E-mail the receipt as a PDF attachment through the configured SMTP server.
  static Future<String?> email({
    required String to,
    required String subject,
    required String body,
    required Uint8List pdf,
    required String filename,
  }) async {
    final p = PosConfig.instance.profile;
    if (!p.emailConfigured) {
      return 'E-mail is not set up. Add SMTP details under Settings → Receipt delivery.';
    }
    if (!_looksLikeEmail(to)) return 'That does not look like an e-mail address.';
    try {
      final server = SmtpServer(
        p.smtpHost.trim(),
        port: p.smtpPort,
        ssl: p.smtpSsl,
        username: p.smtpUsername.trim().isEmpty ? null : p.smtpUsername.trim(),
        password: p.smtpPassword.isEmpty ? null : p.smtpPassword,
      );
      final message = Message()
        ..from = Address(p.smtpFromEmail.trim(),
            p.smtpFromName.trim().isEmpty ? p.companyName : p.smtpFromName.trim())
        ..recipients.add(to.trim())
        ..subject = subject
        ..text = body
        ..attachments.add(
            StreamAttachment(Stream.value(pdf), 'application/pdf',
                fileName: filename));
      await send(message, server);
      return null;
    } catch (e) {
      return 'E-mail failed: $e';
    }
  }

  /// Text the receipt summary through Africa's Talking. SMS cannot carry a PDF,
  /// so [text] is a short plain-text summary of the sale.
  static Future<String?> sms({
    required String to,
    required String text,
  }) async {
    final p = PosConfig.instance.profile;
    if (!p.smsConfigured) {
      return 'SMS is not set up. Add the Africa\'s Talking key under Settings → Receipt delivery.';
    }
    if (to.trim().length < 9) return 'Enter a valid phone number.';
    try {
      final res = await http
          .post(
            Uri.parse('https://api.africastalking.com/version1/messaging'),
            headers: {
              'apiKey': p.smsApiKey.trim(),
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'application/json',
            },
            body: {
              'username': p.smsUsername.trim(),
              'to': to.trim(),
              'message': text,
              if (p.smsSenderId.trim().isNotEmpty) 'from': p.smsSenderId.trim(),
            },
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 || res.statusCode == 201) return null;
      return 'SMS gateway returned ${res.statusCode}';
    } catch (e) {
      return 'SMS failed: $e';
    }
  }

  static bool _looksLikeEmail(String s) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
}
