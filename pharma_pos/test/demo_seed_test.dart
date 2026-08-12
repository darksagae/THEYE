import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/accounting_export.dart';
import 'package:pharma_pos/services/barcode_generator.dart';
import 'package:pharma_pos/services/csv_codec.dart';
import 'package:pharma_pos/services/demo_seed.dart';
import 'package:pharma_pos/services/drug_catalog.dart';
import 'package:pharma_pos/services/item_master_import.dart';
import 'package:pharma_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database database;
  late SeedSummary summary;
  late String catalogPath;

  Future<int> count(String sql) async =>
      ((await database.rawQuery(sql)).single.values.first as num).toInt();

  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('pharma_demo_seed');
    TheyeStorage.overrideRootForTesting(root);
    await PosDatabase.instance.closeForTesting();
    PosConfig.instance.profile = PosProfile(taxEnabled: true, vatRate: 18)
      ..defaultLowStockThreshold = 5;
    database = await PosDatabase.instance.db;

    catalogPath = File('data/pharma_demo_seed.csv').absolute.path;
    expect(await File(catalogPath).exists(), isTrue);

    summary = await PharmaDemoSeed.resetAndSeed(
      database,
      catalogPath: catalogPath,
      taxEnabled: true,
      vatRate: 18,
    );
  });

  test('loads exactly 259 unique medicines with batch, expiry and barcodes',
      () async {
    final rows = await database.query('products');
    expect(rows, hasLength(259));
    expect(summary.products, 259);
    expect(summary.drugCatalog, 259);
    expect(await DrugCatalog.count(), 259);

    String normalized(Object? value) =>
        value.toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    expect(rows.map((row) => normalized(row['name'])).toSet(), hasLength(259));
    expect(rows.map((row) => row['barcode']).toSet(), hasLength(259));
    expect(rows.map((row) => row['batch_no']).toSet(), hasLength(259));

    for (final row in rows) {
      final product = Product.fromRow(row);
      expect(product.validate(), isNull, reason: product.name);
      expect(product.batchNo, isNotEmpty);
      expect(product.expiryDate, isNotNull);
      expect(product.barcode, matches(RegExp(r'^\d{13}$')));
      expect(product.buyingCost, greaterThan(0));
      expect(product.limitPrice, greaterThanOrEqualTo(product.buyingCost));
      expect(product.retailPrice, greaterThanOrEqualTo(product.limitPrice));
      expect(product.name, contains(' · SKU '));
      expect((row['category'] as String).trim(), isNotEmpty);
    }
  });

  test('covers expiry, stock and active states for pharmacy UI', () async {
    final anchor = PharmaDemoSeed.anchor.toIso8601String();
    final near = PharmaDemoSeed.anchor
        .add(const Duration(days: 60))
        .toIso8601String();
    final future = PharmaDemoSeed.anchor
        .add(const Duration(days: 180))
        .toIso8601String();
    final coverage = await database.rawQuery(
      '''
      SELECT SUM(CASE WHEN expiry_date < ? THEN 1 ELSE 0 END) expired,
             SUM(CASE WHEN expiry_date >= ? AND expiry_date <= ?
                      THEN 1 ELSE 0 END) near_expiry,
             SUM(CASE WHEN expiry_date > ? THEN 1 ELSE 0 END) future_expiry,
             SUM(CASE WHEN stock_count = 0 THEN 1 ELSE 0 END) zero_stock,
             SUM(CASE WHEN stock_count > 0
                           AND stock_count <= low_stock_threshold
                      THEN 1 ELSE 0 END) low_stock,
             SUM(CASE WHEN stock_count > low_stock_threshold * 3
                      THEN 1 ELSE 0 END) high_stock,
             SUM(CASE WHEN active = 0 THEN 1 ELSE 0 END) inactive,
             COUNT(DISTINCT category) categories
      FROM products
      ''',
      [anchor, anchor, near, future],
    );
    final row = coverage.single;
    for (final key in [
      'expired',
      'near_expiry',
      'future_expiry',
      'zero_stock',
      'low_stock',
      'high_stock',
      'inactive',
    ]) {
      expect(row[key] as int, greaterThan(0), reason: key);
    }
    expect(row['categories'] as int, greaterThanOrEqualTo(8));
  });

  test('drug catalogue preview/apply stays idempotent after seed', () async {
    final before = await DrugCatalog.count();
    final plan = await DrugCatalog.preview(catalogPath);
    expect(plan.ok, isTrue);
    expect(plan.toAdd, 0);
    expect(plan.skipped, 259);

    final applied = await DrugCatalog.apply(plan);
    expect(applied.imported, 0);
    expect(await DrugCatalog.count(), before);

    final hits = await DrugCatalog.search('paracetamol', limit: 50);
    expect(hits, isNotEmpty);
  });

  test('item master template protect-existing survives re-import', () async {
    final temp = await Directory.systemTemp.createTemp('pharma_seed_protect');
    final path = '${temp.path}/items.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    expect(lines.length, greaterThan(259));

    final header = CsvCodec.decodeRow(lines.first);
    expect(header, contains('reference_hash'));
    expect(header, contains('batch_no'));
    expect(header, contains('expiry_date'));
    expect(header, contains('retail_price_formatted'));

    final plan = await ItemMasterImport.previewLines(lines);
    expect(plan.error, isNull);
    expect(plan.toAdd, 0);
    expect(plan.toUpdate, 0);
    expect(plan.skipped, greaterThanOrEqualTo(259));
    expect(
      plan.problems.first.reason,
      contains('Protected reference row'),
    );

    final before = await database.query(
      'products',
      columns: [
        'name',
        'retail_price',
        'buying_cost',
        'stock_count',
        'batch_no',
        'barcode',
      ],
      orderBy: 'barcode',
    );
    final result = await ItemMasterImport.apply(plan, 'tester');
    expect(result.added, 0);
    expect(result.updated, 0);
    final after = await database.query(
      'products',
      columns: [
        'name',
        'retail_price',
        'buying_cost',
        'stock_count',
        'batch_no',
        'barcode',
      ],
      orderBy: 'barcode',
    );
    expect(after, before);
  });

  test('auto barcodes and CsvCodec money formatting round-trip', () async {
    final sentinel = (await database.query(
      'products',
      where: 'barcode = ?',
      whereArgs: [PharmaDemoSeed.sentinelBarcode],
    )).single;
    expect(sentinel['name'], PharmaDemoSeed.sentinelName);
    expect(sentinel['batch_no'], 'BATCH-SENT-OPEN');

    final next = await BarcodeGenerator.nextAvailable(database);
    expect(next, startsWith(BarcodeGenerator.prefix));
    expect(next, isNot(PharmaDemoSeed.sentinelBarcode));
    expect(BarcodeGenerator.ean13(1), matches(RegExp(r'^2902608\d{6}$')));

    final encoded = CsvCodec.encodeRow([
      'Amoxil, dispersible',
      CsvCodec.formatMoney(125000.5),
    ]);
    expect(encoded, contains('"Amoxil, dispersible"'));
    expect(encoded, contains('125,000.50'));
    expect(CsvCodec.decodeRow(encoded), [
      'Amoxil, dispersible',
      '125,000.50',
    ]);
  });

  test('inventory, ledger and accounting export stay balanced', () async {
    expect(summary.openingInventory, greaterThan(0));
    expect(summary.journalDebits, closeTo(summary.journalCredits, 0.01));

    final reconciliation = await Ledger.inventoryReconciliation();
    expect(reconciliation.historyVariance, closeTo(0, 0.01));
    expect(reconciliation.journalVariance, closeTo(0, 0.01));
    expect(reconciliation.balanced, isTrue);
    expect(reconciliation.untrackedProducts, 0);

    expect(await count('SELECT COUNT(*) FROM stock_moves'), greaterThan(259));
    expect(await count('SELECT COUNT(*) FROM sales'), greaterThan(0));
    expect(await count('SELECT COUNT(*) FROM sale_items'), greaterThan(0));
    expect(
      await count(
        "SELECT COUNT(*) FROM sale_items WHERE batch_no != '' "
        'AND expiry_date IS NOT NULL',
      ),
      greaterThan(0),
    );

    final now = DateTime.now();
    final journalCsv = await AccountingExport.journalCsv(
      from: DateTime(now.year - 1),
      to: DateTime(now.year + 1),
    );
    expect(journalCsv, contains('Debit (formatted)'));
    expect(journalCsv, contains('opening_balance'));

    final pl = await Ledger.profitAndLoss(
      from: PharmaDemoSeed.anchor,
      to: PharmaDemoSeed.anchor.add(const Duration(days: 30)),
    );
    expect(pl.revenue, greaterThan(0));
    expect(pl.costOfSales, greaterThan(0));
    expect(pl.expenses, greaterThan(0));
  });

  test('repeat seed is deterministic and preserves staff/accounts', () async {
    final before = await database.rawQuery('''
      SELECT name, category, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode,
             tag, batch_no, supplier, active
      FROM products ORDER BY barcode
    ''');
    final staffBefore = await count('SELECT COUNT(*) FROM staff');
    final accountsBefore = await count('SELECT COUNT(*) FROM accounts');

    final second = await PharmaDemoSeed.resetAndSeed(
      database,
      catalogPath: catalogPath,
      taxEnabled: true,
      vatRate: 18,
    );
    final after = await database.rawQuery('''
      SELECT name, category, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode,
             tag, batch_no, supplier, active
      FROM products ORDER BY barcode
    ''');
    expect(after, before);
    expect(second.openingInventory, summary.openingInventory);
    expect(await count('SELECT COUNT(*) FROM staff'), staffBefore);
    expect(await count('SELECT COUNT(*) FROM accounts'), accountsBefore);
    expect(await DrugCatalog.count(), 259);
  });
}
