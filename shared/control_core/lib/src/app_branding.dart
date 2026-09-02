import 'package:shared_preferences/shared_preferences.dart';

/// Control-center branding + connection settings. The company name mirrors
/// what the owner entered in the main app's setup wizard; the server URL is
/// the per-client cloud portal 7VoidLabs provisions with their database.
class AppBranding {
  static String companyName = 'My Company';
  static String serverUrl = 'https://portal.theye.7void.uk';
  static String clientToken = '';

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    companyName = prefs.getString('company_name') ?? 'My Company';
    serverUrl = prefs.getString('server_url') ?? 'https://portal.theye.7void.uk';
    clientToken = prefs.getString('client_token') ?? '';
  }

  static Future<void> save({
    String? name,
    String? url,
    String? token,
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
  }
}
