import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_pos/cloud.dart';

import '../config/cloud_api_config.dart';
import '../database/database_helper.dart';
import '../services/company/company_config.dart';
import '../services/pairing_service.dart';
import 'cloud_tables.dart';

/// Joins this product to the estate's sync.
///
/// The other twelve read their portal address, token and machine id straight
/// off `PosConfig`. Car sales predates that: it keeps the same three facts
/// under its own names — `CloudApiConfig.baseUrl`, a bearer in
/// SharedPreferences, and the pairing service's device id — so this is the
/// adapter between them, not a second configuration.
///
/// Both of those are read **once at startup** and held. `CloudSync.configure`
/// takes synchronous getters, and the two sources here are async; resolving
/// them per push would mean a SharedPreferences read on every table of every
/// sync, and resolving them lazily would mean the first push after a fresh
/// pairing going out unauthenticated.
class CloudUplink {
  CloudUplink._();

  static String _machineId = '';
  static String _token = '';

  /// Call after `CompanyConfig.load()` and before the first sync.
  static Future<void> attach() async {
    final prefs = await SharedPreferences.getInstance();
    _machineId = await PairingService().getOrCreateDeviceId();
    _token = prefs.getString('cloud_auth_token') ?? '';

    CloudSync.configure(
      database: () => DatabaseHelper.instance.database,
      tables: cloudTables,
      portalUrl: () => CloudApiConfig.baseUrl,
      token: () => _token,
      machineId: () => _machineId,
      // Offline-only companies never push. `hasOwnCloud` is the same switch
      // that already decides whether the pairing and command services start.
      enabled: () => CompanyConfig.instance.profile.hasOwnCloud,
      // "main", because this product has no branch concept to read one from.
      // `branchCode` exists on BankInfo — it is a bank's sort code, not a
      // site — and CompanyProfile has nothing site-shaped at all. That is the
      // same default /api/sync/bind-machine applies when a till sends none,
      // so a single-office dealership syncs correctly today and a second
      // office is a field to add rather than a shape to change.
      siteId: () => 'main',
    );
  }

  /// Picks up a token minted after startup — a first pairing, or a re-bind.
  ///
  /// Without this the machine keeps pushing with whatever it held when the app
  /// opened, which for a freshly paired machine is nothing at all, and every
  /// push is refused until somebody restarts it.
  static Future<void> refreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('cloud_auth_token') ?? '';
  }
}
