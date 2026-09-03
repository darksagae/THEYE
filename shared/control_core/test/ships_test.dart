import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// That every app the Windows matrix promises is actually buildable.
///
/// `control_core` is the package all twelve control apps share, so the
/// question "does each one reach a customer" belongs here. The matrix carries
/// more than the control apps, and the checks below now walk all of it,
/// because the two failures this file exists to prevent were both in rows
/// nobody was looking at.
///
/// The first: the matrix listed four control apps for months while twelve
/// existed. The eight added in #43 were written, analysed, tested and never
/// named in the workflow. Every release since produced a set of installers
/// that looked complete and shipped a third of the control centres.
///
/// The second: `car_sales_system/mobile_app` had a `windows/` folder holding
/// nothing but five committed `.plugin_symlinks` — no CMakeLists, no runner.
/// The workflow scaffolds a *missing* folder, so it skipped this one and the
/// build died on "No Windows desktop project configured". The guard here
/// asked the same wrong question, `Directory('windows').existsSync()`, and so
/// agreed with it. A folder is not a project; the CMakeLists is.
void main() {
  final root = Directory.current.path.endsWith('shared/control_core')
      ? Directory('../..')
      : Directory('.');

  final workflow =
      File('${root.path}/.github/workflows/build-windows.yml').readAsStringSync();
  final linuxWorkflow =
      File('${root.path}/.github/workflows/build-linux.yml').readAsStringSync();

  /// A path as the workflow writes it: relative to the repository root.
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

  /// Every app in a build matrix, as `path` -> declared `exe`.
  ///
  /// Only the matrix rows: `path:` also appears under `upload-artifact`, but
  /// those interpolate `${{ matrix.path }}` and so are the ones carrying a
  /// `$`.
  Map<String, String> appsIn(String yaml) {
    final entries = <String, String>{};
    final rows = RegExp(
      r'^\s+- name: \S+\s*\n\s+path: ([^\s$]+)\s*\n\s+exe: (\S+)',
      multiLine: true,
    );
    for (final m in rows.allMatches(yaml)) {
      entries[m.group(1)!] = m.group(2)!;
    }
    return entries;
  }

  Map<String, String> matrixApps() => appsIn(workflow);
  Map<String, String> linuxApps() => appsIn(linuxWorkflow);

  /// The BINARY_NAME CMake actually builds, which is what the packaging step
  /// needs. Empty when there is no project for that platform to read it from.
  String binaryName(String path, String platform) {
    final cmake = File('${root.path}/$path/$platform/CMakeLists.txt');
    if (!cmake.existsSync()) return '';
    final match = RegExp(r'set\(BINARY_NAME\s+"([^"]+)"')
        .firstMatch(cmake.readAsStringSync());
    return match?.group(1) ?? '';
  }

  test('the Windows matrix parses', () {
    // If this drops to nothing the rest of the file passes vacuously, which
    // is the failure mode a matrix guard can least afford.
    expect(matrixApps(), hasLength(greaterThanOrEqualTo(25)),
        reason: 'parsed ${matrixApps().length} rows out of build-windows.yml');
  });

  test('there are twelve control apps, one per product that syncs', () {
    // movie_box has no cloud replica, so it has nothing to control.
    expect(controlApps(), hasLength(12),
        reason: controlApps().map(repoPath).join(', '));
  });

  test('every control app is in the Windows build matrix', () {
    for (final app in controlApps()) {
      expect(matrixApps().keys, contains(repoPath(app)),
          reason: '${repoPath(app)} is built by nobody — '
              'it would never reach a customer');
    }
  });

  test('every app in the matrix is a Flutter package', () {
    matrixApps().forEach((path, _) {
      expect(File('${root.path}/$path/pubspec.yaml').existsSync(), isTrue,
          reason: 'the matrix builds $path, which is not a package');
    });
  });

  test('every app in the matrix has a real Windows project', () {
    // Not `Directory('windows').exists` — that is what let
    // car_sales_system/mobile_app through, where the folder held only
    // committed ephemeral symlinks. The workflow's scaffold step tests the
    // same file, so the two agree about what "missing" means.
    matrixApps().forEach((path, _) {
      expect(
          File('${root.path}/$path/windows/CMakeLists.txt').existsSync(), isTrue,
          reason: '$path has no windows/CMakeLists.txt — '
              '`flutter build windows` there fails with '
              '"No Windows desktop project configured"');
    });
  });

  test('the matrix names the binary CMake actually produces', () {
    // `exe` is the BINARY_NAME, not the pubspec name. Nine of the twelve
    // control apps differ — `campus_control`, not `campus_manager_control` —
    // and a wrong one builds clean, installs, and starts nothing.
    matrixApps().forEach((path, exe) {
      expect(binaryName(path, 'windows'), exe,
          reason: '$path builds "${binaryName(path, 'windows')}", '
              'the matrix installs "$exe"');
    });
  });

  // ---- the Linux matrix ----------------------------------------------------
  //
  // Added once the Linux build was proven end to end on a real machine: the
  // bundle builds, the AppImage packs without FUSE, and AppRun inside it
  // resolves to a real executable with no unresolved libraries. These hold
  // the two platforms to each other from here on.

  test('the Linux matrix parses', () {
    expect(linuxApps(), hasLength(greaterThanOrEqualTo(25)),
        reason: 'parsed ${linuxApps().length} rows out of build-linux.yml');
  });

  test('Windows and Linux build the same set of apps', () {
    // An app added to one matrix and not the other ships on one platform and
    // silently not the other, which is this file's whole subject.
    final onlyWindows = matrixApps().keys.toSet().difference(linuxApps().keys.toSet());
    final onlyLinux = linuxApps().keys.toSet().difference(matrixApps().keys.toSet());
    expect(onlyWindows, isEmpty, reason: 'built for Windows only: $onlyWindows');
    expect(onlyLinux, isEmpty, reason: 'built for Linux only: $onlyLinux');
  });

  test('every app in the Linux matrix has a real Linux project', () {
    linuxApps().forEach((path, _) {
      expect(File('${root.path}/$path/linux/CMakeLists.txt').existsSync(), isTrue,
          reason: '$path has no linux/CMakeLists.txt — '
              '`flutter build linux` there has nothing to build');
    });
  });

  test('the Linux matrix names the binary CMake actually produces', () {
    // The AppImage's AppRun execs this name. A wrong one packs cleanly and
    // produces a file that is executable, downloads, and starts nothing.
    linuxApps().forEach((path, exe) {
      expect(binaryName(path, 'linux'), exe,
          reason: '$path builds "${binaryName(path, 'linux')}", '
              'the matrix packages "$exe"');
    });
  });

  test('publishing Linux builds is restricted to main', () {
    final publish = RegExp(
      r'- name: Publish to the download bucket\s*\n\s+if: ([^\n]+)',
    ).firstMatch(linuxWorkflow);
    expect(publish, isNotNull,
        reason: 'the Linux publish step is gone -- builds would go stale');
    expect(publish!.group(1)!.trim(), "github.ref == 'refs/heads/main'",
        reason: 'the Linux publish step would run off main');
  });

  test('publishing to the download bucket is restricted to main', () {
    // This step overwrites the files customers download from
    // theye.7void.uk. Dispatching the workflow on a branch is a normal thing
    // to do while working on it, and without this guard doing so would put an
    // untested build in front of every buyer with no announcement and no
    // rollback. The `if:` is the whole safety property, so it is asserted
    // rather than trusted.
    final publish = RegExp(
      r'- name: Publish to the download bucket\s*\n\s+if: ([^\n]+)',
    ).firstMatch(workflow);
    expect(publish, isNotNull,
        reason: 'the publish step is gone -- installers would go stale again');
    expect(publish!.group(1)!.trim(), "github.ref == 'refs/heads/main'",
        reason: 'the publish step would run off main');
  });

  test('the workflow only scaffolds when the project is really absent', () {
    // A `windows/` folder can exist and hold nothing buildable. If this guard
    // goes back to testing the directory, the test above stops matching what
    // CI does and the next such row fails on the runner instead of here.
    expect(workflow, contains('Test-Path "windows/CMakeLists.txt"'),
        reason: 'the scaffold step must test the project, not the folder');
  });
}
