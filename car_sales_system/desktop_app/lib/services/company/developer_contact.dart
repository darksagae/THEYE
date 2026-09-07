import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'company_config.dart';

/// Channel back to 7VoidLabs (the developer). Used when:
///  - a company answers YES to "website" and submits a domain name
///    (developer is notified to register/point the domain),
///  - someone taps the "7VoidLabs — custom invoice format" tile, and
///  - a company switches into Online or Offline+Online after setup and has
///    no cloud database yet (see [requestCloudProvisioning]).
class DeveloperContact {
  DeveloperContact._();
  static final DeveloperContact instance = DeveloperContact._();

  static const String storeUrl = 'https://theye.7void.uk';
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

  /// A company switches from Offline only into Online or Offline+Online
  /// after setup, or picks one of those during setup but is not provisioned
  /// yet -- see `CompanyProfile.hasOwnCloud`. Either way there is no cloud
  /// database until 7VoidLabs creates one, same as a website domain.
  Future<bool> requestCloudProvisioning(String modeLabel) async {
    final c = CompanyConfig.instance.profile;
    final message = 'Cloud provisioning request\n'
        'Company: ${c.companyName}\n'
        'Requested mode: $modeLabel\n'
        'Contact: ${c.phone1} ${c.email}\n'
        'Product: car_sales_system';
    return _notify(type: 'cloud_provisioning', message: message);
  }

  /// Test seam: when set, [_notify] calls this instead of making a real
  /// network request, so widget tests can exercise a screen that reaches
  /// this class without needing a network connection. See
  /// `CompanyConfig.useProfileDirectory` for the equivalent pattern.
  @visibleForTesting
  static Future<bool> Function({required String type, required String message})?
      debugNotifyOverride;

  Future<bool> _notify({required String type, required String message}) async {
    final override = debugNotifyOverride;
    if (override != null) return override(type: type, message: message);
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
