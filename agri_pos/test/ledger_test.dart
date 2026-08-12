import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/accounting_export.dart';
import 'package:agri_pos/services/csv_codec.dart';
import 'package:agri_pos/services/inventory_transactions.dart';
import 'package:agri_pos/services/ledger.dart';

/// Points path_provider at a throwaway directory. PosDatabase resolves its file
/// through [TheyeStorage], so the storage root is overridden as well — without
/// that this test would post journal entries into the shop's real books.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

/// Proves the books engine works on the agri base after the v1 -> v2 migration
/// installs the ledger. The engine itself is the same file pharma_pos tests
/// exercise in depth; here we confirm the schema and postings land.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('agri_ledger');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    // PosDatabase resolves its file through TheyeStorage, whose default root is
    // the shop's real data folder — without this override these tests delete the
    // owner's live journal.
    TheyeStorage.overrideRootForTesting(tmp);
  });

  Future<double> unbalance() async {
    final d = await PosDatabase.instance.db;
    final r = await d.rawQuery(
      'SELECT COALESCE(SUM(debit),0) dr, COALESCE(SUM(credit),0) cr FROM journal_lines',
    );
    return (r.first['dr'] as num).toDouble() -
        (r.first['cr'] as num).toDouble();
  }

  setUp(() async {
    final d = await PosDatabase.instance.db;
    await d.delete('loan_payments');
    await d.delete('loans');
    await d.delete('sale_item_lots');
    await d.delete('sale_items');
    await d.delete('sale_payments');
    await d.delete('sales');
    await d.delete('product_changes');
    await d.delete('stock_moves');
    await d.delete('inventory_lots');
    await d.delete('products');
    await d.delete('inventory_baselines');
    await d.delete('journal_lines');
    await d.delete('journal_entries');
  });

  test('the migration seeds the chart of accounts', () async {
    final d = await PosDatabase.instance.db;
    final rows = await d.query('accounts');
    expect(rows.length, Ledger.chartOfAccounts.length);
  });

  test('a cash sale posts a balanced entry and the P&L adds up', () async {
    PosConfig.instance.profile = PosProfile()
      ..taxEnabled = true
      ..vatRate = 18;
    final d = await PosDatabase.instance.db;
    await d.delete('journal_lines');
    await d.delete('journal_entries');

    // 11,800 VAT-inclusive @18% -> 10,000 net + 1,800 VAT; goods cost 7,000.
    await Ledger.postSale(
      receiptNo: 'RCP-A1',
      channel: 'cash',
      total: 11800,
      costOfGoods: 7000,
      operator: 'tester',
    );
    expect(await unbalance(), closeTo(0, 0.01));

    final pl = await Ledger.profitAndLoss();
    expect(pl.revenue, closeTo(10000, 0.01));
    expect(pl.vatCollected, closeTo(1800, 0.01));
    expect(pl.grossProfit, closeTo(3000, 0.01));
  });

  test('a loan sale splits cash and debtor yet still balances', () async {
    final d = await PosDatabase.instance.db;
    await d.delete('journal_lines');
    await d.delete('journal_entries');
    await Ledger.postSale(
      receiptNo: 'RCP-A2',
      channel: 'loan',
      total: 5000,
      costOfGoods: 2000,
      operator: 'tester',
      cashNow: 1500,
    );
    expect(await unbalance(), closeTo(0, 0.01));
    final tb = await Ledger.trialBalance();
    expect(
      tb.firstWhere((b) => b.code == Ledger.receivable).balance,
      closeTo(3500, 0.01),
    );
  });

  test('a split card+cash sale posts balanced tenders', () async {
    final d = await PosDatabase.instance.db;
    await d.delete('journal_lines');
    await d.delete('journal_entries');
    await Ledger.postSale(
      receiptNo: 'RCP-SPLIT',
      channel: 'split',
      total: 10000,
      costOfGoods: 4000,
      operator: 'tester',
      tenders: const [
        (channel: 'cash', amount: 4000),
        (channel: 'card', amount: 6000),
      ],
    );
    expect(await unbalance(), closeTo(0, 0.01));
    final tb = await Ledger.trialBalance();
    expect(
      tb.firstWhere((b) => b.code == Ledger.cash).balance,
      closeTo(4000, 0.01),
    );
    expect(
      tb.firstWhere((b) => b.code == Ledger.cardBank).balance,
      closeTo(6000, 0.01),
    );
  });

  test(
    'restocks use weighted average and preserve purchase journals',
    () async {
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Seed',
          buyingCost: 100,
          limitPrice: 120,
          retailPrice: 150,
          stockCount: 10,
        ),
        operator: 'tester',
      );
      final d = await PosDatabase.instance.db;
      final before = Product.fromRow(
        (await d.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      final average = await InventoryTransactions.restock(
        product: before,
        quantity: 10,
        unitCost: 200,
        operator: 'tester',
        reason: 'supplier delivery',
      );
      expect(average, 150);
      final row = (await d.query(
        'products',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['stock_count'], 20);
      expect(row['buying_cost'], 150);
      final purchases = await d.rawQuery(
        '''
      SELECT l.debit FROM journal_entries e
      JOIN journal_lines l ON l.entry_id = e.id
      WHERE e.type = 'purchase' AND l.account_code = ?
      ORDER BY e.id''',
        [Ledger.inventory],
      );
      expect(purchases.map((r) => r['debit']), [1000.0, 2000.0]);
      expect((await Ledger.inventoryReconciliation()).balanced, isTrue);
      expect(await unbalance(), closeTo(0, 0.01));
      final csv = await AccountingExport.journalCsv(
        from: DateTime(2000),
        to: DateTime(2100),
      );
      expect(csv, contains('"1,000.00"'));
      expect(csv, contains('"2,000.00"'));
      final header = CsvCodec.decodeRow(csv.split('\n').first);
      final firstData = CsvCodec.decodeRow(csv.split('\n')[1]);
      expect(firstData.length, header.length);
      expect(firstData[header.indexOf('Debit')], '1000.00');
      expect(firstData[header.indexOf('Debit (formatted)')], '1,000.00');
      final trialCsv = await AccountingExport.trialBalanceCsv(
        from: DateTime(2000),
        to: DateTime(2100),
      );
      expect(trialCsv, contains('"3,000.00"'));
      final trialLines = trialCsv.trim().split('\n').map(CsvCodec.decodeRow);
      final inventoryRow = trialLines.firstWhere(
        (row) => row.first == Ledger.inventory,
      );
      expect(inventoryRow[5], '3000.00');
      expect(inventoryRow[8], '3,000.00');
    },
  );

  test(
    'cost correction revalues current stock without rewriting history',
    () async {
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Feed',
          buyingCost: 100,
          limitPrice: 120,
          retailPrice: 150,
          stockCount: 5,
        ),
        operator: 'tester',
      );
      final d = await PosDatabase.instance.db;
      final before = Product.fromRow(
        (await d.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      final after = Product.fromRow(before.toRow())..buyingCost = 110;
      await InventoryTransactions.editProduct(
        before: before,
        after: after,
        operator: 'tester',
      );
      final tb = await Ledger.trialBalance();
      expect(tb.firstWhere((b) => b.code == Ledger.inventory).balance, 550);
      final changes = await d.query(
        'product_changes',
        where: 'action = ?',
        whereArgs: ['price_adjustment'],
      );
      expect(changes.single['status'], 'attention');
      final csv = await AccountingExport.journalCsv(
        from: DateTime(2000),
        to: DateTime(2100),
      );
      expect(csv, contains('Action,Status,Change Field'));
      expect(csv, contains('price_adjustment,attention,buying_cost'));
      expect((await Ledger.inventoryReconciliation()).balanced, isTrue);
      expect(await unbalance(), closeTo(0, 0.01));
    },
  );

  test(
    'sale consumption keeps quantity, expected history and journal equal',
    () async {
      PosConfig.instance.profile = PosProfile()..taxEnabled = false;
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Maize seed',
          buyingCost: 100,
          limitPrice: 120,
          retailPrice: 150,
          stockCount: 10,
        ),
        operator: 'tester',
      );
      final d = await PosDatabase.instance.db;
      await d.transaction((txn) async {
        final saleId = await txn.insert('sales', {
          'receipt_no': 'RCP-STOCK-1',
          'at': DateTime(2026, 8, 8).toIso8601String(),
          'operator': 'tester',
          'channel': 'cash',
          'total': 300,
          'cash_received': 300,
          'change_due': 0,
        });
        final product = Product.fromRow(
          (await txn.query(
            'products',
            where: 'id = ?',
            whereArgs: [id],
          )).single,
        );
        final cost = await InventoryTransactions.recordSaleItems(
          executor: txn,
          saleId: saleId,
          receiptNo: 'RCP-STOCK-1',
          items: [CartItem(product, 2)],
          operator: 'tester',
          at: DateTime(2026, 8, 8),
        );
        await Ledger.postSale(
          receiptNo: 'RCP-STOCK-1',
          channel: 'cash',
          total: 300,
          costOfGoods: cost,
          operator: 'tester',
          executor: txn,
        );
      });

      final reconciliation = await Ledger.inventoryReconciliation();
      expect(reconciliation.physicalValue, 800);
      expect(reconciliation.expectedValue, 800);
      expect(reconciliation.journalValue, 800);
      expect(reconciliation.balanced, isTrue);
    },
  );

  test(
    'physical stock correction posts quantity and value atomically',
    () async {
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Animal feed',
          buyingCost: 200,
          limitPrice: 220,
          retailPrice: 250,
          stockCount: 5,
        ),
        operator: 'tester',
      );
      final d = await PosDatabase.instance.db;
      final product = Product.fromRow(
        (await d.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      await InventoryTransactions.adjustStock(
        product: product,
        newQuantity: 3,
        operator: 'tester',
        reason: 'damaged bags',
      );

      final reconciliation = await Ledger.inventoryReconciliation();
      expect(reconciliation.physicalValue, 600);
      expect(reconciliation.expectedValue, 600);
      expect(reconciliation.journalValue, 600);
      expect(reconciliation.balanced, isTrue);
      expect(await unbalance(), closeTo(0, 0.01));
    },
  );

  test(
    'legacy pre-journal stock requires and accepts an opening baseline',
    () async {
      final d = await PosDatabase.instance.db;
      final id = await d.insert('products', {
        'name': 'Legacy fertilizer',
        'category': '',
        'unit': 'bag',
        'buying_cost': 500,
        'limit_price': 550,
        'retail_price': 600,
        'stock_count': 4,
        'low_stock_threshold': 1,
        'active': 1,
        'created_at': DateTime(2025).toIso8601String(),
      });
      await d.insert('stock_moves', {
        'product_id': id,
        'flow': 'in',
        'volume': 10,
        'unit_cost': 400,
        'operator': 'legacy',
        'reason': 'initial stock',
        'at': DateTime(2025).toIso8601String(),
      });

      final before = await Ledger.inventoryReconciliation();
      expect(before.physicalValue, 2000);
      expect(before.expectedValue, 4000);
      expect(before.journalValue, 0);
      expect(before.hasLegacyEvidence, isTrue);
      expect(before.balanced, isFalse);

      await Ledger.establishInventoryOpeningBalance(operator: 'manager');
      final after = await Ledger.inventoryReconciliation();
      expect(after.physicalValue, 2000);
      expect(after.expectedValue, 2000);
      expect(after.journalValue, 2000);
      expect(after.balanced, isTrue);
      expect(
        (await d.query(
          'products',
          where: 'id = ?',
          whereArgs: [id],
        )).single['stock_count'],
        4,
      );
    },
  );
}
