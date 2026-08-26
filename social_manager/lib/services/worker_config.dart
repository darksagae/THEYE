import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:theye_pos/theye_pos.dart';

/// Where this install's worker lives, and the token that proves it may talk
/// to it.
///
/// **Deliberately a file rather than a row in `social.db`.**
///
/// The database holds the operator's whole publishing history and is the thing
/// they are told to back up, copy onto a memory stick and hand to whoever
/// takes over. A credential in there travels with every one of those copies.
/// There is also a test in `test/widget_test.dart` asserting no column in this
/// schema is named after a token, and it exists to stop exactly the drift that
/// putting one here would begin.
///
/// This is not encryption and does not pretend to be. It is the same shape as
/// the TMDB key in `movie_box`: a credential the operator supplies, kept where
/// backing up the data does not copy it, on a machine they control. The
/// platform tokens — the ones that could actually post something — never reach
/// this machine at all; they live in the worker's own D1.
class WorkerConfig {
  const WorkerConfig({this.baseUrl = '', this.installToken = ''});

  final String baseUrl;
  final String installToken;

  /// True when there is enough here to try. Not a claim that it works — the
  /// Worker screen asks the worker itself for that.
  bool get isConfigured => baseUrl.trim().isNotEmpty && installToken.trim().isNotEmpty;

  static Future<File> _file() async =>
      File(p.join((await TheyeStorage.root()).path, 'worker.json'));

  /// Overridden by tests, which must not write into a real install's folder.
  static String? debugPath;

  static Future<WorkerConfig> load() async {
    try {
      final file = debugPath == null ? await _file() : File(debugPath!);
      if (!await file.exists()) return const WorkerConfig();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return const WorkerConfig();
      return WorkerConfig(
        baseUrl: (decoded['baseUrl'] ?? '') as String,
        installToken: (decoded['installToken'] ?? '') as String,
      );
    } catch (_) {
      // A corrupt file means "not configured", never a crash on startup. The
      // Worker screen is where it gets fixed.
      return const WorkerConfig();
    }
  }

  Future<void> save() async {
    final file = debugPath == null ? await _file() : File(debugPath!);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'baseUrl': baseUrl.trim(),
        'installToken': installToken.trim(),
      }),
    );
    // Owner-only where the platform has such a notion. Best effort: it is a
    // small improvement on a shared machine and no loss anywhere else.
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', ['600', file.path]);
      } catch (_) {}
    }
  }
}
