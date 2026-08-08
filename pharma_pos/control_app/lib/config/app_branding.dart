import 'package:shared_preferences/shared_preferences.dart';

/// Control-center branding + connection settings. The company name mirrors
/// what the owner entered in the main app's setup wizard; the server URL is
/// the per-client cloud portal 7VoidLabs provisions with their database.
class AppBranding {
  static String companyName = 'My Company';
  static String serverUrl = 'https://accesstheye.7void.uk';
  static String clientToken = '';
  // The client's own Neon Postgres connection string — the control center reads
  // the live till data straight from it. This is the access secret; the owner
  // copies it from the main app's Settings → Cloud sync.
  static String neonUrl = '';

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    companyName = prefs.getString('company_name') ?? 'My Company';
    serverUrl = prefs.getString('server_url') ?? 'https://accesstheye.7void.uk';
    clientToken = prefs.getString('client_token') ?? '';
    neonUrl = prefs.getString('neon_url') ?? '';
  }

  static Future<void> save({
    String? name,
    String? url,
    String? token,
    String? neon,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (name != null) {
      companyName = name;
      await prefs.setString('company_name', name);
    }
    if (url != null) {
      serverUrl = url;
      await prefs.setString('server_url', url);
    }
    if (token != null) {
      clientToken = token;
      await prefs.setString('client_token', token);
    }
    if (neon != null) {
      neonUrl = neon;
      await prefs.setString('neon_url', neon);
    }
  }
}
