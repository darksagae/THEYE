import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite_common/sqlite_api.dart';

import 'cloud_sync.dart';
import 'guest_session.dart';

/// Signing in at a counter that is not yours.
///
/// This is the door guest mode never had. `GuestSession` and its scratch
/// database were written and tested; nothing called `start()`, so the whole
/// arrangement was unreachable — the machinery for working at somebody else's
/// machine existed and there was no way in.
///
/// What happens, in order, and why each step is where it is:
///
///  1. **The portal checks the password, not this machine.** A guest is not in
///     the host's `staff` table and must never be added to it — the whole
///     point is that they leave nothing behind.
///  2. **The scratch database is opened before anything is fetched**, so a
///     schema failure surfaces here rather than three screens later.
///  3. **The pull names the guest's own site.** The pull route defaults to the
///     *caller's* machine, which for a guest is the borrowed one; left to
///     default, a guest would be seeded with the host's takings, which is the
///     exact thing this exists to prevent.
///
/// The host's own database is never opened. That is a fact about the file path
/// — `TheyeStorage.databaseFile()` returns the scratch file while a guest is
/// active — rather than a promise about careful code.
class GuestSignIn {
  GuestSignIn._();

  /// What a caller needs to know afterwards.
  static const wrongDetails = 'Those details do not match a cloud account';

  /// Signs somebody in as a guest, or returns why not.
  ///
  /// [openScratch] is given the empty scratch database to create this
  /// product's schema in — the same function a first run uses. [product] names
  /// the scratch file, so two THEYE products open on one machine cannot land
  /// on the same one.
  /// [portalUrl] is passed in rather than read from a global, and that is the
  /// whole reason this works in more than half the estate. It used to read
  /// `PosConfig.instance.profile.portalUrl` from *this* package — but
  /// `agri_pos`, `pharma_pos`, `supermarket_pos`, `produce_system` and
  /// `car_sales_system` each define their own `PosConfig`, configure that one,
  /// and leave this package's unset. The visitor button would have appeared on
  /// all five, and every press would have answered "this computer is not
  /// linked to a cloud portal" — a plausible sentence, permanently wrong, on a
  /// machine that was linked.
  static Future<String?> begin({
    required String username,
    required String password,
    required String product,
    required String portalUrl,
    required Future<Database> Function() openScratch,
  }) async {
    final portal = portalUrl.trim();
    if (portal.isEmpty) {
      // A machine that has never been linked has no portal to ask, and
      // guessing an address would be worse than saying so.
      return 'This computer is not linked to a cloud portal, so it cannot '
          'sign in visitors.';
    }

    final Map<String, dynamic> answer;
    try {
      final res = await http
          .post(
            Uri.parse('$portal/api/control/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'username': username, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401 || res.statusCode == 404) return wrongDetails;
      if (res.statusCode != 200) {
        final body = jsonDecode(res.body);
        return body is Map && body['error'] is String
            ? body['error'] as String
            : 'The portal refused the sign-in (${res.statusCode})';
      }
      answer = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return 'Could not reach the cloud portal. A visitor needs the internet; '
          'their records are not on this computer.';
    }

    final token = answer['token'] as String? ?? '';
    if (token.isEmpty) return wrongDetails;
    final home = (answer['site'] as String?)?.trim();

    try {
      await GuestSession.start(
        username: username,
        product: product,
        seed: () async {
          // Opening first means a schema failure is reported here, against the
          // sign-in button, rather than as an empty screen later on.
          await openScratch();
          final error = await CloudSync.instance.pullAsGuest(
            token: token,
            site: (home == null || home.isEmpty) ? 'main' : home,
          );
          if (error != null) throw Exception(error);
        },
      );
    } catch (e) {
      // GuestSession.start ends the session itself when the seed throws, so
      // the scratch file is already gone and the host's database is untouched.
      return 'Could not fetch your records: ${e.toString().replaceAll('Exception: ', '')}';
    }
    return null;
  }
}
