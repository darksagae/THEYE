import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/csv_codec.dart';
import 'package:pharma_pos/services/item_master_import.dart';
import 'package:pharma_pos/services/ledger.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('pharma_items');
    TheyeStorage.overrideRootForTesting(tmp);
    await PosDatabase.instance.closeForTesting();
    PosConfig.instance.profile = PosProfile()..defaultLowStockThreshold = 5;
  });

  setUp(() async {
    final d = await PosDatabase.instance.db;
    await d.delete('sale_items');
    await d.delete('sales');
    await d.delete('product_changes');
    await d.delete('stock_moves');
    await d.delete('inventory_baselines');
    await d.delete('products');
    await d.delete('journal_lines');
    await d.delete('journal_entries');
    await d.delete('audit_log');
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

  String expiry([int days = 400]) =>
      DateTime.now().add(Duration(days: days)).toIso8601String().split('T').first;

  test(
    'a header row imports names, prices, batch, expiry, barcodes',
    () async {
      final r = await import([
        'name,category,retail_price,limit_price,buying_cost,'
            'low_stock_threshold,barcode,batch_no,expiry_date',
        'Amoxicillin 500 mg capsule,Antibiotics,1500,1200,800,10,'
            '6009800100015,B-100,${expiry()}',
      ]);
      expect(r.added, 1);
      expect(r.updated, 0);

      final row = await item('Amoxicillin 500 mg capsule');
      expect(row['category'], 'Antibiotics');
      expect(row['retail_price'], 1500);
      expect(row['limit_price'], 1200);
      expect(row['buying_cost'], 800);
      expect(row['low_stock_threshold'], 10);
      expect(row['barcode'], '6009800100015');
      expect(row['batch_no'], 'B-100');
      expect(row['active'], 1);
    },
  );

  test(
    'importing without initial_stock never creates stock or journal entries',
    () async {
      await import([
        'name,retail_price,batch_no,expiry_date',
        'Panadol 500 mg tablet,500,B-1,${expiry()}',
        'ORS sachet,300,B-2,${expiry()}',
      ]);
      final d = await PosDatabase.instance.db;

      final stocked = await d.rawQuery(
        'SELECT COALESCE(SUM(stock_count),0) s FROM products',
      );
      expect((stocked.first['s'] as num).toDouble(), 0);
      expect(await d.query('stock_moves'), isEmpty);
      expect(await journalLines(), 0);
    },
  );

  test('a missing reorder level falls back to the configured default', () async {
    await import([
      'name,retail_price,batch_no,expiry_date',
      'Zinc 20 mg tablet,400,B-9,${expiry()}',
    ]);
    expect((await item('Zinc 20 mg tablet'))['low_stock_threshold'], 5);
  });

  test('re-importing cannot mutate or duplicate an existing medicine', () async {
    await import([
      'name,retail_price,batch_no,expiry_date',
      'Metformin 500 mg tablet,800,B-1,${expiry()}',
    ]);
    final r = await import([
      'name,retail_price,batch_no,expiry_date',
      'Metformin 500 mg tablet,950,B-1,${expiry()}',
    ]);
    expect(r.added, 0);
    expect(r.updated, 0);
    expect(r.skipped, 1);

    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'products',
      where: 'name = ?',
      whereArgs: ['Metformin 500 mg tablet'],
    );
    expect(rows.length, 1);
    expect(rows.single['retail_price'], 800);
  });

  test('names match case- and whitespace-insensitively', () async {
    await import([
      'name,retail_price,batch_no,expiry_date',
      'Ceftriaxone 1 g vial,12000,B-1,${expiry()}',
    ]);
    final r = await import([
      'name,retail_price,batch_no,expiry_date',
      '  ceftriaxone   1 G vial ,13000,B-1,${expiry()}',
    ]);
    expect(r.added, 0);
    expect(r.skipped, 1);
  });

  test('a barcode matches an item that was renamed in the spreadsheet', () async {
    await import([
      'name,retail_price,barcode,batch_no,expiry_date',
      'Sugar-free cough syrup,4500,55501,B-1,${expiry()}',
    ]);
    final r = await import([
      'name,retail_price,barcode,batch_no,expiry_date',
      'Cough syrup SF,4800,55501,B-1,${expiry()}',
    ]);
    expect(r.updated, 0);
    expect(r.skipped, 1);
    final d = await PosDatabase.instance.db;
    expect((await d.query('products')).length, 1);
  });

  test('a blank barcode cell does not wipe the barcode on file', () async {
    await import([
      'name,retail_price,barcode,batch_no,expiry_date',
      'Ibuprofen 400 mg tablet,5000,88801,B-1,${expiry()}',
    ]);
    await import([
      'name,retail_price,barcode,batch_no,expiry_date',
      'Ibuprofen 400 mg tablet,5200,,B-1,${expiry()}',
    ]);
    expect((await item('Ibuprofen 400 mg tablet'))['barcode'], '88801');
  });

  test('a new row with a blank barcode gets an auto-generated EAN-13', () async {
    final r = await import([
      'name,retail_price,limit_price,buying_cost,barcode,batch_no,expiry_date',
      'Jembe syrup,9000,8000,6000,,B-A,${expiry()}',
      'Watering can lotion,15000,12000,10000,,B-B,${expiry()}',
    ]);
    expect(r.added, 2);
    final a = await item('Jembe syrup');
    final b = await item('Watering can lotion');
    expect(a['barcode'], matches(RegExp(r'^2902608\d{6}$')));
    expect(b['barcode'], matches(RegExp(r'^2902608\d{6}$')));
    expect(a['barcode'], isNot(b['barcode']));
  });

  test('a row with no name is skipped, not guessed at', () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price,batch_no,expiry_date',
      ',9000,B-1,${expiry()}',
      'Panga gel,9000,B-2,${expiry()}',
    ]);
    expect(plan.toAdd, 1);
    expect(plan.skipped, 1);
    expect(plan.problems.single.reason, 'No medicine name');
  });

  test('missing batch or expiry is refused for new medicines', () async {
    final noBatch = await ItemMasterImport.previewLines([
      'name,retail_price,expiry_date',
      'Aspirin 100 mg,900,${expiry()}',
    ]);
    expect(noBatch.toAdd, 0);
    expect(noBatch.problems.single.reason, contains('Batch number'));

    final noExpiry = await ItemMasterImport.previewLines([
      'name,retail_price,batch_no',
      'Aspirin 100 mg,900,B-1',
    ]);
    expect(noExpiry.toAdd, 0);
    expect(noExpiry.problems.single.reason, contains('Expiry date'));
  });

  test(
    'an unparseable price is reported instead of silently becoming zero',
    () async {
      final plan = await ItemMasterImport.previewLines([
        'name,retail_price,batch_no,expiry_date',
        'Wheelbarrow gel,about 90k,B-1,${expiry()}',
      ]);
      expect(plan.toAdd, 0);
      expect(plan.problems.single.reason, contains('not a number'));
    },
  );

  test(
    'a selling price under the buying cost is refused, as in the dialog',
    () async {
      final plan = await ItemMasterImport.previewLines([
        'name,retail_price,buying_cost,batch_no,expiry_date',
        'Jerrycan syrup,4000,5000,B-1,${expiry()}',
      ]);
      expect(plan.toAdd, 0);
      expect(plan.problems.single.reason, contains('below the unit cost'));
    },
  );

  test('pack columns derive unit prices and initial stock from packs', () async {
    PosConfig.instance.profile.sellingMode = SellingMode.wholesale;
    final r = await import([
      'name,generic_name,form,strength,usage,description,'
          'qty_per_pack,pack_cost,pack_sale_price,pack_qty,'
          'batch_no,expiry_date,supplier',
      'Wholesalicin,Paracetamol,Tablet,500 mg,Fever,Pain relief,'
          '10,10000,15000,3,B-W1,${expiry()},Medisupply',
    ]);
    expect(r.added, 1);
    final row = await item('Wholesalicin 500 mg Tablet');
    expect(row['generic_name'], 'Paracetamol');
    expect(row['form'], 'Tablet');
    expect(row['strength'], '500 mg');
    expect(row['usage_text'], 'Fever');
    expect(row['description'], 'Pain relief');
    expect(row['qty_per_pack'], 10);
    expect(row['pack_cost'], 10000);
    expect(row['pack_sale_price'], 15000);
    expect(row['buying_cost'], 1000);
    expect(row['retail_price'], 1500);
    expect(row['stock_count'], 30);
    expect(row['supplier'], 'Medisupply');
    PosConfig.instance.profile.sellingMode = SellingMode.retail;
  });

  test('an item repeated inside one file is added once', () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price,batch_no,expiry_date',
      'Twine bandage,3000,B-1,${expiry()}',
      'Twine bandage,3200,B-2,${expiry()}',
    ]);
    expect(plan.toAdd, 1);
    expect(plan.problems.single.reason, contains('Repeated in this file'));
  });

  test('common spreadsheet headers are understood', () async {
    final r = await import([
      'Medicine Name,Selling Price,Batch,Expiry,SKU,Reorder Level',
      'Beans tonic,4200,LOT-9,${expiry()},99901,12',
    ]);
    expect(r.added, 1);
    final row = await item('Beans tonic');
    expect(row['retail_price'], 4200);
    expect(row['low_stock_threshold'], 12);
    expect(row['barcode'], '99901');
    expect(row['batch_no'], 'LOT-9');
  });

  test('form and strength enrich the medicine display name', () async {
    final r = await import([
      'name,form,strength,retail_price,batch_no,expiry_date',
      'Amoxil,Capsule,500 mg,1500,B-1,${expiry()}',
    ]);
    expect(r.added, 1);
    expect(await item('Amoxil 500 mg Capsule'), isNotNull);
  });

  test('a file with no name column is rejected whole', () async {
    final plan = await ItemMasterImport.previewLines([
      'retail_price,batch_no',
      '4200,B-1',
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
      'name,category,retail_price,batch_no,expiry_date',
      '"Seed, hybrid syrup",Seed,9000,B-1,${expiry()}',
    ]);
    expect((await item('Seed, hybrid syrup'))['category'], 'Seed');
  });

  test('quoted, thousands-separated money round-trips through import', () async {
    await import([
      'name,retail_price,limit_price,buying_cost,batch_no,expiry_date',
      'Knapsack inhaler,"125,000.50","120,000.00","98,500.25",B-1,${expiry()}',
    ]);
    final row = await item('Knapsack inhaler');
    expect(row['retail_price'], 125000.50);
    expect(row['limit_price'], 120000.00);
    expect(row['buying_cost'], 98500.25);
  });

  test('generated item template has raw and grouped money columns', () async {
    await import([
      'name,retail_price,limit_price,buying_cost,batch_no,expiry_date',
      'Knapsack inhaler,125000.50,120000,98500.25,B-1,${expiry()}',
    ]);
    final temp = await Directory.systemTemp.createTemp('pharma_template');
    final path = '${temp.path}/items.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final header = CsvCodec.decodeRow(lines.first);
    final row = CsvCodec.decodeRow(lines[1]);

    expect(header, contains('retail_price'));
    expect(header, contains('retail_price_formatted'));
    expect(header, contains('batch_no'));
    expect(header, contains('expiry_date'));
    expect(row[header.indexOf('retail_price')], '125000.5');
    expect(row[header.indexOf('retail_price_formatted')], '125,000.50');
    expect(row.length, header.length);
  });

  test('the import is written to the audit log', () async {
    await import([
      'name,retail_price,batch_no,expiry_date',
      'Watering can lotion,15000,B-1,${expiry()}',
    ]);
    final d = await PosDatabase.instance.db;
    final rows = await d.query(
      'audit_log',
      where: 'action = ?',
      whereArgs: ['item_master_import'],
    );
    expect(rows, isNotEmpty);
    expect(rows.last['details'], contains('1 added'));
  });

  test('existing medicines are rejected before any price mutation', () async {
    await import([
      'name,retail_price,limit_price,buying_cost,batch_no,expiry_date',
      'Sprayer gel,120000,110000,100000,B-1,${expiry()}',
    ]);
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price,batch_no,expiry_date',
      'Sprayer gel,90000,B-1,${expiry()}',
    ]);
    expect(plan.toUpdate, 0);
    expect(
      plan.problems.single.reason,
      contains('existing medicine was changed'),
    );
  });

  test('unchanged protected reference rows stay untouched on re-import',
      () async {
    await import([
      'name,retail_price,limit_price,buying_cost,batch_no,expiry_date,initial_stock',
      'Panadol Extra,1200,1000,700,B-9,${expiry()},2',
    ]);
    final temp = await Directory.systemTemp.createTemp('pharma_ref');
    final path = '${temp.path}/items.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final plan = await ItemMasterImport.previewLines(lines);
    expect(plan.toAdd, 0);
    expect(plan.toUpdate, 0);
    expect(plan.problems, isNotEmpty);
    expect(
      plan.problems.first.reason,
      contains('Protected reference row'),
    );
    expect((await item('Panadol Extra'))['retail_price'], 1200);
    expect((await item('Panadol Extra'))['stock_count'], 2);
  });

  test('edited protected reference hash is refused with a clear reason',
      () async {
    await import([
      'name,retail_price,batch_no,expiry_date',
      'Zinc syrup,400,B-1,${expiry()}',
    ]);
    final temp = await Directory.systemTemp.createTemp('pharma_edit');
    final path = '${temp.path}/items.csv';
    await ItemMasterImport.writeTemplate(destination: path);
    final lines = await File(path).readAsLines();
    final header = CsvCodec.decodeRow(lines.first);
    final row = CsvCodec.decodeRow(lines[1]);
    row[header.indexOf('retail_price')] = '999';
    final plan = await ItemMasterImport.previewLines([
      lines.first,
      CsvCodec.encodeRow(row),
    ]);
    expect(plan.toAdd, 0);
    expect(
      plan.problems.single.reason,
      contains('existing medicine was changed'),
    );
  });

  test(
    'initial stock for a new medicine posts stock, history and books',
    () async {
      final r = await import([
        'name,retail_price,limit_price,buying_cost,initial_stock,batch_no,expiry_date',
        'NPK tonic,150000,140000,120000,3,B-1,${expiry()}',
      ]);
      expect(r.added, 1);
      expect((await item('NPK tonic'))['stock_count'], 3);
      final d = await PosDatabase.instance.db;
      expect(await d.query('stock_moves'), hasLength(1));
      expect(await d.query('product_changes'), hasLength(1));
      final tb = await Ledger.trialBalance();
      expect(tb.firstWhere((b) => b.code == Ledger.inventory).balance, 360000);
      expect(await journalLines(), 2);
    },
  );

  test('dd/MM/yyyy expiry dates are accepted', () async {
    final future = DateTime.now().add(const Duration(days: 500));
    final ddMmYyyy =
        '${future.day.toString().padLeft(2, '0')}/'
        '${future.month.toString().padLeft(2, '0')}/'
        '${future.year}';
    final r = await import([
      'name,retail_price,batch_no,expiry_date',
      'Date format gel,1000,B-1,$ddMmYyyy',
    ]);
    expect(r.added, 1);
    final row = await item('Date format gel');
    final parsed = DateTime.parse(row['expiry_date'] as String);
    expect(parsed.year, future.year);
    expect(parsed.month, future.month);
    expect(parsed.day, future.day);
  });
}
