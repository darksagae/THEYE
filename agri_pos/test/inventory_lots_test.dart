import 'dart:io';

import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/inventory_transactions.dart';
import 'package:agri_pos/services/ledger.dart';
import 'package:agri_pos/services/pricing_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;

  setUpAll(() async {
    final root = await Directory.systemTemp.createTemp('agri_lots');
    TheyeStorage.overrideRootForTesting(root);
    db = await PosDatabase.instance.db;
  });

  setUp(() async {
    for (final table in [
      'loan_payments',
      'loans',
      'sale_item_lots',
      'sale_items',
      'sales',
      'product_changes',
      'stock_moves',
      'inventory_lots',
      'products',
      'inventory_baselines',
      'journal_lines',
      'journal_entries',
    ]) {
      await db.delete(table);
    }
  });

  test('restock creates a new lot and never a same-name product', () async {
    final id = await InventoryTransactions.addProduct(
      product: Product(
        name: 'Dodo Force insecticide — 1 L bottle',
        buyingCost: 4000,
        limitPrice: 5000,
        retailPrice: 6000,
        stockCount: 10,
        expiryDate: DateTime.now().add(const Duration(days: 200)),
      ),
      operator: 'manager',
      lotCode: 'LOT-A',
    );
    final before = Product.fromRow(
      (await db.query('products', where: 'id = ?', whereArgs: [id])).single,
    );
    await InventoryTransactions.restock(
      product: before,
      quantity: 5,
      unitCost: 3500,
      operator: 'manager',
      reason: 'cheap delivery',
      lotCode: 'LOT-B',
      expiryDate: DateTime.now().add(const Duration(days: 300)),
    );
    final names = await db.query('products', columns: ['name']);
    expect(names, hasLength(1));
    final lots = await db.query(
      'inventory_lots',
      where: 'product_id = ?',
      whereArgs: [id],
    );
    expect(lots, hasLength(2));
    final row = (await db.query(
      'products',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(row['stock_count'], 15);
    expect((row['buying_cost'] as num).toDouble(), closeTo(3833.3333, 0.01));
  });

  test(
    'FEFO sells unexpired earliest first and keeps expired lot intact',
    () async {
      final now = DateTime.utc(2026, 8, 8, 12);
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Test Chem',
          buyingCost: 1000,
          limitPrice: 1200,
          retailPrice: 1500,
          stockCount: 0,
        ),
        operator: 'manager',
      );
      final product = Product.fromRow(
        (await db.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      await InventoryTransactions.restock(
        product: product,
        quantity: 4,
        unitCost: 1000,
        operator: 'manager',
        reason: 'expired lot',
        lotCode: 'EXPIRED',
        expiryDate: now.subtract(const Duration(days: 10)),
        receivedAt: now.subtract(const Duration(days: 40)),
      );
      final mid = Product.fromRow(
        (await db.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      await InventoryTransactions.restock(
        product: mid,
        quantity: 5,
        unitCost: 1100,
        operator: 'manager',
        reason: 'near lot',
        lotCode: 'NEAR',
        expiryDate: now.add(const Duration(days: 20)),
        receivedAt: now.subtract(const Duration(days: 5)),
      );
      final fresh = Product.fromRow(
        (await db.query('products', where: 'id = ?', whereArgs: [id])).single,
      );
      await InventoryTransactions.restock(
        product: fresh,
        quantity: 6,
        unitCost: 1200,
        operator: 'manager',
        reason: 'fresh lot',
        lotCode: 'FRESH',
        expiryDate: now.add(const Duration(days: 400)),
        receivedAt: now,
      );

      final loaded = await InventoryTransactions.loadProductWithLots(
        db,
        id,
        now: now,
      );
      expect(loaded.expiredStock, 4);
      expect(loaded.unexpiredStock, 11);

      await db.transaction((txn) async {
        final saleId = await txn.insert('sales', {
          'receipt_no': 'RCP-FEFO-1',
          'at': now.toIso8601String(),
          'operator': 'manager',
          'channel': 'cash',
          'total': 4500,
          'cash_received': 4500,
          'change_due': 0,
        });
        await InventoryTransactions.recordSaleItems(
          executor: txn,
          saleId: saleId,
          receiptNo: 'RCP-FEFO-1',
          items: [CartItem(loaded, 3, unitPrice: 1500)],
          operator: 'manager',
          at: now,
        );
      });

      final lots = {
        for (final row in await db.query('inventory_lots'))
          row['lot_code'] as String: (row['qty_remaining'] as num).toDouble(),
      };
      expect(lots['NEAR'], 2);
      expect(lots['FRESH'], 6);
      expect(lots['EXPIRED'], 4);
    },
  );

  test('Dodo Force pricing rules and expired orange override', () async {
    final now = DateTime.utc(2026, 8, 8, 12);
    final id = await InventoryTransactions.addProduct(
      product: Product(
        name: 'Dodo Force insecticide — 1 L bottle · SKU AG-DOD-01-01',
        category: 'Insecticides',
        unit: 'bottle',
        buyingCost: 4000,
        limitPrice: 5000,
        retailPrice: 6000,
        stockCount: 5,
        expiryDate: now.add(const Duration(days: 15)),
        barcode: '2902608090019',
      ),
      operator: 'manager',
      lotCode: 'NEAR',
    );
    var product = await InventoryTransactions.loadProductWithLots(
      db,
      id,
      now: now,
    );
    await InventoryTransactions.restock(
      product: product,
      quantity: 3,
      unitCost: 4000,
      operator: 'manager',
      reason: 'expired delivery',
      lotCode: 'EXPIRED',
      expiryDate: now.subtract(const Duration(days: 5)),
      receivedAt: now.subtract(const Duration(days: 30)),
    );
    product = await InventoryTransactions.loadProductWithLots(db, id, now: now);

    expect(
      PricingRules.evaluate(
        product: product,
        unitPrice: 6000,
        stockClass: SellStockClass.fresh,
        now: now,
      ).allowed,
      isTrue,
    );
    expect(
      PricingRules.evaluate(
        product: product,
        unitPrice: 6500,
        stockClass: SellStockClass.fresh,
        now: now,
      ).allowed,
      isTrue,
    );
    final below = PricingRules.evaluate(
      product: product,
      unitPrice: 4500,
      stockClass: SellStockClass.fresh,
      now: now,
    );
    expect(below.allowed, isFalse);
    expect(below.needsManager, isFalse);

    expect(
      PricingRules.evaluate(
        product: product,
        unitPrice: 4500,
        stockClass: SellStockClass.nearExpiry,
        now: now,
      ).needsManager,
      isTrue,
    );
    expect(
      PricingRules.evaluate(
        product: product,
        unitPrice: 4500,
        stockClass: SellStockClass.nearExpiry,
        now: now,
        alreadyApproved: SaleOverrideKind.nearExpiryMarkdown,
      ).allowed,
      isTrue,
    );

    expect(
      PricingRules.evaluate(
        product: product,
        unitPrice: 3000,
        stockClass: SellStockClass.expired,
        now: now,
      ).needsManager,
      isTrue,
    );

    await db.transaction((txn) async {
      final saleId = await txn.insert('sales', {
        'receipt_no': 'RCP-DODO-EXP',
        'at': now.toIso8601String(),
        'operator': 'cashier',
        'channel': 'cash',
        'total': 3000,
        'cash_received': 3000,
        'change_due': 0,
      });
      final cogs = await InventoryTransactions.recordSaleItems(
        executor: txn,
        saleId: saleId,
        receiptNo: 'RCP-DODO-EXP',
        items: [
          CartItem(
            product,
            1,
            unitPrice: 3000,
            overrideKind: SaleOverrideKind.expiredOverride,
            overrideReason: 'Customer accepts expired disposal sale',
            overrideManager: 'manager',
            stockPreference: SellStockPreference.expired,
          ),
        ],
        operator: 'cashier',
        at: now,
      );
      expect(cogs, greaterThan(0));
      await Ledger.postSale(
        receiptNo: 'RCP-DODO-EXP',
        channel: 'cash',
        total: 3000,
        costOfGoods: cogs,
        operator: 'cashier',
        at: now,
        executor: txn,
      );
    });

    final line = (await db.query(
      'sale_items',
      where: 'override_kind = ?',
      whereArgs: ['expired_override'],
    )).single;
    expect(line['override_reason'], contains('disposal'));
    expect((await Ledger.inventoryReconciliation()).balanced, isTrue);
  });
}
