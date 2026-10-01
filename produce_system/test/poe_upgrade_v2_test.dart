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

/// A yard that already has POE sheets from before they were filed: they keep
/// their bags and come through with no destination, which reads as pending.
void main() {
  sqfliteFfiInit();

  test('version-2 POE sheets survive and gain filing and loan columns',
      () async {
    final tmp = await Directory.systemTemp.createTemp('produce_upgrade_v2');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);

    final old = await databaseFactoryFfi.openDatabase(
      p.join(tmp.path, 'produce_system.db'),
      options: OpenDatabaseOptions(
        version: 2,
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
          await d.execute('''
            CREATE TABLE poe_sheets(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              price_per_kg REAL NOT NULL DEFAULT 0,
              labor_per_bag REAL NOT NULL DEFAULT 0,
              operator TEXT NOT NULL,
              started_at TEXT NOT NULL,
              registered_at TEXT,
              status TEXT NOT NULL DEFAULT 'open')''');
          await d.insert('poe_sheets', {
            'name': 'JUDE YELLOW',
            'price_per_kg': 2900,
            'labor_per_bag': 1500,
            'operator': 'manager',
            'started_at': '2026-09-24T09:00:00',
            'registered_at': '2026-09-24T10:00:00',
            'status': 'registered',
          });
        },
      ),
    );
    await old.close();

    final d = await ProduceDatabase.instance.db;
    final s = (await d.query('poe_sheets')).single;
    expect(s['name'], 'JUDE YELLOW');
    expect(s['filed_as'], isNull);
    expect(s['loan_settled'], 0);
    expect(s['loan_direction'], isNull);
    expect((await d.query('accounts')).single['tabs'], '');
    await d.insert('expenses', {
      'description': 'Fuel',
      'amount': 50000,
      'operator': 'manager',
      'at': DateTime.now().toIso8601String(),
    });
    expect((await d.query('expenses')).single['category'], 'general');
    // Loans recorded before there were two sides are ones the yard gave.
    await d.insert('loan_entries', {
      'person': 'JUDE',
      'kind': 'given',
      'amount': 100000,
      'operator': 'manager',
      'at': DateTime.now().toIso8601String(),
    });
    expect((await d.query('loan_entries')).single['direction'], 'lent');
  });
}
