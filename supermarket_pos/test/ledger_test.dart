import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:supermarket_pos/config/pos_config.dart';
import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/services/ledger.dart';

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
    final tmp = await Directory.systemTemp.createTemp('super_ledger');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    TheyeStorage.overrideRootForTesting(tmp);
  });

  Future<double> unbalance() async {
    final d = await PosDatabase.instance.db;
    final r = await d.rawQuery(
        'SELECT COALESCE(SUM(debit),0) dr, COALESCE(SUM(credit),0) cr FROM journal_lines');
    return (r.first['dr'] as num).toDouble() - (r.first['cr'] as num).toDouble();
  }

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
      receiptNo: 'RCP-S1',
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
      receiptNo: 'RCP-S2',
      channel: 'loan',
      total: 5000,
      costOfGoods: 2000,
      operator: 'tester',
      cashNow: 1500,
    );
    expect(await unbalance(), closeTo(0, 0.01));
    final tb = await Ledger.trialBalance();
    expect(tb.firstWhere((b) => b.code == Ledger.receivable).balance,
        closeTo(3500, 0.01));
  });

  test('inventory check agrees after a stock purchase posting', () async {
    final d = await PosDatabase.instance.db;
    await d.delete('journal_lines');
    await d.delete('journal_entries');
    await d.delete('stock_moves');
    await d.delete('products');

    final id = await d.insert('products', {
      'name': 'Sugar 1kg',
      'category': 'Groceries',
      'unit': 'pc',
      'buying_cost': 4000,
      'limit_price': 4300,
      'retail_price': 4500,
      'stock_count': 2,
      'low_stock_threshold': 5,
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
    await d.insert('stock_moves', {
      'product_id': id,
      'flow': 'in',
      'volume': 2,
      'unit_cost': 4000,
      'operator': 'tester',
      'reason': 'restock',
      'at': DateTime.now().toIso8601String(),
    });
    await Ledger.postStockPurchase(
      value: 8000,
      memo: 'restock Sugar 1kg',
      operator: 'tester',
    );

    final check = await Ledger.inventoryCheck();
    expect(check.physicalValue, closeTo(8000, 0.01));
    expect(check.journalValue, closeTo(8000, 0.01));
    expect(check.expectedValue, closeTo(8000, 0.01));
    expect(check.balanced, isTrue);
  });
}
