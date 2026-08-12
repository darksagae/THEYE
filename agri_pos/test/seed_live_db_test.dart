import 'dart:io';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/services/demo_seed.dart';
import 'package:agri_pos/services/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Destructive live reseed. Only runs when explicitly requested:
/// `SEED_AGRI_LIVE=1 flutter test test/seed_live_db_test.dart`
void main() {
  final enabled = Platform.environment['SEED_AGRI_LIVE'] == '1';
  if (!enabled) {
    test('live Agri POS reseed is skipped without SEED_AGRI_LIVE=1', () {
      expect(enabled, isFalse);
    });
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('destructively reseeds the configured live Agri POS database', () async {
    final root = Directory(TheyeStorage.defaultRootPath());
    TheyeStorage.overrideRootForTesting(root);
    await PosConfig.instance.load();
    final path = await TheyeStorage.databaseFile('agri_pos.db');
    expect(path, endsWith('/Theye/data/agri_pos.db'));

    final database = await PosDatabase.instance.db;
    final attached = await database.rawQuery('PRAGMA database_list');
    final actual = attached.singleWhere((row) => row['name'] == 'main')['file'];
    expect(actual, path);

    final summary = await AgriDemoSeed.resetAndSeed(
      database,
      taxEnabled: PosConfig.instance.profile.taxEnabled,
      vatRate: PosConfig.instance.profile.vatRate,
    );
    final reconciliation = await Ledger.inventoryReconciliation();
    expect(reconciliation.balanced, isTrue);
    expect(summary.products, 200);

    // ignore: avoid_print
    print('database=$path');
    // ignore: avoid_print
    print('products=${summary.products}');
    // ignore: avoid_print
    print(
      'lots=${(await database.rawQuery('SELECT COUNT(*) c FROM inventory_lots')).single['c']}',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
