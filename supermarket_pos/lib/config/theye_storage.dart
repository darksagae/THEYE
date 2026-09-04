import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:theye_pos/theye_pos.dart';

/// Where THEYE keeps everything for this company: the SQLite database, the
/// company profile, the logo, the product catalogue and any exports.
///
/// Windows is the shipping platform and the owner asked for a fixed, visible
/// folder — C:\Users\Public\Theye — so a client can back it up or point a
/// backup tool at it without hunting through AppData. Linux/macOS use ~/Theye
/// so the layout is identical on every machine.
class TheyeStorage {
  TheyeStorage._();

  static Directory? _root;

  static const String windowsRoot = r'C:\Users\Public\Theye';

  /// The configured root, created on first use.
  static Future<Directory> root() async {
    if (_root != null) return _root!;
    final dir = Directory(defaultRootPath());
    if (!await dir.exists()) await dir.create(recursive: true);
    _root = dir;
    return dir;
  }

  /// Point the root at a throwaway directory. **Tests must call this**: the
  /// default root is a fixed folder (`~/Theye`, `C:\Users\Public\Theye`) that
  /// holds the running shop's real database, and a test that opens
  /// [PosDatabase] without this would read and write the owner's live books.
  static void overrideRootForTesting(Directory dir) {
    _root = dir;
  }

  static String defaultRootPath() {
    if (Platform.isWindows) {
      final public = Platform.environment['PUBLIC'];
      return public == null || public.isEmpty
          ? windowsRoot
          : p.join(public, 'Theye');
    }
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return p.join(home, 'Theye');
  }

  /// A named sub-folder of the root, created on first use.
  static Future<Directory> sub(String name) async {
    final dir = Directory(p.join((await root()).path, name));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Company profile, logo and login image.
  static Future<Directory> company() => sub('company');

  /// Pictures of products, for the shared [PhotoStore].
  ///
  /// Under a folder of this till's own, because the five tills that shipped
  /// before the shared package share one `~/Theye` root: `product_1.jpg` names
  /// a different thing in each of them, and one `photos` folder between them
  /// would have them overwriting each other's pictures.
  static Future<Directory> photos() => sub(p.join('photos', 'supermarket_pos'));

  /// The SQLite database file.
  ///
  /// A guest session redirects this to a throwaway file in temp, so somebody
  /// working at a counter that is not theirs never opens the owner's records
  /// and the Excel companion — which reads the fixed path below — carries on
  /// pointing at the machine's own data untouched.
  static Future<String> databaseFile(String fileName) async {
    if (GuestSession.isActive) {
      return GuestSession.scratchDatabaseFile('SupermarketPos');
    }
    return p.join((await sub('data')).path, fileName);
  }

  /// Product catalogue CSV imports.
  static Future<Directory> catalogue() => sub('catalogue');

  /// Books and item-master CSVs the owner hands to somebody else.
  static Future<Directory> exports() => sub('exports');

  /// Earlier builds kept the database and company profile in the hidden
  /// application-support folder. Move them into the Theye folder once, so an
  /// existing shop does not lose its stock, sales and branding when it
  /// updates. Safe to call on every launch — it does nothing once moved.
  static Future<void> adoptLegacyData(String databaseFileName) async {
    Directory legacy;
    try {
      legacy = await getApplicationSupportDirectory();
    } catch (_) {
      return; // No legacy location on this platform — nothing to adopt.
    }
    if (!await legacy.exists()) return;

    final legacyDb = File(p.join(legacy.path, databaseFileName));
    final newDb = File(await databaseFile(databaseFileName));
    if (await legacyDb.exists() && !await newDb.exists()) {
      await legacyDb.rename(newDb.path);
    }

    final legacyCompany = Directory(p.join(legacy.path, 'company'));
    if (await legacyCompany.exists()) {
      final target = await company();
      for (final entity in legacyCompany.listSync()) {
        if (entity is! File) continue;
        final dest = File(p.join(target.path, p.basename(entity.path)));
        if (!await dest.exists()) await entity.rename(dest.path);
      }
    }

    final legacyCatalogue = Directory(p.join(legacy.path, 'catalogue'));
    if (await legacyCatalogue.exists()) {
      final target = await catalogue();
      for (final entity in legacyCatalogue.listSync()) {
        if (entity is! File) continue;
        final dest = File(p.join(target.path, p.basename(entity.path)));
        if (!await dest.exists()) await entity.rename(dest.path);
      }
    }
  }
}
