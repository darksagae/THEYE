import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'company_config.dart';

/// Channel back to 7VoidLabs (the developer). Used when:
///  - a company answers YES to "website" and submits a domain name
///    (developer is notified to register/point the domain), and
///  - someone taps the "7VoidLabs — custom invoice format" tile.
class DeveloperContact {
  DeveloperContact._();
  static final DeveloperContact instance = DeveloperContact._();

  static const String storeUrl = 'https://software.7void.uk';
  static const String notifyEndpoint = '$storeUrl/api/notify';
  static const String developerEmail = 'support@7void.uk';
  static const String developerWhatsApp = '+256704440740';

  /// Notify the developer that a company requested a website domain.
  /// Tries the store API first; if unreachable (e.g. offline-only install)
  /// falls back to opening WhatsApp/e-mail with a prefilled message.
  Future<bool> requestDomainRegistration(String domain) async {
    final c = CompanyConfig.instance.profile;
    final message = 'Website domain registration request\n'
        'Company: ${c.companyName}\n'
        'Domain: $domain\n'
        'Contact: ${c.phone1} ${c.email}\n'
        'Product: car_sales_system';
    return _notify(type: 'domain_registration', message: message);
  }

  /// Tapped from the invoice-format gallery: the company wants 7VoidLabs to
  /// design a custom invoice format for them.
  Future<bool> requestCustomInvoiceFormat() async {
    final c = CompanyConfig.instance.profile;
    final message = 'Custom invoice format request\n'
        'Company: ${c.companyName}\n'
        'Contact: ${c.phone1} ${c.email}\n'
        'Product: car_sales_system';
    return _notify(type: 'custom_invoice_format', message: message);
  }

  Future<bool> _notify({required String type, required String message}) async {
    try {
      final res = await http
          .post(Uri.parse(notifyEndpoint),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'type': type,
                'message': message,
                'company': CompanyConfig.instance.profile.companyName,
                'sentAt': DateTime.now().toIso8601String(),
              }))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) return true;
    } catch (_) {
      // fall through to direct-contact fallback
    }
    return _openWhatsAppFallback(message);
  }

  Future<bool> _openWhatsAppFallback(String message) async {
    final wa = Uri.parse(
        'https://wa.me/${developerWhatsApp.replaceAll('+', '')}?text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(wa)) return launchUrl(wa);
    final mail = Uri.parse(
        'mailto:$developerEmail?subject=${Uri.encodeComponent('7VoidLabs request')}&body=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(mail)) return launchUrl(mail);
    return false;
  }
}
