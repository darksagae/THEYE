import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:produce_system/db/produce_database.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

/// A yard already running the till has a version-1 database with trucks in
/// it. Opening it must add the POE tables and keep every truck.
void main() {
  sqfliteFfiInit();

  test('a version-1 database gains the POE tables and keeps its trucks',
      () async {
    final tmp = await Directory.systemTemp.createTemp('produce_upgrade');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);

    final old = await databaseFactoryFfi.openDatabase(
      p.join(tmp.path, 'produce_system.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (d, _) async {
          await d.execute('''
            CREATE TABLE accounts(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              username TEXT NOT NULL UNIQUE,
              password_hash TEXT NOT NULL,
              password_plain TEXT NOT NULL,
              role TEXT NOT NULL CHECK(role IN ('staff','manager')),
              active INTEGER NOT NULL DEFAULT 1,
              created_at TEXT NOT NULL)''');
          await d.insert('accounts', {
            'username': 'manager',
            'password_hash': 'x',
            'password_plain': 'manager',
            'role': 'manager',
            'active': 1,
            'created_at': '2026-09-01T08:00:00',
          });
          await d.execute('CREATE TABLE trucks(id INTEGER PRIMARY KEY, '
              'truck_plate TEXT NOT NULL)');
          await d.insert('trucks', {'truck_plate': 'UAX 442K'});
        },
      ),
    );
    await old.close();

    final d = await ProduceDatabase.instance.db;
    final tables = {
      for (final r in await d
          .rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
        r['name'] as String,
    };
    expect(tables,
        containsAll(['poe_sheets', 'poe_bags', 'expenses', 'loan_entries']));
    expect((await d.query('trucks')).single['truck_plate'], 'UAX 442K');
    // Existing staff keep their accounts, with nothing granted beyond POE.
    expect((await d.query('accounts')).single['tabs'], '');

    final sheet = await d.insert('poe_sheets', {
      'name': 'JUDE YELLOW',
      'operator': 'manager',
      'started_at': DateTime.now().toIso8601String(),
    });
    await d.insert('poe_bags', {'sheet_id': sheet, 'position': 0, 'kg': 145});
    // The cell upsert the sheet screen relies on: same position, new weight.
    await d.rawInsert(
      'INSERT INTO poe_bags(sheet_id, position, kg) VALUES(?, ?, ?) '
      'ON CONFLICT(sheet_id, position) DO UPDATE SET kg = excluded.kg',
      [sheet, 0, 154],
    );
    expect((await d.query('poe_bags')).single['kg'], 154);
  });
}
