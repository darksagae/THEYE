import 'package:shared_preferences/shared_preferences.dart';

/// Company branding for the control-center app. The name is entered on first
/// run (or synced from the desktop's company profile) instead of being
/// hardcoded to any one business.
class AppBranding {
  static String _companyName = 'My Company';
  static String get companyName => _companyName;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _companyName = prefs.getString('company_name') ?? 'My Company';
  }

  static Future<void> setCompanyName(String name) async {
    _companyName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('company_name', name);
  }
}
