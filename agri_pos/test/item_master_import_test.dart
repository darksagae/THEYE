import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/services/csv_codec.dart';
import 'package:agri_pos/services/inventory_catalog.dart';
import 'package:agri_pos/services/item_master_import.dart';
import 'package:agri_pos/services/ledger.dart';

/// Points path_provider at a throwaway directory. PosDatabase resolves its file
/// through [TheyeStorage], so the storage root is overridden as well — without
/// that this test would rewrite the shop's real item master.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

/// The item master import is the one bulk import allowed at go-live precisely
/// because it cannot disturb the accounting. These tests hold that line: they
/// check the rows land, and they check the books do not move.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('agri_items');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    TheyeStorage.overrideRootForTesting(tmp);
    PosConfig.instance.profile = PosProfile()..defaultLowStockThreshold = 5;
  });

  setUp(() async {
    final d = await PosDatabase.instance.db;
    await d.delete('sale_item_lots');
    await d.delete('sale_items');
    await d.delete('product_changes');
    await d.delete('stock_moves');
    await d.delete('inventory_lots');
    await d.delete('products');
    await d.delete('journal_lines');
    await d.delete('journal_entries');
  });

  Future<Map<String, Object?>> item(String name) async {
    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'products',
      where: 'name = ?',
      whereArgs: [name],
    );
    return rows.single;
  }

  Future<int> journalLines() async {
    final d = await PosDatabase.instance.db;
    final r = await d.rawQuery('SELECT COUNT(*) c FROM journal_lines');
    return (r.first['c'] as int?) ?? 0;
  }

  Future<ItemImportResult> import(List<String> csv) async {
    final plan = await ItemMasterImport.previewLines(csv);
    expect(plan.error, isNull, reason: 'plan should parse');
    return ItemMasterImport.apply(plan, 'tester');
  }

  test(
    'a header row imports names, units, prices, reorder levels, barcodes',
    () async {
      final r = await import([
        'name,category,unit,retail_price,limit_price,buying_cost,'
            'low_stock_threshold,barcode',
        'Maize flour 2kg,Dry goods,pc,7500,7000,6200,10,6009800100015',
      ]);
      expect(r.added, 1);
      expect(r.updated, 0);

      final row = await item('Maize flour 2kg');
      expect(row['category'], 'Dry goods');
      expect(row['unit'], 'pc');
      expect(row['retail_price'], 7500);
      expect(row['limit_price'], 7000);
      expect(row['buying_cost'], 6200);
      expect(row['low_stock_threshold'], 10);
      expect(row['barcode'], '6009800100015');
      expect(row['active'], 1);
    },
  );

  test(
    'importing items never creates stock, a stock move or a journal entry',
    () async {
      await import([
        'name,retail_price',
        'Roundup 360 SL 1 L,32000',
        'NPK 25kg,145000',
      ]);
      final d = await PosDatabase.instance.db;

      // The whole safety argument for this import, asserted directly.
      final stocked = await d.rawQuery(
        'SELECT COALESCE(SUM(stock_count),0) s FROM products',
      );
      expect((stocked.first['s'] as num).toDouble(), 0);
      expect(await d.query('stock_moves'), isEmpty);
      expect(await journalLines(), 0);

      final tb = await Ledger.trialBalance();
      for (final account in tb) {
        expect(account.balance, 0, reason: '${account.name} should not move');
      }
    },
  );

  test('a headerless file is read as the template column order', () async {
    final r = await import(['Dairy meal 5kg,Feeds,bag,18000,17000,15500,4,']);
    expect(r.added, 1);
    final row = await item('Dairy meal 5kg');
    expect(row['unit'], 'bag');
    expect(row['low_stock_threshold'], 4);
  });

  test(
    'a missing reorder level falls back to the configured default',
    () async {
      await import(['name,retail_price', 'Hoe,12000']);
      expect((await item('Hoe'))['low_stock_threshold'], 5);
    },
  );

  test('re-importing cannot mutate or duplicate an existing product', () async {
    await import(['name,retail_price,unit', 'Cement 50kg,38000,bag']);
    final r = await import(['name,retail_price,unit', 'Cement 50kg,41000,bag']);
    expect(r.added, 0);
    expect(r.updated, 0);
    expect(r.skipped, 1);

    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'products',
      where: 'name = ?',
      whereArgs: ['Cement 50kg'],
    );
    expect(rows.length, 1, reason: 'the item must not be duplicated');
    expect(rows.single['retail_price'], 38000);
  });

  test('inventory catalog includes inactive and zero-stock products', () async {
    await import(['name,retail_price', 'Zero stock item,1200']);
    final d = await PosDatabase.instance.db;
    await d.update(
      'products',
      {'active': 0},
      where: 'name = ?',
      whereArgs: ['Zero stock item'],
    );

    final products = await InventoryCatalog.search(d, '');
    expect(
      products.map((product) => product.name),
      contains('Zero stock item'),
    );
    final product = products.singleWhere((p) => p.name == 'Zero stock item');
    expect(product.stockCount, 0);
    expect(product.active, isFalse);
  });

  test('names match case- and whitespace-insensitively', () async {
    await import(['name,retail_price', 'Cement 50kg,38000']);
    final r = await import(['name,retail_price', '  cement   50KG ,39000']);
    expect(r.added, 0);
    expect(r.updated, 0);
    expect(r.skipped, 1);
  });

  test(
    'a barcode matches an item that was renamed in the spreadsheet',
    () async {
      await import(['name,retail_price,barcode', 'Sugar 1kg,4500,55501']);
      final r = await import([
        'name,retail_price,barcode',
        'Sugar 1 kg,4800,55501',
      ]);
      expect(r.updated, 0);
      expect(r.skipped, 1);
      final d = await PosDatabase.instance.db;
      expect((await d.query('products')).length, 1);
    },
  );

  test('an existing row is ignored even when columns are absent', () async {
    await import(['name,retail_price,unit,barcode', 'Salt 500g,2000,pc,77701']);
    // This file carries no unit and no barcode column at all.
    await import(['name,retail_price', 'Salt 500g,2200']);
    final row = await item('Salt 500g');
    expect(row['unit'], 'pc');
    expect(row['barcode'], '77701');
    expect(row['retail_price'], 2000);
  });

  test('a blank barcode cell does not wipe the barcode on file', () async {
    await import(['name,retail_price,barcode', 'Rice 1kg,5000,88801']);
    await import(['name,retail_price,barcode', 'Rice 1kg,5200,']);
    expect((await item('Rice 1kg'))['barcode'], '88801');
  });

  test('a new row with a blank barcode gets an auto-generated EAN-13', () async {
    final r = await import([
      'name,retail_price,limit_price,buying_cost,barcode',
      'Jembe Hoe,9000,8000,6000,',
      'Watering Can 10L,15000,12000,10000,',
    ]);
    expect(r.added, 2);
    final hoe = await item('Jembe Hoe');
    final can = await item('Watering Can 10L');
    expect(hoe['barcode'], matches(RegExp(r'^2902608\d{6}$')));
    expect(can['barcode'], matches(RegExp(r'^2902608\d{6}$')));
    expect(hoe['barcode'], isNot(can['barcode']));
  });

  test('a row with no name is skipped, not guessed at', () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price',
      ',9000',
      'Panga,9000',
    ]);
    expect(plan.toAdd, 1);
    expect(plan.skipped, 1);
    expect(plan.problems.single.reason, 'No item name');
  });

  test(
    'an unparseable price is reported instead of silently becoming zero',
    () async {
      final plan = await ItemMasterImport.previewLines([
        'name,retail_price',
        'Wheelbarrow,about 90k',
      ]);
      expect(plan.toAdd, 0);
      expect(plan.problems.single.reason, contains('not a number'));
    },
  );

  test(
    'a line with several bad numbers is one skipped row, not four',
    () async {
      final plan = await ItemMasterImport.previewLines([
        'name,retail_price,limit_price,buying_cost,low_stock_threshold',
        'Rake,lots,plenty,dunno,some',
      ]);
      expect(plan.skipped, 1);
      expect(
        plan.problems.single.reason,
        'Selling price is not a number: "lots"',
      );
    },
  );

  test(
    'a selling price under the buying cost is refused, as in the dialog',
    () async {
      final plan = await ItemMasterImport.previewLines([
        'name,retail_price,buying_cost',
        'Jerrycan,4000,5000',
      ]);
      expect(plan.toAdd, 0);
      expect(plan.problems.single.reason, contains('below the buying cost'));
    },
  );

  test('existing products are rejected before any price mutation', () async {
    await import([
      'name,retail_price,limit_price,buying_cost',
      'Sprayer,120000,110000,100000',
    ]);
    // Only the selling price is in this file, and it undercuts the stored
    // limit price — a figure this file never mentions.
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price',
      'Sprayer,90000',
    ]);
    expect(plan.toUpdate, 0);
    expect(
      plan.problems.single.reason,
      contains('existing product was changed'),
    );
  });

  test('an item repeated inside one file is added once', () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price',
      'Twine,3000',
      'Twine,3200',
    ]);
    expect(plan.toAdd, 1);
    expect(plan.problems.single.reason, contains('Repeated in this file'));
  });

  test('common spreadsheet headers are understood', () async {
    final r = await import([
      'Item Name,Selling Price,UOM,Reorder Level,SKU',
      'Beans 1kg,4200,kg,12,99901',
    ]);
    expect(r.added, 1);
    final row = await item('Beans 1kg');
    expect(row['retail_price'], 4200);
    expect(row['unit'], 'kg');
    expect(row['low_stock_threshold'], 12);
    expect(row['barcode'], '99901');
  });

  test('a file with no name column is rejected whole', () async {
    final plan = await ItemMasterImport.previewLines([
      'retail_price,unit',
      '4200,kg',
    ]);
    expect(plan.ok, isFalse);
    expect(plan.error, contains('name'));
  });

  test('an empty file is rejected', () async {
    final plan = await ItemMasterImport.previewLines(['', '   ']);
    expect(plan.ok, isFalse);
    expect(plan.error, 'File is empty');
  });

  test('a quoted cell may contain a comma', () async {
    await import([
      'name,category,retail_price',
      '"Seed, hybrid maize",Seed,9000',
    ]);
    expect((await item('Seed, hybrid maize'))['category'], 'Seed');
  });

  test(
    'quoted, thousands-separated money round-trips through import',
    () async {
      await import([
        'name,retail_price,limit_price,buying_cost',
        'Knapsack sprayer,"125,000.50","120,000.00","98,500.25"',
      ]);
      final row = await item('Knapsack sprayer');
      expect(row['retail_price'], 125000.50);
      expect(row['limit_price'], 120000.00);
      expect(row['buying_cost'], 98500.25);
    },
  );

  test('generated item template has raw and grouped money columns', () async {
    await import([
      'name,retail_price,limit_price,buying_cost',
      'Knapsack sprayer,125000.50,120000,98500.25',
    ]);
    final temp = await Directory.systemTemp.createTemp('agri_template');
    final path = '${temp.path}/items.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final header = CsvCodec.decodeRow(lines.first);
    final row = CsvCodec.decodeRow(lines[1]);

    expect(header, contains('retail_price'));
    expect(header, contains('retail_price_formatted'));
    expect(row[header.indexOf('retail_price')], '125000.5');
    expect(row[header.indexOf('retail_price_formatted')], '125,000.50');
    expect(lines[1], contains('"125,000.50"'));
    expect(row.length, header.length);
  });

  test('the import is written to the audit log', () async {
    await import(['name,retail_price', 'Watering can,15000']);
    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'audit_log',
      where: 'action = ?',
      whereArgs: ['item_master_import'],
    );
    expect(rows, isNotEmpty);
    expect(rows.last['details'], contains('1 added'));
  });

  test(
    'initial stock for a new product posts stock, history and books',
    () async {
      final r = await import([
        'name,retail_price,limit_price,buying_cost,initial_stock',
        'NPK 25kg,150000,140000,120000,3',
      ]);
      expect(r.added, 1);
      expect((await item('NPK 25kg'))['stock_count'], 3);
      final d = await PosDatabase.instance.db;
      expect(await d.query('stock_moves'), hasLength(1));
      expect(await d.query('product_changes'), hasLength(1));
      final tb = await Ledger.trialBalance();
      expect(tb.firstWhere((b) => b.code == Ledger.inventory).balance, 360000);
      expect(await journalLines(), 2);
    },
  );
}
