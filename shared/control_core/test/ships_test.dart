import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// That every control app is actually built and shipped.
///
/// `control_core` is the package all twelve share, so this is where the
/// question "does each one reach a customer" belongs.
///
/// It exists because of a failure nothing else could have caught. The Windows
/// matrix listed four control apps for months while twelve existed: the eight
/// added in #43 were written, analysed, tested and never named in the
/// workflow. Every release since produced a set of installers that looked
/// complete and shipped a third of the control centres. Nothing was red.
void main() {
  final root = Directory.current.path.endsWith('shared/control_core')
      ? Directory('../..')
      : Directory('.');

  final workflow =
      File('${root.path}/.github/workflows/build-windows.yml').readAsStringSync();

  /// A path as the workflow writes it: relative to the repository root.
  String repoPath(Directory d) =>
      d.path.substring(root.path.length).replaceFirst(RegExp(r'^[/\\]'), '');

  /// Every `<product>/control_app` that has Windows platform files.
  List<Directory> controlApps() => root
      .listSync()
      .whereType<Directory>()
      .map((d) => Directory('${d.path}/control_app'))
      .where((d) => File('${d.path}/pubspec.yaml').existsSync())
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  /// The BINARY_NAME CMake actually builds, which is what the installer needs.
  String binaryName(Directory app) {
    final cmake = File('${app.path}/windows/CMakeLists.txt');
    if (!cmake.existsSync()) return '';
    final match = RegExp(r'set\(BINARY_NAME\s+"([^"]+)"')
        .firstMatch(cmake.readAsStringSync());
    return match?.group(1) ?? '';
  }

  test('there are twelve control apps, one per product that syncs', () {
    // movie_box has no cloud replica, so it has nothing to control.
    expect(controlApps(), hasLength(12),
        reason: controlApps().map(repoPath).join(', '));
  });

  test('every control app is in the Windows build matrix', () {
    for (final app in controlApps()) {
      final path = repoPath(app);
      expect(workflow, contains('path: $path'),
          reason: '$path is built by nobody — it would never reach a customer');
    }
  });

  test('the matrix names the binary CMake actually produces', () {
    // Nine of the twelve have a BINARY_NAME that is not their pubspec name —
    // `campus_control`, not `campus_manager_control`. Guessing produces an
    // installer that builds clean, installs, and starts nothing.
    for (final app in controlApps()) {
      final path = repoPath(app);
      final exe = binaryName(app);
      expect(exe, isNotEmpty, reason: '$path has no BINARY_NAME');

      final entry = RegExp(
        'path: ${RegExp.escape(path)}\\s*\\n\\s*exe: ([^\\s]+)',
      ).firstMatch(workflow);
      expect(entry, isNotNull, reason: 'no matrix entry for $path');
      expect(entry!.group(1), exe,
          reason: '$path builds $exe, the matrix installs ${entry.group(1)}');
    }
  });

  test('every control app has Windows platform files checked in', () {
    // The workflow scaffolds a missing windows/ folder, which works and
    // produces a runner with Flutter's default icon and title rather than the
    // product's. A checked-in folder is the one that ships.
    for (final app in controlApps()) {
      expect(Directory('${app.path}/windows').existsSync(), isTrue,
          reason: '${app.path} would ship a scaffolded shell');
    }
  });
}
