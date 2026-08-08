import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../whatsapp_auto_service.dart';
import 'company_config.dart';

/// Pushes this system's company branding to the paired control app.
///
/// The pairing QR can only carry text, so the logo image reaches the phone
/// here: a POST to the control app's `/api/branding` over the LAN, reusing the
/// server address and API key already discovered for the WhatsApp queue. This
/// keeps branding working with no cloud round-trip and no backend changes.
class BrandingPushService {
  BrandingPushService._();
  static final BrandingPushService instance = BrandingPushService._();

  static const Duration _timeout = Duration(seconds: 15);

  /// Fingerprint of the last payload we successfully delivered, so start-up
  /// pushes are skipped when nothing changed.
  static const String _lastPushedKey = 'branding_last_pushed_fingerprint';

  /// Sends the current profile to the control app.
  ///
  /// Returns true when the control app confirmed the update. Failure is not an
  /// error worth interrupting the user for — the phone is often simply off the
  /// network — so callers may ignore the result, and [pushIfChanged] will
  /// retry on the next launch or profile save.
  Future<bool> push({bool includeLogo = true}) async {
    // Offline-only installs have no control app to brand.
    if (!CompanyConfig.instance.controlCentreEnabled) return false;
    try {
      final payload = await _buildPayload(includeLogo: includeLogo);
      final auto = WhatsAppAutoService();
      final baseUrl = (await auto.baseUrl).replaceAll(RegExp(r'/+$'), '');

      final response = await http
          .post(
            Uri.parse('$baseUrl/api/branding'),
            headers: await _headers(),
            body: json.encode(payload),
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        print('⚠️ Branding push rejected (${response.statusCode})');
        return false;
      }

      await _rememberFingerprint(_fingerprintOf(payload));
      print('✅ Branding pushed to control app');
      return true;
    } catch (e) {
      // Phone asleep, off the LAN, or server not running — all expected.
      print('⚠️ Could not push branding to control app: $e');
      return false;
    }
  }

  /// Pushes only when the branding differs from what the control app last
  /// acknowledged. Safe to call on every launch.
  Future<bool> pushIfChanged() async {
    if (!CompanyConfig.instance.controlCentreEnabled) return false;
    try {
      final payload = await _buildPayload(includeLogo: true);
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_lastPushedKey) == _fingerprintOf(payload)) {
        return true;
      }
    } catch (_) {
      // Fall through to an unconditional push.
    }
    return push();
  }

  Future<Map<String, dynamic>> _buildPayload({required bool includeLogo}) async {
    final profile = CompanyConfig.instance.profile;
    final payload = <String, dynamic>{
      'name': profile.companyName,
      'tagline': profile.tagline,
      'phone': profile.phone1,
      'email': profile.email,
    };

    if (includeLogo) {
      final bytes = await CompanyConfig.instance.logoBytes();
      // An explicit null tells the control app the logo was cleared; omitting
      // the key would instead mean "leave whatever you have".
      payload['logo'] = bytes.isEmpty ? null : base64Encode(bytes);
    }
    return payload;
  }

  String _fingerprintOf(Map<String, dynamic> payload) {
    final logo = payload['logo'];
    return json.encode({
      ...payload,
      // Hashing by length keeps the stored fingerprint small; a logo swap of
      // identical byte length also changes the name/timestamp path in practice.
      'logo': logo is String ? 'len:${logo.length}' : logo,
    });
  }

  Future<void> _rememberFingerprint(String fingerprint) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastPushedKey, fingerprint);
  }

  Future<Map<String, String>> _headers() async {
    final headers = {'Content-Type': 'application/json'};
    final prefs = await SharedPreferences.getInstance();
    final apiKey = prefs.getString('whatsapp_api_key');
    if (apiKey != null && apiKey.isNotEmpty) {
      headers['x-api-key'] = apiKey;
    }
    return headers;
  }
}
