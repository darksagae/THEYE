import '../services/company/company_config.dart';

/// Per-company cloud API. There is no shared 7Void host.
///
/// Offline-only companies get an empty URL — no HTTP/WebSocket calls.
/// Online / both use the URL stored on that company's setup profile
/// (and optionally `-DCLOUD_API_URL=` at compile time for that build).
class CloudApiConfig {
  static String get baseUrl {
    final profile = CompanyConfig.instance.profile;
    if (!profile.usesCloud) return '';

    final fromProfile = profile.cloudApiUrl.trim();
    if (fromProfile.isNotEmpty) return fromProfile;

    const compiled = String.fromEnvironment('CLOUD_API_URL');
    if (compiled.trim().isNotEmpty) return compiled.trim();

    return '';
  }

  static bool get isConfigured => baseUrl.isNotEmpty;
}
