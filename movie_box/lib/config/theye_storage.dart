import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where Movie Box keeps the operator's data.
///
/// This is a platform-aware fork of the POS products' `theye_storage.dart`,
/// and the fork is the point. Those products put everything in a deliberately
/// *visible* folder — `%PUBLIC%\Theye` on Windows, `~/Theye` elsewhere — so a
/// shopkeeper can find and back up their own database without being walked
/// through hidden AppData paths. That is the right call on a till.
///
/// It is not available on a phone or a television. Android and iOS are
/// sandboxed: an app cannot write outside its own container, and attempting to
/// is a runtime failure, not a permissions prompt. So mobile and TV use
/// [getApplicationDocumentsDirectory] and desktop keeps the visible folder.
class TheyeStorage {
  TheyeStorage._();

  static Directory? _rootCache;

  static bool get _isSandboxed => Platform.isAndroid || Platform.isIOS;

  /// Root of all Movie Box data for this install.
  static Future<Directory> root() async {
    final cached = _rootCache;
    if (cached != null) return cached;

    Directory dir;
    if (_isSandboxed) {
      dir = await getApplicationDocumentsDirectory();
    } else {
      final base = Platform.isWindows
          ? (Platform.environment['PUBLIC'] ??
                Platform.environment['USERPROFILE'] ??
                Directory.systemTemp.path)
          : (Platform.environment['HOME'] ?? Directory.systemTemp.path);
      dir = Directory(p.join(base, 'Theye', 'MovieBox'));
    }

    if (!await dir.exists()) await dir.create(recursive: true);
    _rootCache = dir;
    return dir;
  }

  static Future<Directory> _sub(String name) async {
    final dir = Directory(p.join((await root()).path, name));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Operator branding — logo, profile JSON.
  static Future<Directory> companyDir() => _sub('company');

  /// The SQLite database lives here.
  static Future<Directory> dataDir() => _sub('data');

  /// Poster and backdrop artwork the operator has imported.
  static Future<Directory> artworkDir() => _sub('artwork');

  /// Absolute path for a database file.
  static Future<String> databaseFile(String name) async =>
      p.join((await dataDir()).path, name);
}
