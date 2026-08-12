import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/accounting_export.dart';
import 'package:pharma_pos/services/item_master_import.dart';
import 'package:pharma_pos/services/ledger.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('pharma_books');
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
  });

  String expiry([int days = 400]) =>
      DateTime.now().add(Duration(days: days)).toIso8601String().split('T').first;

  test('CSV initial stock keeps inventory reconciliation balanced', () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price,limit_price,buying_cost,initial_stock,batch_no,expiry_date',
      'ORS sachet,500,400,200,10,B-1,${expiry()}',
    ]);
    await ItemMasterImport.apply(plan, 'tester');

    final reconciliation = await Ledger.inventoryReconciliation();
    expect(reconciliation.balanced, isTrue);
    expect(reconciliation.physicalValue, 2000);
    expect(reconciliation.journalValue, 2000);
    expect(reconciliation.untrackedProducts, 0);
  });

  test('legacy stock without journals can establish an opening balance',
      () async {
    final d = await PosDatabase.instance.db;
    await d.insert('products', {
      'name': 'Legacy syrup',
      'category': '',
      'buying_cost': 1000,
      'limit_price': 1200,
      'retail_price': 1500,
      'stock_count': 5,
      'low_stock_threshold': 5,
      'expiry_date': DateTime.now().add(const Duration(days: 200)).toIso8601String(),
      'barcode': null,
      'tag': '',
      'batch_no': 'LEG-1',
      'sales_ledger': '',
      'reorder_qty': 0,
      'supplier': '',
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });

    final before = await Ledger.inventoryReconciliation();
    expect(before.balanced, isFalse);
    expect(before.canEstablishOpeningBalance, isTrue);

    await Ledger.establishInventoryOpeningBalance(operator: 'tester');
    final after = await Ledger.inventoryReconciliation();
    expect(after.balanced, isTrue);
    expect(after.journalValue, 5000);
  });

  test('journal CSV includes formatted money and inventory change rows',
      () async {
    final plan = await ItemMasterImport.previewLines([
      'name,retail_price,limit_price,buying_cost,initial_stock,batch_no,expiry_date',
      'Zinc 20 mg,800,700,500,2,B-2,${expiry()}',
    ]);
    await ItemMasterImport.apply(plan, 'tester');

    final now = DateTime.now();
    final csv = await AccountingExport.journalCsv(
      from: DateTime(now.year - 1),
      to: DateTime(now.year + 1),
    );
    expect(csv, contains('Debit (formatted)'));
    expect(csv, contains('inventory_change'));
    expect(csv, contains('Zinc 20 mg'));
    expect(csv, contains('1,000.00'));
  });
}
