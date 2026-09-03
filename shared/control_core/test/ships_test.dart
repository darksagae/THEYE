import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// That every app the build workflows promise is actually buildable.
///
/// `control_core` is the package all twelve control apps share, so the
/// question "does each one reach a customer" belongs here.
///
/// It exists because of three failures, each of which looked like success:
///
///  * the Windows matrix listed four control apps for months while twelve
///    existed, so every release shipped a third of them and nothing was red;
///  * `car_sales_system/mobile_app` had a `windows/` folder holding nothing
///    but committed plugin symlinks, so the scaffold step skipped it and the
///    build died -- and the guard here asked the same wrong question, whether
///    the *directory* was present rather than the *project*;
///  * a publish step went green across 26 jobs having uploaded nothing,
///    because one of its four secrets was empty.
///
/// The through-line is that a thing can be absent and still look fine. So
/// these read the catalogue and check it against the filesystem, rather than
/// checking the catalogue against itself.
void main() {
  final root = Directory.current.path.endsWith('shared/control_core')
      ? Directory('../..')
      : Directory('.');

  final windows =
      File('${root.path}/.github/workflows/build-windows.yml').readAsStringSync();
  final linux =
      File('${root.path}/.github/workflows/build-linux.yml').readAsStringSync();

  /// The one list both workflows build from.
  ///
  /// This used to be written out twice, once per workflow, and a test here
  /// checked the two copies still agreed. They are one copy now, so there is
  /// nothing left to disagree -- but everything below still has to hold.
  List<Map<String, dynamic>> apps() {
    final f = File('${root.path}/.github/apps.json');
    final decoded = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    return (decoded['apps'] as List).cast<Map<String, dynamic>>();
  }

  /// A path as the catalogue writes it: relative to the repository root.
  String repoPath(Directory d) =>
      d.path.substring(root.path.length).replaceFirst(RegExp(r'^[/\\]'), '');

  /// Every `<product>/control_app` that is a Flutter package.
  List<Directory> controlApps() => root
      .listSync()
      .whereType<Directory>()
      .map((d) => Directory('${d.path}/control_app'))
      .where((d) => File('${d.path}/pubspec.yaml').existsSync())
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  /// The BINARY_NAME CMake actually builds for a platform, which is what the
  /// packaging step needs. Empty when there is no project to read it from.
  String binaryName(String path, String platform) {
    final cmake = File('${root.path}/$path/$platform/CMakeLists.txt');
    if (!cmake.existsSync()) return '';
    final match = RegExp(r'set\(BINARY_NAME\s+"([^"]+)"')
        .firstMatch(cmake.readAsStringSync());
    return match?.group(1) ?? '';
  }

  test('the catalogue parses and is not empty', () {
    // A parse that silently yielded nothing would make every test below pass
    // vacuously, which is the one failure a catalogue guard cannot afford.
    expect(apps(), hasLength(greaterThanOrEqualTo(25)),
        reason: 'read ${apps().length} apps out of .github/apps.json');
  });

  test('there are twelve control apps, one per product that syncs', () {
    // movie_box has no cloud replica, so it has nothing to control.
    expect(controlApps(), hasLength(12),
        reason: controlApps().map(repoPath).join(', '));
  });

  test('every control app is in the catalogue', () {
    final paths = apps().map((a) => a['path']).toSet();
    for (final app in controlApps()) {
      expect(paths, contains(repoPath(app)),
          reason: '${repoPath(app)} is built by nobody — '
              'it would never reach a customer');
    }
  });

  test('every app in the catalogue is a Flutter package', () {
    for (final a in apps()) {
      expect(File('${root.path}/${a['path']}/pubspec.yaml').existsSync(), isTrue,
          reason: 'the catalogue builds ${a['path']}, which is not a package');
    }
  });

  test('every app has a real project for both platforms', () {
    // Not `Directory(...).exists` — that is what let car_sales_system/mobile_app
    // through, where the folder held only committed ephemeral symlinks. The
    // workflows' scaffold steps test the same file, so all three agree about
    // what "missing" means.
    for (final a in apps()) {
      for (final platform in ['windows', 'linux']) {
        expect(
            File('${root.path}/${a['path']}/$platform/CMakeLists.txt')
                .existsSync(),
            isTrue,
            reason: '${a['path']} has no $platform/CMakeLists.txt — '
                '`flutter build $platform` there has nothing to build');
      }
    }
  });

  test('the catalogue names the binary CMake actually produces', () {
    // `exe` is the BINARY_NAME, not the pubspec name. Eight of the twelve
    // control apps differ — `campus_control`, not `campus_manager_control` —
    // and a wrong one builds clean, installs, and starts nothing. The Windows
    // installer and the AppImage's AppRun both point at this name.
    for (final a in apps()) {
      for (final platform in ['windows', 'linux']) {
        expect(binaryName(a['path'], platform), a['exe'],
            reason: '${a['path']} builds '
                '"${binaryName(a['path'], platform)}" on $platform, '
                'the catalogue packages "${a['exe']}"');
      }
    }
  });

  test('both workflows build from the catalogue, not their own list', () {
    // The duplication this file used to police: two hand-written matrices
    // that had to be kept in step. If one grows its own `include:` list again
    // the drift comes back, and so does the failure mode.
    for (final w in [windows, linux]) {
      expect(w, contains('.github/scripts/pick_apps.py'),
          reason: 'a workflow no longer chooses from the catalogue');
      expect(w, contains('fromJSON(needs.choose.outputs.matrix)'),
          reason: 'a workflow no longer takes its matrix from `choose`');
    }
  });

  test('publishing to the download bucket is restricted to main', () {
    // These steps overwrite what customers download. Dispatching a workflow on
    // a branch is a normal thing to do while working on it, and without the
    // `if:` that would put an untested build in front of every buyer with no
    // announcement and no rollback.
    for (final entry in {'windows': windows, 'linux': linux}.entries) {
      final publish = RegExp(
        r'- name: Publish to the download bucket\s*\n\s+if: ([^\n]+)',
      ).firstMatch(entry.value);
      expect(publish, isNotNull,
          reason: 'the ${entry.key} publish step is gone — '
              'builds would go stale again');
      expect(publish!.group(1)!.trim(), "github.ref == 'refs/heads/main'",
          reason: 'the ${entry.key} publish step would run off main');
    }
  });

  test('the workflows only scaffold when the project is really absent', () {
    expect(windows, contains('Test-Path "windows/CMakeLists.txt"'),
        reason: 'the Windows scaffold step must test the project, not the folder');
    expect(linux, contains('if [ ! -f linux/CMakeLists.txt ]'),
        reason: 'the Linux scaffold step must test the project, not the folder');
  });
}
