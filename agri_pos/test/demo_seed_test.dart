import 'dart:io';

import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/services/demo_seed.dart';
import 'package:agri_pos/services/inventory_catalog.dart';
import 'package:agri_pos/services/ledger.dart';
import 'package:agri_pos/services/manager_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database database;
  late SeedSummary summary;

  Future<int> count(String sql) async =>
      ((await database.rawQuery(sql)).single.values.first as num).toInt();

  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('agri_demo_seed');
    TheyeStorage.overrideRootForTesting(root);
    database = await PosDatabase.instance.db;
    await database.insert('commodity_catalog', {
      'name': 'Preserved reference item',
      'active_ingredient': '',
      'type': 'test',
      'pack_size': '1 pack',
      'category': 'test',
    });
    summary = await AgriDemoSeed.resetAndSeed(
      database,
      taxEnabled: true,
      vatRate: 18,
    );
  });

  test('tracks real lots and Dodo Force scenario product', () async {
    expect(
      await count('SELECT COUNT(*) FROM inventory_lots'),
      greaterThan(200),
    );
    expect(
      await count(
        "SELECT COUNT(*) FROM products WHERE tag LIKE '%${AgriDemoSeed.dodoSku}%'",
      ),
      1,
    );
    final dodo = (await database.query(
      'products',
      where: 'barcode = ?',
      whereArgs: [AgriDemoSeed.dodoBarcode],
    )).single;
    expect(
      dodo['buying_cost'],
      isNot(AgriDemoSeed.dodoBuy),
    ); // WAC after restocks
    expect(dodo['limit_price'], AgriDemoSeed.dodoFloor);
    expect(dodo['retail_price'], AgriDemoSeed.dodoRetail);
    final lotCodes = (await database.query(
      'inventory_lots',
      columns: ['lot_code'],
      where: 'product_id = ?',
      whereArgs: [dodo['id']],
    )).map((row) => row['lot_code'] as String).toSet();
    expect(
      lotCodes,
      containsAll([
        'LOT-DODO-OPEN',
        'LOT-DODO-CHEAP',
        'LOT-DODO-DEAR',
        'LOT-DODO-NEAR',
        'LOT-DODO-EXPIRED',
      ]),
    );
    expect(
      await count(
        "SELECT COUNT(*) FROM sale_items WHERE override_kind != 'none'",
      ),
      2,
    );
    expect(
      await count(
        "SELECT COUNT(*) FROM audit_log WHERE details LIKE 'ORANGE%'",
      ),
      greaterThanOrEqualTo(2),
    );
  });

  test('loads exactly 200 unique, complete and valid products', () async {
    final rows = await database.query('products');
    expect(rows, hasLength(200));
    expect(summary.products, 200);
    String normalized(Object? value) =>
        value.toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    expect(rows.map((row) => normalized(row['name'])).toSet(), hasLength(200));
    expect(rows.map((row) => row['barcode']).toSet(), hasLength(200));
    final skus = rows
        .map((row) => (row['tag'] as String).split('|').first.trim())
        .toList();
    expect(skus.toSet(), hasLength(200));

    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      expect((row['name'] as String).trim(), isNotEmpty);
      expect((row['category'] as String).trim(), isNotEmpty);
      expect((row['unit'] as String).trim(), isNotEmpty);
      expect((row['name'] as String), contains(' — '));
      expect((row['name'] as String), contains(' · SKU ${skus[index]}'));
      expect(skus[index], matches(RegExp(r'^AG-[A-Z]{3}-\d{2}-\d{2}$')));
      expect(
        (row['tag'] as String),
        anyOf(contains('LOT-2026-'), contains('LOT-DODO-')),
      );
      expect((row['barcode'] as String), matches(RegExp(r'^\d{13}$')));
      final cost = (row['buying_cost'] as num).toDouble();
      final limit = (row['limit_price'] as num).toDouble();
      final retail = (row['retail_price'] as num).toDouble();
      expect(cost, greaterThan(0));
      expect(limit, greaterThanOrEqualTo(cost));
      expect(retail, greaterThanOrEqualTo(limit));
      expect((row['stock_count'] as num).toDouble(), greaterThanOrEqualTo(0));
      expect((row['low_stock_threshold'] as num).toDouble(), greaterThan(0));
    }
  });

  test('covers categories, units, stock levels and active states', () async {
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
    expect(row['categories'] as int, greaterThanOrEqualTo(9));
    expect(row['units'] as int, greaterThanOrEqualTo(8));
    expect(row['zero_stock'] as int, greaterThan(0));
    expect(row['low_stock'] as int, greaterThan(0));
    expect(row['high_stock'] as int, greaterThan(0));
    expect(row['inactive'] as int, greaterThan(0));
    expect(row['active'] as int, greaterThan(0));
  });

  test(
    'contains no-expiry, expired, near and future expiry scenarios',
    () async {
      final anchor = AgriDemoSeed.anchor.toIso8601String();
      final near = AgriDemoSeed.anchor
          .add(const Duration(days: 60))
          .toIso8601String();
      final future = AgriDemoSeed.anchor
          .add(const Duration(days: 180))
          .toIso8601String();
      final rows = await database.rawQuery(
        '''
      SELECT SUM(CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END) no_expiry,
             SUM(CASE WHEN expiry_date < ? THEN 1 ELSE 0 END) expired,
             SUM(CASE WHEN expiry_date >= ? AND expiry_date <= ?
                      THEN 1 ELSE 0 END) near_expiry,
             SUM(CASE WHEN expiry_date > ? THEN 1 ELSE 0 END) future_expiry
      FROM products
      ''',
        [anchor, anchor, near, future],
      );
      for (final key in [
        'no_expiry',
        'expired',
        'near_expiry',
        'future_expiry',
      ]) {
        expect(rows.single[key] as int, greaterThan(0), reason: key);
      }
    },
  );

  test('seeds weighted restocks and realistic operations', () async {
    final counts = await database.rawQuery('''
      SELECT
        (SELECT COUNT(*) FROM stock_moves WHERE reason LIKE 'supplier restock%')
          restocks,
        (SELECT COUNT(DISTINCT product_id) FROM stock_moves
          WHERE reason LIKE 'supplier restock%') restocked_products,
        (SELECT COUNT(*) FROM sales) sales,
        (SELECT COUNT(DISTINCT channel) FROM sales) payment_channels,
        (SELECT COUNT(*) FROM sale_items) sale_items,
        (SELECT COUNT(*) FROM expenses) expenses,
        (SELECT COUNT(*) FROM shifts) shifts,
        (SELECT COUNT(*) FROM loans WHERE status = 'open') open_loans,
        (SELECT COUNT(*) FROM loans WHERE status = 'cleared') cleared_loans,
        (SELECT COUNT(*) FROM loan_payments) loan_payments,
        (SELECT COUNT(*) FROM product_changes
          WHERE action = 'price_adjustment') price_edits,
        (SELECT COUNT(*) FROM product_changes
          WHERE action = 'stock_adjustment') corrections
    ''');
    final row = counts.single;
    expect(row['restocks'], 84);
    expect(row['restocked_products'], 41);
    expect(row['sales'], 16);
    expect(row['payment_channels'], 3);
    expect(row['sale_items'], 40);
    expect(row['expenses'], 6);
    expect(row['shifts'], 3);
    expect(row['open_loans'], 3);
    expect(row['cleared_loans'], 1);
    expect(row['loan_payments'], 4);
    expect(row['price_edits'], 20);
    expect(row['corrections'], 4);

    final weighted = await database.rawQuery('''
      SELECT p.id, p.buying_cost,
             o.unit_cost opening_cost,
             MIN(r.unit_cost) min_restock_cost,
             MAX(r.unit_cost) max_restock_cost,
             COUNT(r.id) restock_count
      FROM products p
      JOIN stock_moves o ON o.product_id = p.id
        AND o.reason LIKE 'seed opening inventory%'
      JOIN stock_moves r ON r.product_id = p.id
        AND r.reason LIKE 'supplier restock%'
      GROUP BY p.id, p.buying_cost, o.unit_cost
      HAVING COUNT(r.id) = 2
        AND MIN(r.unit_cost) < o.unit_cost
        AND MAX(r.unit_cost) > o.unit_cost
    ''');
    expect(weighted, hasLength(40));
    for (final product in weighted) {
      final average = (product['buying_cost'] as num).toDouble();
      expect(
        average,
        greaterThan((product['min_restock_cost'] as num).toDouble()),
      );
      expect(
        average,
        lessThan((product['max_restock_cost'] as num).toDouble()),
      );
    }
    final purchaseValues = await database.rawQuery(
      '''
      SELECT
        (SELECT COALESCE(SUM(volume * unit_cost), 0) FROM stock_moves
          WHERE reason LIKE 'supplier restock%') movement_value,
        (SELECT COALESCE(SUM(l.debit), 0)
          FROM journal_entries e
          JOIN journal_lines l ON l.entry_id = e.id
          WHERE e.type = 'purchase' AND l.account_code = ?) journal_value,
        (SELECT COUNT(*) FROM journal_entries WHERE type = 'purchase')
          purchase_entries
    ''',
      [Ledger.inventory],
    );
    expect(purchaseValues.single['purchase_entries'], 84);
    expect(
      (purchaseValues.single['journal_value'] as num).toDouble(),
      closeTo(
        (purchaseValues.single['movement_value'] as num).toDouble(),
        0.01,
      ),
    );
  });

  test('selling-price edits preserve historical sales and journals', () async {
    final changedSoldItems = await database.rawQuery('''
      SELECT DISTINCT p.id, p.retail_price current_price,
             i.unit_price historical_price
      FROM products p
      JOIN sale_items i ON i.product_id = p.id
      JOIN product_changes c ON c.product_id = p.id
        AND c.action = 'price_adjustment'
      WHERE ABS(p.retail_price - i.unit_price) > 0.001
    ''');
    expect(changedSoldItems, isNotEmpty);
    expect(
      await count(
        "SELECT COUNT(*) FROM product_changes "
        "WHERE action = 'price_adjustment' AND journal_entry_id IS NOT NULL",
      ),
      0,
    );
    final totals = await database.rawQuery(
      '''
      SELECT
        (SELECT COALESCE(SUM(total), 0) FROM sales) sales_total,
        (SELECT COALESCE(SUM(total), 0) FROM sale_items) line_total,
        (SELECT COALESCE(SUM(l.credit - l.debit), 0)
          FROM journal_entries e
          JOIN journal_lines l ON l.entry_id = e.id
          WHERE e.type = 'sale'
            AND l.account_code IN (?, ?)) banked_revenue
    ''',
      [Ledger.salesRevenue, Ledger.vatPayable],
    );
    expect(
      (totals.single['line_total'] as num).toDouble(),
      closeTo((totals.single['sales_total'] as num).toDouble(), 0.01),
    );
    expect(
      (totals.single['banked_revenue'] as num).toDouble(),
      closeTo((totals.single['sales_total'] as num).toDouble(), 0.01),
    );
  });

  test('credit examples cover open, partial, paid and overdue', () async {
    final now = DateTime.utc(2026, 8, 8, 12).toIso8601String();
    final states = await database.rawQuery('''
      SELECT l.customer_name, l.status, l.balance, l.cash_paid, l.pledged_date,
             COUNT(p.id) payment_count
      FROM loans l
      LEFT JOIN loan_payments p ON p.loan_id = l.id
      GROUP BY l.id
      ORDER BY l.id
      ''');
    expect(states, hasLength(4));
    final open = states.singleWhere(
      (row) =>
          row['status'] == 'open' &&
          row['payment_count'] == 0 &&
          (row['pledged_date'] as String).compareTo(now) > 0,
    );
    final partial = states.singleWhere(
      (row) =>
          row['status'] == 'open' &&
          (row['payment_count'] as int) > 0 &&
          (row['pledged_date'] as String).compareTo(now) > 0,
    );
    final paid = states.singleWhere((row) => row['status'] == 'cleared');
    final overdue = states.singleWhere(
      (row) =>
          row['status'] == 'open' &&
          (row['pledged_date'] as String).compareTo(now) < 0,
    );
    expect(open['balance'] as num, greaterThan(0));
    expect(partial['balance'] as num, greaterThan(0));
    expect((paid['balance'] as num).toDouble(), closeTo(0, 0.01));
    expect(overdue['balance'] as num, greaterThan(0));

    final receivable = await database.rawQuery(
      'SELECT COALESCE(SUM(debit - credit), 0) value '
      'FROM journal_lines WHERE account_code = ?',
      [Ledger.receivable],
    );
    final balances = await database.rawQuery(
      'SELECT COALESCE(SUM(balance), 0) value FROM loans',
    );
    expect(
      (receivable.single['value'] as num).toDouble(),
      closeTo((balances.single['value'] as num).toDouble(), 0.01),
    );
  });

  test('screen repository queries expose current test activity', () async {
    final today = DateTime(2026, 8, 8);
    final tomorrow = today.add(const Duration(days: 1));
    final ledgerRows = await database.query(
      'sales',
      where: 'at >= ? AND at < ?',
      whereArgs: [today.toIso8601String(), tomorrow.toIso8601String()],
    );
    expect(ledgerRows, hasLength(3));
    expect(ledgerRows.map((row) => row['channel']).toSet(), {
      'cash',
      'mobile',
      'loan',
    });

    final visibleLoans = await database.rawQuery('''
      SELECT l.*, s.receipt_no FROM loans l
      JOIN sales s ON s.id = l.sale_id
      WHERE l.status = 'open'
      ORDER BY l.at DESC
    ''');
    expect(visibleLoans, hasLength(3));
    expect(await count('SELECT COUNT(*) FROM expenses'), 6);
    expect(
      await count('SELECT COUNT(*) FROM audit_log'),
      greaterThanOrEqualTo(9),
    );
    expect(await InventoryCatalog.search(database, ''), hasLength(200));

    final stats = await ManagerStatsService.load(
      now: DateTime(2026, 8, 8, 12),
      executor: database,
    );
    expect(stats.receiptsToday, 3);
    expect(stats.salesToday, greaterThan(0));
    expect(stats.salesWeek, greaterThan(0));
    expect(stats.expensesMonth, greaterThan(0));
    expect(stats.openLoans, 3);
    expect(stats.outstandingLoans, greaterThan(0));
    expect(stats.topProducts, isNotEmpty);

    final profit = await Ledger.profitAndLoss(
      from: DateTime(2026, 8, 1),
      to: DateTime(2026, 8, 8, 23, 59, 59),
    );
    expect(profit.revenue, greaterThan(0));
    expect(profit.costOfSales, greaterThan(0));
    expect(profit.expenses, greaterThan(0));
  });

  test('opening inventory, movements and ledger reconcile exactly', () async {
    expect(summary.openingInventory, greaterThan(0));
    expect(summary.openingCash, 300000000);
    expect(summary.journalDebits, closeTo(summary.journalCredits, 0.01));
    final reconciliation = await Ledger.inventoryReconciliation();
    expect(reconciliation.historyVariance, closeTo(0, 0.01));
    expect(reconciliation.journalVariance, closeTo(0, 0.01));
    expect(reconciliation.balanced, isTrue);

    final vat = await database.rawQuery(
      'SELECT COALESCE(SUM(credit - debit), 0) value '
      'FROM journal_lines WHERE account_code = ?',
      [Ledger.vatPayable],
    );
    expect((vat.single['value'] as num).toDouble(), greaterThan(0));
  });

  test(
    'repeat seed is deterministic and preserves accounts/config data',
    () async {
      final before = await database.rawQuery('''
      SELECT name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode, tag, active
      FROM products ORDER BY barcode
    ''');
      final staffBefore = await count('SELECT COUNT(*) FROM staff');
      final accountsBefore = await count('SELECT COUNT(*) FROM accounts');

      final second = await AgriDemoSeed.resetAndSeed(
        database,
        taxEnabled: true,
        vatRate: 18,
      );
      final after = await database.rawQuery('''
      SELECT name, category, unit, buying_cost, limit_price, retail_price,
             stock_count, low_stock_threshold, expiry_date, barcode, tag, active
      FROM products ORDER BY barcode
    ''');
      expect(after, before);
      expect(second.openingInventory, summary.openingInventory);
      expect(await count('SELECT COUNT(*) FROM staff'), staffBefore);
      expect(await count('SELECT COUNT(*) FROM accounts'), accountsBefore);
      expect(
        await count(
          "SELECT COUNT(*) FROM commodity_catalog "
          "WHERE name = 'Preserved reference item'",
        ),
        1,
      );
    },
  );
}
