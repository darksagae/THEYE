import 'dart:io';

import 'package:path/path.dart' as p;

import 'guest_session.dart';

/// Where a THEYE product keeps a company's data.
///
/// Deliberately a **visible** folder — `%PUBLIC%\Theye\<Product>` on Windows,
/// `~/Theye/<Product>` elsewhere — rather than AppData or an app-support
/// directory. A shopkeeper who wants to back up or hand over their own database
/// should be able to find it without being talked through a hidden path.
///
/// Desktop only, which is all the POS products target. A product that also
/// ships on phones or televisions needs a sandbox-aware variant; see
/// `movie_box/lib/config/theye_storage.dart`.
class TheyeStorage {
  TheyeStorage._();

  static String? _productName;
  static Directory? _rootCache;

  /// Call once at startup with the product's folder name, e.g. 'SchoolManager'.
  static void configure(String productName) {
    _productName = productName;
    _rootCache = null;
  }

  static Future<Directory> root() async {
    final cached = _rootCache;
    if (cached != null) return cached;

    final product = _productName;
    if (product == null) {
      throw StateError(
        'TheyeStorage.configure() was never called. Each product must name its '
        'own folder, or two products would share one database.',
      );
    }

    final base = Platform.isWindows
        ? (Platform.environment['PUBLIC'] ??
              Platform.environment['USERPROFILE'] ??
              Directory.systemTemp.path)
        : (Platform.environment['HOME'] ?? Directory.systemTemp.path);

    final dir = Directory(p.join(base, 'Theye', product));
    if (!await dir.exists()) await dir.create(recursive: true);
    return _rootCache = dir;
  }

  static Future<Directory> _sub(String name) async {
    final dir = Directory(p.join((await root()).path, name));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Company branding — logo, login image, profile JSON.
  static Future<Directory> companyDir() => _sub('company');

  /// The SQLite database.
  static Future<Directory> dataDir() => _sub('data');

  /// Documents the product generates for the company to keep or hand out —
  /// report cards, owner statements, exported ledgers.
  ///
  /// Separate from [dataDir] on purpose: this folder is meant to be opened,
  /// printed and emailed by staff, while `data/` holds files nobody should be
  /// touching by hand.
  static Future<Directory> reportsDir() => _sub('reports');

  /// The database this product should open.
  ///
  /// One place, so a guest session redirects every product that goes through
  /// here without any of them knowing about it. The company folder is not
  /// redirected: a guest is a colleague from the same company, so the logo,
  /// the profile and the branding are theirs already — it is only the records
  /// that must not be the machine owner's.
  static Future<String> databaseFile(String name) async {
    if (GuestSession.isActive) {
      return GuestSession.scratchDatabaseFile(_productName ?? 'theye');
    }
    return p.join((await dataDir()).path, name);
  }
}
