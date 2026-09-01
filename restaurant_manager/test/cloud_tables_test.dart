import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

import 'package:restaurant_manager/db/cloud_tables.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';

/// What this product sends to the cloud, checked against the schema it really
/// creates.
///
/// An allowlist is only worth having if something reads it, and these are the
/// three ways one goes wrong — all silent in production. A name that no longer
/// resolves stops syncing and looks exactly like a table with no rows. A table
/// that grows a credential column starts posting it. And a name added in haste
/// sends something nobody meant to send.
void main() {
  late Directory tmp;
  final store = RestaurantDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('rest_cloud_');
    RestaurantDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => store.db, vatRate: () => 0);
  });

  tearDown(() async {
    await store.close();
    RestaurantDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<List<Map<String, Object?>>> info(String table) async =>
      (await store.db).rawQuery('PRAGMA table_info("$table")');

  test('every table on the list exists and can be mirrored', () async {
    for (final t in cloudTables) {
      // Throws on a table that is not there, and on any table carrying a
      // credential column whatever it is called.
      final mirror =
          TableMirror.fromPragma(t.name, await info(t.name),
              appendOnly: t.appendOnly);
      expect(mirror.columns, isNotEmpty, reason: t.name);
      expect(mirror.createTable(), contains('"${t.name}"'));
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
      expect(
        columns.intersection(kCredentialColumns),
        isEmpty,
        reason: '${t.name} would post credentials',
      );
    }
  });

  test('a table promised append-only really can resume', () async {
    for (final t in cloudTables.where((t) => t.appendOnly)) {
      final mirror =
          TableMirror.fromPragma(t.name, await info(t.name), appendOnly: true);
      expect(
        mirror.canResume,
        isTrue,
        reason: '${t.name} is declared append-only but has no single integer '
            'key, so the promise buys nothing',
      );
    }
  });

  test('nothing is listed twice', () {
    final names = cloudTables.map((t) => t.name).toList();
    expect(names.toSet(), hasLength(names.length));
  });
}
