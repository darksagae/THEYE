import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// That every app the build workflows promise is actually buildable.
///
/// `control_core` is the package twelve of the thirteen control apps share,
/// so the question "does each one reach a customer" belongs here. Movie Box
/// Control is the exception: it writes to the Internet Archive rather than
/// reading a Neon replica, so it depends on none of this package -- but it
/// still has to build and still has to reach a customer, which is what these
/// check.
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
  final codemagic =
      File('${root.path}/codemagic.yaml').readAsStringSync();
  final analyse = File('${root.path}/.github/workflows/analyze-and-test.yml')
      .readAsStringSync();
  final azure = File('${root.path}/azure-pipelines.yml').readAsStringSync();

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

  test('there are fourteen control apps, one per product', () {
    // Twelve for a long time: movie_box had no cloud replica, so there was
    // nothing to control. It has one now, and it is not the same shape as the
    // others -- the twelve read a Neon replica through the portal, while
    // Movie Box Control writes films to the operator's own Internet Archive
    // account. Same name, same place in the catalogue, different plumbing.
    //
    // Fourteen since Forex Terminal. Its control app is a third shape again:
    // read-only on purpose, because a "close position" button on a phone with
    // an intermittent signal is a way to send an instruction twice and see
    // neither answer.
    expect(
      controlApps(),
      hasLength(14),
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
    // `exe` is the BINARY_NAME, not the pubspec name. Eight of the thirteen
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

  test('the second Windows route builds from the catalogue too', () {
    // Windows is the one platform that cannot be built here -- Flutter has no
    // cross-compiler for it -- so it is the one platform where running out of
    // GitHub Actions minutes means no build at all, at any speed. Azure
    // Pipelines is the second route out of that corner.
    //
    // A second route is only worth having if a build made on it is the same
    // build: same catalogue, same picker, same object keys. The moment it
    // grows its own hand-written app list it becomes a place where a product
    // can be missing and nothing looks wrong -- the failure this whole file
    // exists to police.
    expect(azure, contains('.github/scripts/pick_apps.py'),
        reason: 'the Azure pipeline no longer chooses from the catalogue');
    // Written with Windows separators in the pipeline, so match the file
    // name rather than the path.
    expect(azure, contains('app.iss'),
        reason: 'the Azure pipeline no longer builds the same installer');
    for (final key in ['-windows-portable.zip', '-Setup']) {
      expect(azure, contains(key),
          reason: 'the Azure pipeline no longer writes the object key '
              '"$key" that the download site asks for');
    }
    // Publishing must fail closed, exactly as the GitHub workflow's does. A
    // publish step that skips on an empty secret is how theye.7void.uk served
    // three-week-old builds and nothing anywhere looked wrong.
    for (final secret in [
      'R2_ACCOUNT_ID',
      'R2_BUCKET',
      'R2_ACCESS_KEY_ID',
      'R2_SECRET_ACCESS_KEY',
    ]) {
      expect(azure, contains(secret),
          reason: 'the Azure pipeline cannot publish without $secret');
    }
  });

  test('a prebuilt bundle can be published without any CI at all', () {
    // The bind this came out of: 25 finished Linux bundles sat in _dist/ with
    // no way to reach a customer, because every route to the bucket ran
    // through a workflow and the workflow could not run. Building and
    // publishing are separate jobs and only one of them needs a runner.
    final publish = File('${root.path}/scripts/publish_dist.sh');
    expect(publish.existsSync(), isTrue,
        reason: 'nothing can publish a bundle that is already built');
    final src = publish.readAsStringSync();
    // Same verify-after-upload the workflows do: `aws s3 cp` can exit 0 on a
    // truncated PUT, and a half-written installer downloads, runs, and fails
    // on somebody's till.
    expect(src, contains('head-object'),
        reason: 'publish_dist.sh does not read back what it uploaded');
    expect(src, contains('exit 1'),
        reason: 'publish_dist.sh does not refuse when credentials are absent');
  });

  test('every app is analysed and tested by CI', () {
    // The three build workflows choose from the catalogue; this one keeps a
    // hand-written matrix, because it also covers the four shared packages,
    // which are not apps. A hand-written list is a list that drifts, and it
    // had: `movie_box/control_app` shipped, got an icon, got a macOS project
    // and a Codemagic workflow, and was never once analysed or tested --
    // silently, because a job that does not exist cannot go red.
    //
    // So the catalogue is the floor. Extra entries are fine (the shared
    // packages live there); a missing one is not.
    final listed = RegExp(r'^\s+- (\S+)\s*$', multiLine: true)
        .allMatches(analyse.substring(analyse.indexOf('package:')))
        .map((m) => m.group(1)!)
        .toSet();

    for (final a in apps()) {
      expect(listed, contains(a['path']),
          reason: '${a['name']} is in the catalogue but has no job in '
              'analyze-and-test.yml, so nothing ever compiles or tests it');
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

  test('an app that needs system mpv gets it, and takes a copy with it', () {
    // media_kit's Linux plugin does `pkg_check_modules(mpv ...)` and then
    // links `PkgConfig::mpv`, and media_kit_libs_linux ships mimalloc rather
    // than libmpv, so mpv has to come from the runner. Without libmpv-dev
    // CMake stops at configure:
    //
    //     Package 'mpv', required by 'virtual:world', not found
    //
    // Only movie_box depends on it today. This asks the question by reading
    // the pubspecs rather than naming movie_box, so a second product picking
    // up media_kit is caught here instead of in a 25-job dispatch.
    final needsMpv = apps().where((a) {
      final p = File('${root.path}/${a['path']}/pubspec.yaml');
      return p.existsSync() &&
          RegExp(r'^\s{2}media_kit:', multiLine: true).hasMatch(p.readAsStringSync());
    }).toList();

    if (needsMpv.isEmpty) return;
    final who = needsMpv.map((a) => a['name']).join(', ');

    // Read the apt command itself, not the file. The comment above that step
    // explains why libmpv-dev is there and so contains the string too, and a
    // guard satisfied by its own documentation is not a guard -- delete the
    // package from the install line and it would still have passed.
    final aptLine = RegExp(
      r'apt-get install -y --no-install-recommends((?:[^\n]*\\\n)*[^\n]*)',
    ).firstMatch(linux);
    expect(aptLine, isNotNull,
        reason: 'the Linux toolchain step no longer installs anything');
    expect(aptLine!.group(1), contains('libmpv-dev'),
        reason: '$who depends on media_kit, so the Linux job needs libmpv-dev '
            'on the apt line; without it CMake fails at configure on '
            'PkgConfig::mpv');

    // Installing it only fixes the build. `flutter build linux` links the
    // system libmpv and copies nothing, so the bundle would resolve
    // libmpv.so.2 from the runner's /lib and find nothing on a customer's
    // machine -- an AppImage that runs only where it was built, which is the
    // same shape as an installer that starts nothing.
    expect(linux, contains('Bundle the libraries the host will not have'),
        reason: 'libmpv is installed for $who but never copied into the '
            'bundle, so the AppImage would only start on a machine that '
            'already has mpv');
  });

  test('every app has a macOS project, named as the catalogue names it', () {
    // macOS came last and cannot be built or tested from here -- there is no
    // Mac in the loop at all -- so what can be checked by reading is checked
    // by reading.
    final wrong = <String>[];
    for (final a in apps()) {
      final proj = File('${root.path}/${a['path']}/macos/Runner.xcodeproj/project.pbxproj');
      expect(proj.existsSync(), isTrue,
          reason: '${a['path']} has no macOS project — `flutter build macos` '
              'there has nothing to build');

      // PRODUCT_NAME decides what the .app is called, and the workflow looks
      // for `<exe>.app`. Eight control apps build a binary named differently
      // from their package; a bundle named after the wrong one installs and
      // starts nothing, the same defect the exe column exists to catch.
      final cfg = File('${root.path}/${a['path']}/macos/Runner/Configs/AppInfo.xcconfig');
      expect(cfg.existsSync(), isTrue, reason: '${a['path']} has no AppInfo.xcconfig');
      final name = RegExp(r'^PRODUCT_NAME = (.+)$', multiLine: true)
          .firstMatch(cfg.readAsStringSync())?.group(1)?.trim();
      if (name != a['exe']) wrong.add('${a['path']} builds "$name.app", catalogue says "${a['exe']}"');
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('no macOS app ships under flutter create\'s com.example placeholder', () {
    // A bundle identifier is the app's identity to macOS -- preferences,
    // keychain, and the permission prompts a customer answers. Shipping 25
    // apps all claiming to be com.example is not a cosmetic problem.
    final bad = <String>[];
    for (final a in apps()) {
      final cfg = File('${root.path}/${a['path']}/macos/Runner/Configs/AppInfo.xcconfig');
      if (!cfg.existsSync()) continue;
      final id = RegExp(r'^PRODUCT_BUNDLE_IDENTIFIER = (.+)$', multiLine: true)
          .firstMatch(cfg.readAsStringSync())?.group(1)?.trim() ?? '';
      if (id.startsWith('com.example') || id.isEmpty) bad.add('${a['path']}: "$id"');
    }
    expect(bad, isEmpty, reason: 'still on the placeholder id:\n${bad.join('\n')}');
  });

  test('codemagic.yaml carries the catalogue, exactly', () {
    // macOS cannot be cross-compiled, so unlike Linux it cannot be built in
    // the container that builds everything else. Codemagic's free tier gives
    // 500 macOS minutes a month, which covers all 25 at roughly 10 each;
    // GitHub's macOS runners bill at 10x and would cost more than a month's
    // entire allowance for the same set.
    //
    // The file is generated from apps.json by _dist/gen_codemagic.py. This is
    // what stops it drifting after someone edits it by hand.
    // Only the workflows section: `definitions:` above it holds the shared
    // script anchors, whose keys are indented identically and are not apps.
    final section = codemagic.substring(codemagic.indexOf('\nworkflows:'));
    final declared = RegExp(r'^  ([a-z0-9_]+):$', multiLine: true)
        .allMatches(section)
        .map((m) => m.group(1)!)
        .toSet();
    final wanted = apps().map((a) => a['name'] as String).toSet();

    expect(declared.difference(wanted), isEmpty,
        reason: 'codemagic.yaml builds apps the catalogue does not list: '
            '${declared.difference(wanted).join(', ')}');
    expect(wanted.difference(declared), isEmpty,
        reason: 'no macOS workflow for: '
            '${wanted.difference(declared).join(', ')} — those products would '
            'have no macOS download while the rest did');
  });

  test('every macOS workflow packages the binary the catalogue names', () {
    // Eight control apps build a binary named differently from their package,
    // and APP_EXE is what the bundle check and the ditto pack both use.
    for (final a in apps()) {
      final block = RegExp(
        '^  ${a['name']}:\$.*?APP_EXE: "([^"]+)"',
        multiLine: true, dotAll: true,
      ).firstMatch(codemagic);
      expect(block, isNotNull,
          reason: '${a['name']} has no APP_EXE in codemagic.yaml');
      expect(block!.group(1), a['exe'],
          reason: '${a['name']} packages "${block.group(1)}.app" on Codemagic, '
              'the catalogue says "${a['exe']}"');
    }
  });

  test('the Codemagic build ad-hoc signs and packs with ditto', () {
    // Now the ONLY guard on this, and the only route to a macOS build at all:
    // the GitHub macOS workflow that used to carry the same two steps is gone.
    // It billed at 10x, where the full matrix cost more than a month's entire
    // allowance and a single mis-typed dispatch could spend it, while
    // Codemagic builds the same bundles free.
    //
    // Both steps matter for the same reason. An unsigned arm64 bundle is
    // refused outright by the kernel on every Apple Silicon Mac, and a plain
    // `zip -r` loses the bundle's symlinks. Either one missing ships a
    // download that does nothing -- which this repository has already done
    // twice. They live in YAML anchors, so one occurrence covers all 25
    // builds, and if either disappears all 25 break the same way.
    expect(codemagic, contains('codesign --force --deep --sign -'),
        reason: 'codemagic.yaml no longer ad-hoc signs; every macOS download '
            'would refuse to launch on Apple Silicon');
    expect(codemagic, contains('ditto -c -k'),
        reason: 'codemagic.yaml must pack with ditto — a plain zip can '
            'produce an .app that unpacks broken');
  });

  test('every app has an accent, and each product owns one', () {
    // The accent is what the icon generator paints; without one it cannot run
    // at all, and two products sharing one puts two indistinguishable squares
    // in the taskbar, which is the state this replaced.
    final byProduct = <String, Set<String>>{};
    for (final a in apps()) {
      final accent = a['accent'] as String?;
      expect(accent, matches(r'^#[0-9A-F]{6}$'),
          reason: '${a['name']} has no usable accent in apps.json');
      final name = a['name'] as String;
      final product =
          name.endsWith('_control') ? name.substring(0, name.length - 8) : name;
      (byProduct[accent!] ??= <String>{}).add(product);
    }
    for (final entry in byProduct.entries) {
      expect(entry.value, hasLength(1),
          reason: 'products ${entry.value.toList()..sort()} all use '
              '${entry.key}, so their icons are indistinguishable');
    }
  });

  test('no app still ships the stock Flutter icon', () {
    // Every one of the 26 shipped the same icon, byte for byte, until the
    // generator existed. The check is that they now differ from each other:
    // naming the old default's checksum would pass the moment someone
    // regenerated one identical wrong icon for all of them.
    final seen = <String, List<String>>{};
    for (final a in apps()) {
      final ico = File(
          '${root.path}/${a['path']}/windows/runner/resources/app_icon.ico');
      expect(ico.existsSync(), isTrue,
          reason: '${a['name']} has no Windows icon');
      (seen[base64Encode(ico.readAsBytesSync())] ??= [])
          .add(a['name'] as String);
    }
    for (final entry in seen.entries) {
      expect(entry.value, hasLength(1),
          reason: 'these apps ship an identical icon and cannot be told '
              'apart in a taskbar: ${entry.value}');
    }
  });

  test('every macOS icon set is complete and the right size', () {
    // Contents.json names all seven by filename, and a missing one builds an
    // app with no icon rather than failing. The dimensions are read from the
    // PNG header because a 512 that is really a 16 scaled up is the same
    // silent kind of wrong.
    for (final a in apps()) {
      for (final size in const [16, 32, 64, 128, 256, 512, 1024]) {
        final png = File('${root.path}/${a['path']}/macos/Runner/'
            'Assets.xcassets/AppIcon.appiconset/app_icon_$size.png');
        expect(png.existsSync(), isTrue,
            reason: '${a['name']} is missing app_icon_$size.png, which '
                'Contents.json names — it would build with no icon');

        // IHDR is the first chunk: width and height are big-endian 32-bit
        // integers at offsets 16 and 20. No image library needed for that.
        final head = png.readAsBytesSync().sublist(0, 24);
        final data = ByteData.view(Uint8List.fromList(head).buffer);
        expect(data.getUint32(16), size,
            reason: '${a['name']}\'s app_icon_$size.png is '
                '${data.getUint32(16)}px wide');
        expect(data.getUint32(20), size,
            reason: '${a['name']}\'s app_icon_$size.png is '
                '${data.getUint32(20)}px tall');
      }
    }
  });
}
