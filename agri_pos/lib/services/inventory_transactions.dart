import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/pos_database.dart';
import '../models/models.dart';
import 'ledger.dart';

/// Atomic, auditable inventory mutations.
///
/// Inventory uses perpetual weighted-average cost. A restock adds a new cost
/// layer to the average without changing old journals. Every later sale takes
/// the then-current average as its immutable COGS snapshot.
class InventoryTransactions {
  InventoryTransactions._();

  static String _n(Object? value) => value?.toString() ?? '';

  static Future<void> _change(
    DatabaseExecutor txn, {
    required int productId,
    required DateTime at,
    required String operator,
    required String action,
    required String field,
    Object? oldValue,
    Object? newValue,
    double? quantity,
    double? unitCost,
    int? journalEntryId,
    String status = 'recorded',
    String note = '',
  }) async {
    await txn.insert('product_changes', {
      'product_id': productId,
      'at': at.toIso8601String(),
      'operator': operator,
      'action': action,
      'field': field,
      'old_value': _n(oldValue),
      'new_value': _n(newValue),
      'quantity': quantity,
      'unit_cost': unitCost,
      'journal_entry_id': journalEntryId,
      'status': status,
      'note': note,
    });
  }

  static Future<int> addProduct({
    required Product product,
    required String operator,
    String action = 'product_add',
    String note = '',
  }) async {
    if (product.stockCount < 0) {
      throw ArgumentError.value(product.stockCount, 'stockCount');
    }
    final d = await PosDatabase.instance.db;
    return d.transaction((txn) async {
      final at = DateTime.now();
      final row = product.toRow()
        ..['active'] = 1
        ..['created_at'] = at.toIso8601String();
      final id = await txn.insert('products', row);
      int? journalId;
      if (product.stockCount > 0) {
        await txn.insert('stock_moves', {
          'product_id': id,
          'flow': 'in',
          'volume': product.stockCount,
          'unit_cost': product.buyingCost,
          'operator': operator,
          'reason': 'initial stock',
          'at': at.toIso8601String(),
        });
        journalId = await Ledger.postStockPurchase(
          value: product.stockCount * product.buyingCost,
          memo: 'initial stock ${product.name}',
          operator: operator,
          at: at,
          executor: txn,
        );
      }
      await _change(
        txn,
        productId: id,
        at: at,
        operator: operator,
        action: action,
        field: 'stock_count',
        oldValue: 0,
        newValue: product.stockCount,
        quantity: product.stockCount,
        unitCost: product.buyingCost,
        journalEntryId: journalId,
        note: note,
      );
      return id;
    });
  }

  static Future<double> restock({
    required Product product,
    required double quantity,
    required double unitCost,
    required String operator,
    required String reason,
  }) async {
    if (quantity <= 0 || unitCost < 0) {
      throw ArgumentError(
        'Restock quantity must be positive and cost non-negative',
      );
    }
    final d = await PosDatabase.instance.db;
    return d.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [product.id],
      );
      if (rows.isEmpty) throw StateError('Product no longer exists');
      final current = Product.fromRow(rows.single);
      final oldQty = current.stockCount;
      final newQty = oldQty + quantity;
      final average = newQty == 0
          ? unitCost
          : ((oldQty * current.buyingCost) + (quantity * unitCost)) / newQty;
      final at = DateTime.now();
      await txn.update(
        'products',
        {'stock_count': newQty, 'buying_cost': average, 'active': 1},
        where: 'id = ?',
        whereArgs: [product.id],
      );
      await txn.insert('stock_moves', {
        'product_id': product.id,
        'flow': 'in',
        'volume': quantity,
        'unit_cost': unitCost,
        'operator': operator,
        'reason': reason,
        'at': at.toIso8601String(),
      });
      final journalId = await Ledger.postStockPurchase(
        value: quantity * unitCost,
        memo: 'restock ${current.name}: $reason',
        operator: operator,
        at: at,
        executor: txn,
      );
      await _change(
        txn,
        productId: product.id!,
        at: at,
        operator: operator,
        action: 'restock',
        field: 'stock_count',
        oldValue: oldQty,
        newValue: newQty,
        quantity: quantity,
        unitCost: unitCost,
        journalEntryId: journalId,
        note: 'Weighted average ${current.buyingCost} → $average. $reason',
      );
      return average;
    });
  }

  static Future<void> editProduct({
    required Product before,
    required Product after,
    required String operator,
  }) async {
    final d = await PosDatabase.instance.db;
    await d.transaction((txn) async {
      final at = DateTime.now();
      int? revaluationEntry;
      final costDelta =
          (after.buyingCost - before.buyingCost) * before.stockCount;
      if (costDelta.abs() > 0.0001) {
        revaluationEntry = await Ledger.postInventoryRevaluation(
          delta: costDelta,
          ref: 'product:${before.id}',
          memo: 'cost correction ${before.name}',
          operator: operator,
          at: at,
          executor: txn,
        );
      }
      await txn.update(
        'products',
        after.toRow(),
        where: 'id = ?',
        whereArgs: [before.id],
      );
      final fields = <String, (Object?, Object?)>{
        'name': (before.name, after.name),
        'category': (before.category, after.category),
        'unit': (before.unit, after.unit),
        'buying_cost': (before.buyingCost, after.buyingCost),
        'limit_price': (before.limitPrice, after.limitPrice),
        'retail_price': (before.retailPrice, after.retailPrice),
        'low_stock_threshold': (
          before.lowStockThreshold,
          after.lowStockThreshold,
        ),
        'expiry_date': (before.expiryDate, after.expiryDate),
        'barcode': (before.barcode, after.barcode),
      };
      for (final entry in fields.entries) {
        if (_n(entry.value.$1) == _n(entry.value.$2)) continue;
        await _change(
          txn,
          productId: before.id!,
          at: at,
          operator: operator,
          action: entry.key.contains('price') || entry.key == 'buying_cost'
              ? 'price_adjustment'
              : 'product_edit',
          field: entry.key,
          oldValue: entry.value.$1,
          newValue: entry.value.$2,
          journalEntryId: entry.key == 'buying_cost' ? revaluationEntry : null,
          status: entry.key.contains('price') || entry.key == 'buying_cost'
              ? 'attention'
              : 'recorded',
          note: entry.key == 'buying_cost'
              ? 'Inventory revalued by $costDelta; prior journals unchanged.'
              : '',
        );
      }
    });
  }
}
