import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_pos/config/pos_config.dart';
import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/models/models.dart';
import 'package:supermarket_pos/services/accounting_export.dart';
import 'package:supermarket_pos/services/barcode_generator.dart';
import 'package:supermarket_pos/services/csv_codec.dart';
import 'package:supermarket_pos/services/demo_seed.dart';
import 'package:supermarket_pos/services/item_master_import.dart';
import 'package:supermarket_pos/services/ledger.dart';

/// Points path_provider at a throwaway directory so this suite never touches
/// ~/Theye or C:\Users\Public\Theye.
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
  late SeedSummary summary;

  Future<int> count(String sql) async =>
      ((await database.rawQuery(sql)).single.values.first as num).toInt();

  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('super_demo_seed');
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    TheyeStorage.overrideRootForTesting(root);
    PosConfig.instance.profile = PosProfile()
      ..taxEnabled = false
      ..vatRate = 18
      ..defaultLowStockThreshold = 5;
    database = await PosDatabase.instance.db;
    summary = await SupermarketDemoSeed.resetAndSeed(database);
  });

  test('loads exactly 259 unique grocery products', () async {
    final rows = await database.query('products');
    expect(rows, hasLength(SupermarketDemoSeed.productCount));
    expect(summary.products, SupermarketDemoSeed.productCount);

    String normalized(Object? value) =>
        value.toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    expect(
      rows.map((row) => normalized(row['name'])).toSet(),
      hasLength(SupermarketDemoSeed.productCount),
    );
    expect(
      rows.map((row) => row['barcode']).toSet(),
      hasLength(SupermarketDemoSeed.productCount),
    );
    final skus = rows
        .map((row) => (row['tag'] as String).split('|').first.trim())
        .toList();
    expect(skus.toSet(), hasLength(SupermarketDemoSeed.productCount));

    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      expect((row['name'] as String).trim(), isNotEmpty);
      expect((row['category'] as String).trim(), isNotEmpty);
      expect((row['unit'] as String).trim(), isNotEmpty);
      expect((row['name'] as String), contains(' — '));
      expect((row['name'] as String), contains(' · SKU ${skus[index]}'));
      expect(skus[index], matches(RegExp(r'^SM-[A-Z]{3}-\d{2}-\d{2}$')));
      expect((row['barcode'] as String), matches(RegExp(r'^\d{13}$')));
      expect(
        (row['barcode'] as String).startsWith(BarcodeGenerator.prefix),
        isTrue,
      );
      final cost = (row['buying_cost'] as num).toDouble();
      final limit = (row['limit_price'] as num).toDouble();
      final retail = (row['retail_price'] as num).toDouble();
      expect(cost, greaterThan(0));
      expect(limit, greaterThanOrEqualTo(cost));
      expect(retail, greaterThanOrEqualTo(limit));
      expect((row['stock_count'] as num).toDouble(), greaterThanOrEqualTo(0));
    }
  });

  test('covers supermarket departments, stock bands and active states',
      () async {
    final coverage = await database.rawQuery('''
      SELECT COUNT(DISTINCT category) categories,
             COUNT(DISTINCT unit) units,
             SUM(CASE WHEN stock_count = 0 THEN 1 ELSE 0 END) zero_stock,
             SUM(CASE WHEN stock_count > 0
                           AND stock_count <= low_stock_threshold
                      THEN 1 ELSE 0 END) low_stock,
             SUM(CASE WHEN stock_count > low_stock_threshold * 3
                      THEN 1 ELSE 0 END) high_stock,
             SUM(CASE WHEN active = 0 THEN 1 ELSE 0 END) inactive,
             SUM(CASE WHEN active = 1 THEN 1 ELSE 0 END) active
      FROM products
    ''');
    final row = coverage.single;
    expect(row['categories'] as int, greaterThanOrEqualTo(10));
    expect(row['units'] as int, greaterThanOrEqualTo(6));
    expect(row['zero_stock'] as int, greaterThan(0));
    expect(row['low_stock'] as int, greaterThan(0));
    expect(row['high_stock'] as int, greaterThan(0));
    expect(row['inactive'] as int, greaterThan(0));
    expect(row['active'] as int, greaterThan(200));
  });

  test('inventory listing query loads active catalogue like the screen',
      () async {
    final rows = await database.query(
      'products',
      where: 'active = 1',
      orderBy: 'name',
    );
    expect(rows.length, greaterThan(200));
    expect(rows.length, lessThan(SupermarketDemoSeed.productCount));
    final products = rows.map(Product.fromRow).toList();
    expect(products.first.name.compareTo(products.last.name), lessThan(0));

    final moves = await database.rawQuery('''
      SELECT m.*, p.name AS product_name FROM stock_moves m
      JOIN products p ON p.id = m.product_id
      ORDER BY m.at DESC LIMIT 300
    ''');
    expect(moves, isNotEmpty);
    expect(moves.first['product_name'], isNotEmpty);
  });

  test('protect-existing template export and re-import leave catalogue intact',
      () async {
    final before = await database.rawQuery('''
      SELECT id, name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, barcode, tag, active
      FROM products ORDER BY id
    ''');
    expect(before, hasLength(SupermarketDemoSeed.productCount));

    final temp = await Directory.systemTemp.createTemp('super_seed_template');
    final path = '${temp.path}/item_master_template.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final header = CsvCodec.decodeRow(lines.first);
    expect(header, contains('row_type'));
    expect(header, contains('reference_hash'));
    expect(header, contains('retail_price_formatted'));

    // Every seeded product appears as a protected reference row.
    final dataLines = lines
        .skip(1)
        .where((line) => line.trim().isNotEmpty)
        .where((line) {
      final cells = CsvCodec.decodeRow(line);
      return cells.isNotEmpty &&
          cells[header.indexOf('row_type')] == 'reference';
    }).toList();
    expect(dataLines, hasLength(SupermarketDemoSeed.productCount));

    final plan = await ItemMasterImport.previewLines(lines);
    expect(plan.ok, isTrue);
    expect(plan.toAdd, 0);
    expect(plan.toUpdate, 0);
    expect(plan.skipped, greaterThanOrEqualTo(SupermarketDemoSeed.productCount));
    expect(
      plan.problems.every(
        (row) =>
            row.reason!.contains('Protected reference row') ||
            row.reason!.contains('No item name'),
      ),
      isTrue,
    );

    final result = await ItemMasterImport.apply(plan, 'tester');
    expect(result.added, 0);
    expect(result.updated, 0);

    final after = await database.rawQuery('''
      SELECT id, name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, barcode, tag, active
      FROM products ORDER BY id
    ''');
    expect(after, before);
  });

  test('auto barcode allocation continues after the 259 seeded serials',
      () async {
    final next = await BarcodeGenerator.nextAvailable(database);
    expect(next, BarcodeGenerator.ean13(SupermarketDemoSeed.productCount + 1));
    expect(await BarcodeGenerator.ensure(database, ''), next);
  });

  test('ledger, books export and inventory check stay reconciled', () async {
    expect(summary.openingInventory, greaterThan(0));
    expect(summary.openingCash, SupermarketDemoSeed.openingCash);
    expect(summary.journalDebits, closeTo(summary.journalCredits, 0.01));

    final check = await Ledger.inventoryCheck();
    expect(check.historyVariance, closeTo(0, 0.01));
    expect(check.journalVariance, closeTo(0, 0.01));
    expect(check.balanced, isTrue);

    expect(await count('SELECT COUNT(*) FROM sales'), 6);
    expect(await count('SELECT COUNT(*) FROM sale_items'), 18);
    expect(await count('SELECT COUNT(*) FROM expenses'), 5);
    expect(await count("SELECT COUNT(*) FROM sales WHERE channel = 'loan'"), 2);

    final pl = await Ledger.profitAndLoss(
      from: DateTime(2026, 8, 1),
      to: DateTime(2026, 8, 8, 23, 59, 59),
    );
    expect(pl.revenue, greaterThan(0));
    expect(pl.costOfSales, greaterThan(0));
    expect(pl.expenses, greaterThan(0));

    final from = DateTime(2026, 8, 1);
    final to = DateTime(2026, 8, 31, 23, 59, 59);
    final journalCsv = await AccountingExport.journalCsv(from: from, to: to);
    final tbCsv = await AccountingExport.trialBalanceCsv(from: from, to: to);
    expect(journalCsv.split('\n').first, contains('Account Code'));
    expect(journalCsv, contains('opening_balance'));
    expect(journalCsv, contains('sale'));
    expect(tbCsv, contains('Inventory'));
    expect(tbCsv, contains(AccountingExport.formatMoney(0)));

    final journalFile = await AccountingExport.save('seed_journal', journalCsv);
    final tbFile = await AccountingExport.save('seed_trial_balance', tbCsv);
    expect(await journalFile.exists(), isTrue);
    expect(await tbFile.exists(), isTrue);
    expect(journalFile.path, contains('exports'));
  });

  test('repeat seed is deterministic and preserves staff/accounts', () async {
    final before = await database.rawQuery('''
      SELECT name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode, tag, active
      FROM products ORDER BY barcode
    ''');
    final staffBefore = await count('SELECT COUNT(*) FROM staff');
    final accountsBefore = await count('SELECT COUNT(*) FROM accounts');

    final second = await SupermarketDemoSeed.resetAndSeed(database);
    final after = await database.rawQuery('''
      SELECT name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode, tag, active
      FROM products ORDER BY barcode
    ''');
    expect(after, before);
    expect(second.products, SupermarketDemoSeed.productCount);
    expect(second.openingInventory, summary.openingInventory);
    expect(await count('SELECT COUNT(*) FROM staff'), staffBefore);
    expect(await count('SELECT COUNT(*) FROM accounts'), accountsBefore);
  });
}
