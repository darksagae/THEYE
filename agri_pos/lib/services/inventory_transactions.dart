import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/pos_database.dart';
import '../models/models.dart';
import 'barcode_generator.dart';
import 'ledger.dart';
import 'pricing_rules.dart';

/// Atomic, auditable inventory mutations with lot/batch tracking.
///
/// Product master keeps selling price, floor and weighted-average cost.
/// Restocks create a new lot (qty, unit cost, received date, expiry) and roll
/// the average. Sales consume FEFO within the allowed pool (unexpired, or
/// expired when a manager override is attached). COGS snapshots the then-
/// current weighted average; purchase journals stay immutable.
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

  /// Refresh denormalized product stock/expiry from remaining lots.
  static Future<void> syncProductFromLots(
    DatabaseExecutor txn,
    int productId, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final stamp = at.toIso8601String();
    final rows = await txn.rawQuery(
      '''
      SELECT
        COALESCE(SUM(qty_remaining), 0) stock,
        COALESCE(SUM(CASE WHEN expiry_date IS NOT NULL AND expiry_date < ?
          THEN qty_remaining ELSE 0 END), 0) expired_stock,
        COALESCE(SUM(CASE WHEN expiry_date IS NULL OR expiry_date >= ?
          THEN qty_remaining ELSE 0 END), 0) unexpired_stock,
        MIN(CASE WHEN qty_remaining > 0
                  AND (expiry_date IS NULL OR expiry_date >= ?)
             THEN expiry_date END) earliest_unexpired,
        MIN(CASE WHEN qty_remaining > 0 THEN expiry_date END) earliest_any
      FROM inventory_lots
      WHERE product_id = ? AND qty_remaining > 0.0000001
      ''',
      [stamp, stamp, stamp, productId],
    );
    final row = rows.single;
    // Prefer the next sellable expiry so mixed expired+fresh SKUs stay sellable.
    await txn.update(
      'products',
      {
        'stock_count': (row['stock'] as num).toDouble(),
        'expiry_date': row['earliest_unexpired'] ?? row['earliest_any'],
      },
      where: 'id = ?',
      whereArgs: [productId],
    );
  }

  static Future<Product> loadProductWithLots(
    DatabaseExecutor txn,
    int productId, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final rows = await txn.rawQuery(
      '''
      SELECT p.*,
        COALESCE((
          SELECT SUM(l.qty_remaining) FROM inventory_lots l
          WHERE l.product_id = p.id
            AND (l.expiry_date IS NULL OR l.expiry_date >= ?)
            AND l.qty_remaining > 0
        ), 0) unexpired_stock,
        COALESCE((
          SELECT SUM(l.qty_remaining) FROM inventory_lots l
          WHERE l.product_id = p.id
            AND l.expiry_date IS NOT NULL AND l.expiry_date < ?
            AND l.qty_remaining > 0
        ), 0) expired_stock
      FROM products p WHERE p.id = ?
      ''',
      [at.toIso8601String(), at.toIso8601String(), productId],
    );
    if (rows.isEmpty) throw StateError('Product $productId no longer exists');
    return Product.fromRow(rows.single);
  }

  static Future<List<InventoryLot>> lotsForProduct(
    DatabaseExecutor txn,
    int productId, {
    bool onlyWithStock = true,
  }) async {
    final rows = await txn.query(
      'inventory_lots',
      where: onlyWithStock
          ? 'product_id = ? AND qty_remaining > 0.0000001'
          : 'product_id = ?',
      whereArgs: [productId],
      orderBy:
          "CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, expiry_date ASC, "
          'received_at ASC, id ASC',
    );
    return rows.map(InventoryLot.fromRow).toList();
  }

  static Future<int> _insertLot(
    DatabaseExecutor txn, {
    required int productId,
    required String lotCode,
    required double quantity,
    required double unitCost,
    required DateTime receivedAt,
    DateTime? expiryDate,
  }) async {
    return txn.insert('inventory_lots', {
      'product_id': productId,
      'lot_code': lotCode,
      'qty_remaining': quantity,
      'unit_cost': unitCost,
      'received_at': receivedAt.toIso8601String(),
      'expiry_date': expiryDate?.toIso8601String(),
    });
  }

  static Future<int> addProduct({
    required Product product,
    required String operator,
    String action = 'product_add',
    String note = '',
    String? lotCode,
    DatabaseExecutor? executor,
  }) async {
    if (product.stockCount < 0) {
      throw ArgumentError.value(product.stockCount, 'stockCount');
    }
    Future<int> body(DatabaseExecutor txn) async {
      final at = DateTime.now();
      final barcode = await BarcodeGenerator.ensure(txn, product.barcode);
      product.barcode = barcode;
      final row = product.toRow()
        ..['active'] = 1
        ..['barcode'] = barcode
        ..['created_at'] = at.toIso8601String();
      final id = await txn.insert('products', row);
      int? journalId;
      int? lotId;
      if (product.stockCount > 0) {
        lotId = await _insertLot(
          txn,
          productId: id,
          lotCode: lotCode ?? 'OPEN-$id',
          quantity: product.stockCount,
          unitCost: product.buyingCost,
          receivedAt: at,
          expiryDate: product.expiryDate,
        );
        await txn.insert('stock_moves', {
          'product_id': id,
          'flow': 'in',
          'volume': product.stockCount,
          'unit_cost': product.buyingCost,
          'operator': operator,
          'reason': 'initial stock',
          'at': at.toIso8601String(),
          'lot_id': lotId,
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
        note: note.isEmpty ? 'lot ${lotCode ?? 'OPEN-$id'}' : note,
      );
      return id;
    }

    if (executor != null) return body(executor);
    final d = await PosDatabase.instance.db;
    return d.transaction(body);
  }

  static Future<double> restock({
    required Product product,
    required double quantity,
    required double unitCost,
    required String operator,
    required String reason,
    DateTime? expiryDate,
    String? lotCode,
    DateTime? receivedAt,
    DatabaseExecutor? executor,
  }) async {
    if (quantity <= 0 || unitCost < 0) {
      throw ArgumentError(
        'Restock quantity must be positive and cost non-negative',
      );
    }
    Future<double> body(DatabaseExecutor txn) async {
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
      final at = receivedAt ?? DateTime.now();
      final code =
          lotCode ??
          'LOT-${at.year}${at.month.toString().padLeft(2, '0')}'
              '${at.day.toString().padLeft(2, '0')}-${product.id}-'
              '${at.millisecondsSinceEpoch % 100000}';
      final lotId = await _insertLot(
        txn,
        productId: product.id!,
        lotCode: code,
        quantity: quantity,
        unitCost: unitCost,
        receivedAt: at,
        expiryDate: expiryDate,
      );
      await txn.update(
        'products',
        {'stock_count': newQty, 'buying_cost': average, 'active': 1},
        where: 'id = ?',
        whereArgs: [product.id],
      );
      await syncProductFromLots(txn, product.id!, now: at);
      await txn.update(
        'products',
        {'buying_cost': average, 'active': 1},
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
        'lot_id': lotId,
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
        note:
            'Lot $code. Weighted average ${current.buyingCost} → $average. '
            '$reason',
      );
      return average;
    }

    if (executor != null) return body(executor);
    final d = await PosDatabase.instance.db;
    return d.transaction(body);
  }

  static Future<void> editProduct({
    required Product before,
    required Product after,
    required String operator,
  }) async {
    final d = await PosDatabase.instance.db;
    await d.transaction((txn) async {
      final at = DateTime.now();
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [before.id],
      );
      if (rows.isEmpty) throw StateError('Product no longer exists');
      final current = Product.fromRow(rows.single);
      int? revaluationEntry;
      final costDelta =
          (after.buyingCost - current.buyingCost) * current.stockCount;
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
      // Stock quantity is lot-owned; expiry edits propagate to remaining lots.
      final updatedRow = after.toRow()..remove('stock_count');
      await txn.update(
        'products',
        updatedRow,
        where: 'id = ?',
        whereArgs: [before.id],
      );
      if (_n(before.expiryDate) != _n(after.expiryDate)) {
        await txn.update(
          'inventory_lots',
          {'expiry_date': after.expiryDate?.toIso8601String()},
          where: 'product_id = ? AND qty_remaining > 0.0000001',
          whereArgs: [before.id],
        );
      }
      await syncProductFromLots(txn, before.id!);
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
              : entry.key == 'retail_price'
              ? 'Sell-price edit affects future sales only.'
              : '',
        );
      }
    });
  }

  /// Record a physical stock count correction. Quantity, movement history and
  /// the general ledger are changed in one SQLite transaction.
  static Future<void> adjustStock({
    required Product product,
    required double newQuantity,
    required String operator,
    required String reason,
    DatabaseExecutor? executor,
  }) async {
    if (newQuantity < 0) {
      throw ArgumentError.value(newQuantity, 'newQuantity');
    }
    Future<void> body(DatabaseExecutor txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [product.id],
      );
      if (rows.isEmpty) throw StateError('Product no longer exists');
      final current = Product.fromRow(rows.single);
      final quantityDelta = newQuantity - current.stockCount;
      if (quantityDelta.abs() <= 0.0001) return;
      final valueDelta = quantityDelta * current.buyingCost;
      final at = DateTime.now();
      if (quantityDelta > 0) {
        final lotId = await _insertLot(
          txn,
          productId: current.id!,
          lotCode: 'ADJ-${at.millisecondsSinceEpoch}',
          quantity: quantityDelta,
          unitCost: current.buyingCost,
          receivedAt: at,
          expiryDate: current.expiryDate,
        );
        await txn.insert('stock_moves', {
          'product_id': current.id,
          'flow': 'in',
          'volume': quantityDelta,
          'unit_cost': current.buyingCost,
          'operator': operator,
          'reason': 'stock count adjustment: $reason',
          'at': at.toIso8601String(),
          'lot_id': lotId,
        });
      } else {
        await _consumeLotsFefo(
          txn,
          productId: current.id!,
          quantity: -quantityDelta,
          preference: SellStockPreference.unexpired,
          allowFallbackExpired: true,
          now: at,
          onConsume: (lot, qty) async {
            await txn.insert('stock_moves', {
              'product_id': current.id,
              'flow': 'out',
              'volume': qty,
              'unit_cost': current.buyingCost,
              'operator': operator,
              'reason': 'stock count adjustment: $reason',
              'at': at.toIso8601String(),
              'lot_id': lot.id,
            });
          },
        );
      }
      await syncProductFromLots(txn, current.id!, now: at);
      final journalId = await Ledger.postStockAdjustment(
        delta: valueDelta,
        ref: 'product:${current.id}',
        memo: 'stock count adjustment ${current.name}: $reason',
        operator: operator,
        at: at,
        executor: txn,
      );
      await _change(
        txn,
        productId: current.id!,
        at: at,
        operator: operator,
        action: 'stock_adjustment',
        field: 'stock_count',
        oldValue: current.stockCount,
        newValue: newQuantity,
        quantity: quantityDelta,
        unitCost: current.buyingCost,
        journalEntryId: journalId,
        status: 'attention',
        note: reason,
      );
    }

    if (executor != null) return body(executor);
    final d = await PosDatabase.instance.db;
    await d.transaction(body);
  }

  /// Consume [quantity] from lots using FEFO within [preference].
  static Future<List<({InventoryLot lot, double qty})>> _consumeLotsFefo(
    DatabaseExecutor txn, {
    required int productId,
    required double quantity,
    required SellStockPreference preference,
    required DateTime now,
    bool allowFallbackExpired = false,
    Future<void> Function(InventoryLot lot, double qty)? onConsume,
  }) async {
    if (quantity <= 0) return const [];
    final stamp = now.toIso8601String();
    final where = preference == SellStockPreference.expired
        ? 'product_id = ? AND qty_remaining > 0.0000001 '
              'AND expiry_date IS NOT NULL AND expiry_date < ?'
        : 'product_id = ? AND qty_remaining > 0.0000001 '
              'AND (expiry_date IS NULL OR expiry_date >= ?)';
    var lots = await txn.query(
      'inventory_lots',
      where: where,
      whereArgs: [productId, stamp],
      orderBy:
          "CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, expiry_date ASC, "
          'received_at ASC, id ASC',
    );
    if (lots.isEmpty &&
        preference == SellStockPreference.unexpired &&
        allowFallbackExpired) {
      lots = await txn.query(
        'inventory_lots',
        where: 'product_id = ? AND qty_remaining > 0.0000001',
        whereArgs: [productId],
        orderBy:
            "CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END, expiry_date ASC, "
            'received_at ASC, id ASC',
      );
    }
    var remaining = quantity;
    final consumed = <({InventoryLot lot, double qty})>[];
    for (final row in lots) {
      if (remaining <= 0.0000001) break;
      final lot = InventoryLot.fromRow(row);
      final take = lot.qtyRemaining < remaining ? lot.qtyRemaining : remaining;
      if (take <= 0) continue;
      await txn.update(
        'inventory_lots',
        {'qty_remaining': lot.qtyRemaining - take},
        where: 'id = ?',
        whereArgs: [lot.id],
      );
      consumed.add((lot: lot, qty: take));
      if (onConsume != null) await onConsume(lot, take);
      remaining -= take;
    }
    if (remaining > 0.0001) {
      throw StateError(
        'Not enough ${preference == SellStockPreference.expired ? 'expired' : 'sellable'} '
        'stock for product $productId',
      );
    }
    return consumed;
  }

  /// Consume stock for a completed sale and snapshot the weighted cost used by
  /// COGS. Must be called inside the same transaction as the sale and journal.
  static Future<double> recordSaleItems({
    required DatabaseExecutor executor,
    required int saleId,
    required String receiptNo,
    required List<CartItem> items,
    required String operator,
    required DateTime at,
  }) async {
    var costOfGoods = 0.0;
    for (final item in items) {
      final current = await loadProductWithLots(
        executor,
        item.product.id!,
        now: at,
      );
      final available = item.stockPreference == SellStockPreference.expired
          ? current.expiredStock
          : current.unexpiredStock;
      if (available + 0.0001 < item.qty) {
        throw StateError(
          '${current.name} no longer has enough '
          '${item.stockPreference == SellStockPreference.expired ? 'expired' : 'unexpired'} '
          'stock',
        );
      }
      final decision = PricingRules.evaluate(
        product: current,
        unitPrice: item.unitPrice,
        stockClass: item.stockPreference == SellStockPreference.expired
            ? SellStockClass.expired
            : (item.overrideKind == SaleOverrideKind.nearExpiryMarkdown
                  ? SellStockClass.nearExpiry
                  : SellStockClass.fresh),
        now: at,
        alreadyApproved: item.overrideKind,
      );
      if (!decision.allowed) {
        throw StateError(decision.message);
      }
      if (item.overrideKind == SaleOverrideKind.expiredOverride &&
          item.overrideReason.trim().isEmpty) {
        throw StateError('Expired override requires a mandatory reason');
      }
      if (item.overrideKind == SaleOverrideKind.nearExpiryMarkdown &&
          item.overrideReason.trim().isEmpty) {
        throw StateError('Near-expiry markdown requires a mandatory reason');
      }

      final lineCost = item.qty * current.buyingCost;
      costOfGoods += lineCost;
      final saleItemId = await executor.insert('sale_items', {
        'sale_id': saleId,
        'product_id': current.id,
        'name': current.name,
        'qty': item.qty,
        'unit_price': item.unitPrice,
        'unit_cost': current.buyingCost,
        'total': item.total,
        'override_kind': item.overrideKind.dbValue,
        'override_reason': item.overrideReason,
        'override_manager': item.overrideManager,
      });
      final consumed = await _consumeLotsFefo(
        executor,
        productId: current.id!,
        quantity: item.qty,
        preference: item.stockPreference,
        now: at,
      );
      for (final part in consumed) {
        await executor.insert('sale_item_lots', {
          'sale_item_id': saleItemId,
          'lot_id': part.lot.id,
          'qty': part.qty,
          'unit_cost': part.lot.unitCost,
        });
        await executor.insert('stock_moves', {
          'product_id': current.id,
          'flow': 'out',
          'volume': part.qty,
          'unit_cost': current.buyingCost,
          'operator': operator,
          'reason': 'sale $receiptNo; lot ${part.lot.lotCode}',
          'at': at.toIso8601String(),
          'lot_id': part.lot.id,
        });
      }
      await syncProductFromLots(executor, current.id!, now: at);
    }
    return costOfGoods;
  }

  /// Authenticate an active manager for price/expiry overrides.
  static Future<String> authenticateManager({
    required String username,
    required String password,
    DatabaseExecutor? executor,
  }) async {
    final d = executor ?? await PosDatabase.instance.db;
    final rows = await d.query(
      'staff',
      where: 'username = ? AND role = ? AND active = 1',
      whereArgs: [username.trim(), 'manager'],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Manager account not found or inactive');
    }
    final row = rows.single;
    final hashed = row['password_hash'] as String?;
    final plain = row['password_plain'] as String?;
    final ok =
        password == plain ||
        (hashed != null && hashed == hashPassword(password));
    if (!ok) throw StateError('Manager authentication failed');
    return row['username'] as String;
  }
}
