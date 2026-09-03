import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/cloud.dart';

import 'package:supermarket_pos/db/cloud_tables.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/config/theye_storage.dart';

/// Points path_provider at a throwaway directory, so this never opens the
/// shop's real database.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

/// What this till sends to the cloud, checked against the schema it really
/// creates.
///
/// An allowlist is only worth having if something reads it, and these are the
/// ways one goes wrong — all silent in production. A name that no longer
/// resolves stops syncing and looks exactly like a table with no rows. A table
/// that grows a credential column starts posting it. And a table declared
/// append-only without a single integer key gets a watermark that buys
/// nothing.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('smkt_cloud');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    // The database resolves its file through TheyeStorage, whose
    // default root is the shop's real data folder.
    TheyeStorage.overrideRootForTesting(tmp);
  });

  Future<List<Map<String, Object?>>> info(String table) async =>
      (await PosDatabase.instance.db).rawQuery('PRAGMA table_info("$table")');

  test('every table on the list exists and can be mirrored', () async {
    for (final t in cloudTables) {
      // Throws on a table that is not there, and on any table carrying a
      // credential column whatever it is called.
      final mirror = TableMirror.fromPragma(t.name, await info(t.name),
          appendOnly: t.appendOnly);
      expect(mirror.columns, isNotEmpty, reason: t.name);
    }
  });

  test('staff never leaves the premises', () {
    expect(cloudTables.map((t) => t.name), isNot(contains('staff')));
  });

  test('no table on the list carries a credential column', () async {
    for (final t in cloudTables) {
      final columns = {
        for (final c in await info(t.name)) c['name'] as String,
      };
      expect(columns.intersection(kCredentialColumns), isEmpty,
          reason: '${t.name} would post credentials');
    }
  });

  test('a table promised append-only really can resume', () async {
    for (final t in cloudTables.where((t) => t.appendOnly)) {
      final mirror =
          TableMirror.fromPragma(t.name, await info(t.name), appendOnly: true);
      expect(mirror.canResume, isTrue,
          reason: '${t.name} is declared append-only but has no single '
              'integer key, so the promise buys nothing');
    }
  });

  test('nothing is listed twice', () {
    final names = cloudTables.map((t) => t.name).toList();
    expect(names.toSet(), hasLength(names.length));
  });
}
