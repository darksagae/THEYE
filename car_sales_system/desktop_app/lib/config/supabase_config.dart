import '../services/company/company_config.dart';

/// Per-company cloud credentials. No dealer's keys are ever shipped in this
/// repo: every company gets its own cloud project, entered in the setup
/// wizard or provisioned by 7VoidLabs when "online" / "both" mode is selected.
class SupabaseConfig {
  static String get projectId => CompanyConfig.instance.profile.cloudProjectId;
  static String get anonKey => CompanyConfig.instance.profile.cloudAnonKey;
  static String get url =>
      projectId.isEmpty ? '' : 'https://$projectId.supabase.co';

  static bool get isConfigured => projectId.isNotEmpty && anonKey.isNotEmpty;
}
