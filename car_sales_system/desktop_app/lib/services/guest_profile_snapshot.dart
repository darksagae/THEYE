import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Protects this machine's own profile fields from a guest sign-in.
///
/// Car sales keeps the signed-in person's display name, email, phone and
/// photo in SharedPreferences -- `_buildUserInfo` in `home_screen.dart` reads
/// them straight off disk -- rather than in an in-memory session object,
/// which is what the other four products' `GuestSession` (`package:
/// theye_pos/cloud.dart`) assumes, per its own doc comment, and is exactly
/// why it does not snapshot anything itself. Left alone, a visitor's sign-in
/// would show them the host's own name and photo, and a visitor who opened
/// "Edit profile" would overwrite the host's with their own -- permanently,
/// since a normal sign-out clears only `current_user`, never these.
///
/// Ported from
/// `cars_system/sales_system/lib/services/guest_session_service.dart`, which
/// snapshots the same fields for the same reason.
class GuestProfileSnapshot {
  GuestProfileSnapshot._();

  static const _keys = <String>[
    'user_profile_name',
    'user_profile_email',
    'user_profile_phone',
    'user_profile_image_path',
  ];
  static const _snapshotKey = 'guest_profile_snapshot';

  /// Saves this machine's own profile fields, then clears them so a visitor
  /// starts from a blank profile rather than the host's.
  ///
  /// Never overwrites an existing snapshot: one already on disk means a
  /// previous guest session was interrupted, and it holds the real owner's
  /// values, not a guest's.
  static Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey(_snapshotKey)) {
      final snapshot = {for (final k in _keys) k: prefs.getString(k)};
      await prefs.setString(_snapshotKey, jsonEncode(snapshot));
    }
    for (final k in _keys) {
      await prefs.remove(k);
    }
  }

  /// Puts the machine owner's own profile fields back.
  ///
  /// Safe to call whether or not [save] ran: a session that was never a
  /// guest's leaves no snapshot, and this does nothing.
  static Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_snapshotKey);
    if (raw == null) return;

    try {
      final snapshot = jsonDecode(raw) as Map<String, dynamic>;
      for (final key in _keys) {
        final value = snapshot[key];
        if (value is String) {
          await prefs.setString(key, value);
        } else {
          await prefs.remove(key);
        }
      }
    } catch (_) {
      // A corrupt snapshot must not strand the machine in a guest's
      // identity: clear the keys the guest could have written and carry on.
      for (final key in _keys) {
        await prefs.remove(key);
      }
    }
    await prefs.remove(_snapshotKey);
  }

  /// Whether an interrupted guest session left a snapshot behind -- the app
  /// was closed, or it crashed, before the visitor signed out. Checked once
  /// at startup, in `main.dart`.
  static Future<bool> hasPending() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_snapshotKey);
  }
}
