import 'dart:io';

import 'package:path/path.dart' as p;

/// Somebody working at a machine that is not theirs.
///
/// A guest gets the *whole* product — same screens, same services, same
/// schema — pointed at a throwaway database seeded from their own cloud
/// records. The machine's real database is never opened, which is what makes
/// "without disturbing the owner's data" a fact about the file path rather
/// than a promise about careful code. The Excel companion is safe for the same
/// reason: it reads the fixed `%PUBLIC%\Theye\<Product>\data` path, and a guest
/// session is never there.
///
/// Ported from `cars_system/sales_system/lib/services/guest_session_service.dart`,
/// which has been carrying this in production. Two things are deliberately
/// simpler here.
///
/// The reference snapshots five SharedPreferences keys — the machine owner's
/// name, email, photo — because its app keeps the signed-in identity on disk.
/// THEYE keeps it in [Session], in memory, and `theye_pos` touches
/// SharedPreferences nowhere at all. So there is nothing to put back: ending a
/// guest session is deleting a file and clearing an object.
///
/// That also settles how an *interrupted* session is detected. The reference
/// needs a snapshot key on disk to know one happened; here the leftover scratch
/// file is itself the evidence, and [discardIfInterrupted] removes it at
/// startup.
///
/// What a guest deliberately does **not** do, following the reference: bind
/// this machine to their account, or leave a password behind in the local
/// `staff` table. A guest leaves nothing.
class GuestSession {
  GuestSession._();

  static String? _username;
  static String? _product;

  /// Whether the app is currently pointed at a guest's scratch database.
  static bool get isActive => _username != null;

  /// Who is visiting, for a banner that says so. Null when nobody is.
  static String? get username => _username;

  /// Where a guest's database lives: the system temp directory, which is
  /// swept by the operating system and is nowhere near the owner's data.
  ///
  /// Named per product so two THEYE products open on one machine cannot land
  /// on the same file.
  static String scratchDatabaseFile(String product) =>
      p.join(Directory.systemTemp.path, 'theye_guest_$product.db');

  /// Begins a guest session.
  ///
  /// [seed] is given the fresh, empty database to fill from the cloud. It runs
  /// inside the session so that a failure to reach the portal ends the session
  /// rather than leaving the app pointed at an empty scratch file wondering
  /// where everybody's records went.
  static Future<void> start({
    required String username,
    required String product,
    required Future<void> Function() seed,
  }) async {
    _username = username;
    _product = product;
    await _deleteScratch(product);
    try {
      await seed();
    } catch (_) {
      await end();
      rethrow;
    }
  }

  /// Ends the session and takes the scratch database with it.
  static Future<void> end() async {
    final product = _product;
    _username = null;
    _product = null;
    if (product != null) await _deleteScratch(product);
  }

  /// Clears a scratch database left by a session that was never signed out
  /// of — the app was closed, or it crashed.
  ///
  /// Safe to call on every launch, and it should be: a guest's records sitting
  /// in temp for the machine's owner to find later is the thing this whole
  /// arrangement exists to avoid.
  static Future<void> discardIfInterrupted(String product) async {
    if (isActive) return;
    await _deleteScratch(product);
  }

  /// SQLite writes beside its database; a half-deleted set is worse than none.
  static Future<void> _deleteScratch(String product) async {
    final base = scratchDatabaseFile(product);
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final file = File('$base$suffix');
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {
        // A locked file on Windows, most likely. The next start deletes it
        // before opening, so this is not worth failing a sign-out over.
      }
    }
  }
}
