import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/pos_database.dart';

class ManagerStats {
  final double salesToday;
  final double salesWeek;
  final double expensesMonth;
  final double outstandingLoans;
  final int receiptsToday;
  final int openLoans;
  final int lowStock;
  final int expiringSoon;
  final int catalogItems;
  final int stockedItems;
  final List<ManagerTopProduct> topProducts;

  const ManagerStats({
    required this.salesToday,
    required this.salesWeek,
    required this.expensesMonth,
    required this.outstandingLoans,
    required this.receiptsToday,
    required this.openLoans,
    required this.lowStock,
    required this.expiringSoon,
    required this.catalogItems,
    required this.stockedItems,
    required this.topProducts,
  });

  bool get hasActivity =>
      receiptsToday > 0 ||
      salesWeek != 0 ||
      expensesMonth != 0 ||
      openLoans > 0 ||
      catalogItems > 0;
}

class ManagerTopProduct {
  final String name;
  final double quantity;
  final double total;

  const ManagerTopProduct({
    required this.name,
    required this.quantity,
    required this.total,
  });
}

class ManagerStatsService {
  ManagerStatsService._();

  static Future<ManagerStats> load({
    DateTime? now,
    DatabaseExecutor? executor,
  }) async {
    final d = executor ?? await PosDatabase.instance.db;
    final localNow = (now ?? DateTime.now()).toLocal();
    final dayStart = DateTime(localNow.year, localNow.month, localNow.day);
    final tomorrow = dayStart.add(const Duration(days: 1));
    final weekStart = dayStart.subtract(Duration(days: localNow.weekday - 1));
    final nextWeek = weekStart.add(const Duration(days: 7));
    final monthStart = DateTime(localNow.year, localNow.month);
    final nextMonth = localNow.month == 12
        ? DateTime(localNow.year + 1)
        : DateTime(localNow.year, localNow.month + 1);

    final sales = await d.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN at >= ? AND at < ? THEN total ELSE 0 END), 0)
          AS today_total,
        SUM(CASE WHEN at >= ? AND at < ? THEN 1 ELSE 0 END) AS today_count,
        COALESCE(SUM(CASE WHEN at >= ? AND at < ? THEN total ELSE 0 END), 0)
          AS week_total
      FROM sales''',
      [
        dayStart.toIso8601String(),
        tomorrow.toIso8601String(),
        dayStart.toIso8601String(),
        tomorrow.toIso8601String(),
        weekStart.toIso8601String(),
        nextWeek.toIso8601String(),
      ],
    );
    final inventory = await d.rawQuery('''
      SELECT COUNT(*) AS total,
        SUM(CASE WHEN stock_count > 0 THEN 1 ELSE 0 END) AS stocked,
        SUM(CASE WHEN stock_count <= low_stock_threshold THEN 1 ELSE 0 END)
          AS low
      FROM products WHERE active = 1''');
    final expiry = await d.rawQuery(
      '''
      SELECT COUNT(*) AS count FROM products
      WHERE active = 1 AND expiry_date IS NOT NULL
        AND expiry_date >= ? AND expiry_date < ?''',
      [
        dayStart.toIso8601String(),
        dayStart.add(const Duration(days: 31)).toIso8601String(),
      ],
    );
    final loans = await d.rawQuery('''
      SELECT COUNT(*) AS count, COALESCE(SUM(balance), 0) AS balance
      FROM loans WHERE status = 'open' ''');
    final expenses = await d.rawQuery(
      '''
      SELECT COALESCE(SUM(amount), 0) AS total FROM expenses
      WHERE at >= ? AND at < ?''',
      [monthStart.toIso8601String(), nextMonth.toIso8601String()],
    );
    final top = await d.rawQuery(
      '''
      SELECT i.name AS name, SUM(i.qty) AS quantity, SUM(i.total) AS total
      FROM sale_items i
      JOIN sales s ON s.id = i.sale_id
      WHERE s.at >= ? AND s.at < ?
      GROUP BY i.name
      ORDER BY total DESC, i.name
      LIMIT 8''',
      [weekStart.toIso8601String(), nextWeek.toIso8601String()],
    );

    final sale = sales.single;
    final stock = inventory.single;
    final loan = loans.single;
    return ManagerStats(
      salesToday: (sale['today_total'] as num).toDouble(),
      salesWeek: (sale['week_total'] as num).toDouble(),
      receiptsToday: (sale['today_count'] as num?)?.toInt() ?? 0,
      expensesMonth: (expenses.single['total'] as num).toDouble(),
      outstandingLoans: (loan['balance'] as num).toDouble(),
      openLoans: (loan['count'] as num).toInt(),
      lowStock: (stock['low'] as num?)?.toInt() ?? 0,
      expiringSoon: (expiry.single['count'] as num).toInt(),
      catalogItems: (stock['total'] as num).toInt(),
      stockedItems: (stock['stocked'] as num?)?.toInt() ?? 0,
      topProducts: top
          .map(
            (row) => ManagerTopProduct(
              name: row['name'] as String,
              quantity: (row['quantity'] as num).toDouble(),
              total: (row['total'] as num).toDouble(),
            ),
          )
          .toList(),
    );
  }
}
