import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_pos/config/pos_config.dart';
import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/models/models.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database database;

  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('super_staff_');
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    TheyeStorage.overrideRootForTesting(root);
    PosConfig.instance.profile = PosProfile();
    database = await PosDatabase.instance.db;
  });

  test('manager can insert a staff till account', () async {
    // Same insert shape as StaffShiftsScreen create-staff dialog.
    await database.insert('staff', {
      'username': 'cashier1',
      'password_hash': hashPassword('till-pass'),
      'password_plain': 'till-pass',
      'role': 'staff',
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
    final rows = await database.query(
      'staff',
      where: 'username = ?',
      whereArgs: ['cashier1'],
    );
    expect(rows, hasLength(1));
    expect(rows.single['role'], 'staff');
    expect(rows.single['password_plain'], 'till-pass');
    expect(rows.single['password_hash'], hashPassword('till-pass'));
  });
}
