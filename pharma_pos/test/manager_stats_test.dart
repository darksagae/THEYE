import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/manager_stats.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final temp = await Directory.systemTemp.createTemp('pharma_stats');
    TheyeStorage.overrideRootForTesting(temp);
    await PosDatabase.instance.closeForTesting();
  });

  test('populated manager statistics use bounded local date ranges', () async {
    final db = await PosDatabase.instance.db;
    final now = DateTime(2026, 8, 8, 10);
    final productId = await db.insert('products', {
      'name': 'Amoxicillin 500mg',
      'category': 'Antibiotic',
      'buying_cost': 1000,
      'limit_price': 1200,
      'retail_price': 1500,
      'stock_count': 4,
      'low_stock_threshold': 5,
      'expiry_date': DateTime(2026, 8, 20).toIso8601String(),
      'active': 1,
      'created_at': now.toIso8601String(),
    });
    final saleId = await db.insert('sales', {
      'receipt_no': 'RCP-STATS-1',
      'at': DateTime(2026, 8, 8, 9).toIso8601String(),
      'operator': 'manager',
      'channel': 'cash',
      'total': 3000,
      'cash_received': 3000,
      'change_due': 0,
    });
    await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': productId,
      'name': 'Amoxicillin 500mg',
      'qty': 2,
      'unit_price': 1500,
      'total': 3000,
    });
    await db.insert('expenses', {
      'description': 'Transport',
      'category': 'general',
      'amount': 500,
      'operator': 'manager',
      'at': DateTime(2026, 8, 2).toIso8601String(),
    });
    await db.insert('loans', {
      'sale_id': saleId,
      'customer_name': 'Customer',
      'contact': '0700000000',
      'cash_paid': 1000,
      'balance': 2000,
      'pledged_date': DateTime(2026, 8, 20).toIso8601String(),
      'status': 'open',
      'at': DateTime(2026, 8, 8).toIso8601String(),
    });

    final stats = await ManagerStatsService.load(now: now, executor: db);

    expect(stats.salesToday, 3000);
    expect(stats.salesWeek, 3000);
    expect(stats.receiptsToday, 1);
    expect(stats.expensesMonth, 500);
    expect(stats.openLoans, 1);
    expect(stats.outstandingLoans, 2000);
    expect(stats.catalogItems, 1);
    expect(stats.stockedItems, 1);
    expect(stats.lowStock, 1);
    expect(stats.expiringSoon, 1);
    expect(stats.topProducts.single.name, 'Amoxicillin 500mg');
    expect(stats.topProducts.single.quantity, 2);
  });
}
