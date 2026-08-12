import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/demo_seed.dart';
import 'package:pharma_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Destructive live reseed. Only runs when explicitly requested:
/// `SEED_PHARMA_LIVE=1 flutter test test/seed_live_db_test.dart`
///
/// Same effect as: `dart run bin/seed_pharma_demo.dart --confirm-pharma-reset`
/// (bin cannot run under plain `dart` due to Flutter/path_provider).
void main() {
  final enabled = Platform.environment['SEED_PHARMA_LIVE'] == '1';
  if (!enabled) {
    test('live Pharma POS reseed is skipped without SEED_PHARMA_LIVE=1', () {
      expect(enabled, isFalse);
    });
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('destructively reseeds the configured live Pharma POS database', () async {
    final root = Directory(TheyeStorage.defaultRootPath());
    TheyeStorage.overrideRootForTesting(root);
    await PosConfig.instance.load();
    final path = await TheyeStorage.databaseFile('pharma_pos.db');
    expect(path, endsWith('/Theye/data/pharma_pos.db'));

    final database = await PosDatabase.instance.db;
    final attached = await database.rawQuery('PRAGMA database_list');
    final actual = attached.singleWhere((row) => row['name'] == 'main')['file'];
    expect(actual, path);

    String? catalogArg = Platform.environment['PHARMA_CATALOG'];
    catalogArg ??= File('data/pharma_demo_seed.csv').absolute.path;

    final summary = await PharmaDemoSeed.resetAndSeed(
      database,
      catalogPath: catalogArg,
      taxEnabled: PosConfig.instance.profile.taxEnabled,
      vatRate: PosConfig.instance.profile.vatRate,
    );
    final reconciliation = await Ledger.inventoryReconciliation();
    expect(reconciliation.balanced, isTrue);
    expect(summary.products, 259);

    final counts = <String, int>{};
    for (final table in [
      'products',
      'drug_catalog',
      'stock_moves',
      'product_changes',
      'sales',
      'sale_items',
      'loans',
      'expenses',
      'shifts',
      'audit_log',
      'journal_entries',
      'journal_lines',
    ]) {
      final rows = await database.rawQuery('SELECT COUNT(*) count FROM $table');
      counts[table] = (rows.single['count'] as num).toInt();
    }

    // ignore: avoid_print
    print('database=$path');
    // ignore: avoid_print
    print('products=${summary.products}');
    // ignore: avoid_print
    print('drug_catalog=${summary.drugCatalog}');
    // ignore: avoid_print
    print('counts=$counts');
    // ignore: avoid_print
    print('inventory_balanced=${reconciliation.balanced}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
