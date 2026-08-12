import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import '../services/barcode_generator.dart';
import '../services/inventory_transactions.dart';
import '../services/ledger.dart';
import '../services/pricing_rules.dart';

/// Deterministic, destructive Agri POS test-data seed.
///
/// The caller must supply the already-confirmed Agri POS database. Configuration,
/// staff accounts, the chart of accounts and the reference commodity catalogue
/// are deliberately preserved.
class AgriDemoSeed {
  AgriDemoSeed._();

  static const productCount = 200;
  static final anchor = DateTime.utc(2026, 8, 1, 9);
  static const operatorName = 'manager';
  static const dodoSku = 'AG-DOD-01-01';
  static const dodoBarcode = '2902608999992';
  static const dodoBuy = 4000.0;
  static const dodoFloor = 5000.0;
  static const dodoRetail = 6000.0;

  static Future<SeedSummary> resetAndSeed(
    Database database, {
    bool taxEnabled = false,
    double vatRate = 18,
  }) async {
    if (vatRate < 0 || vatRate >= 100) {
      throw ArgumentError.value(vatRate, 'vatRate', 'Must be 0..<100');
    }
    return database.transaction((txn) async {
      await _assertAgriSchema(txn);
      final manager = await txn.rawQuery(
        "SELECT id, username FROM staff WHERE role = 'manager' "
        'ORDER BY active DESC, id LIMIT 1',
      );
      if (manager.isEmpty) {
        throw StateError('Agri POS seed requires an existing manager account.');
      }
      final managerId = manager.single['id'] as int;
      final operator = manager.single['username'] as String;

      await _clearOperationalData(txn);
      final products = _buildProducts();
      if (products.length != productCount) {
        throw StateError(
          'Expected $productCount products, got ${products.length}',
        );
      }
      _assertUniqueProducts(products);

      var openingInventory = 0.0;
      final ids = <int>[];
      for (var i = 0; i < products.length; i++) {
        final item = products[i];
        final id = await txn.insert('products', item.row);
        ids.add(id);
        final stock = item.stock;
        if (stock > 0) {
          openingInventory += stock * item.cost;
          final lotId = await txn.insert('inventory_lots', {
            'product_id': id,
            'lot_code': item.lot,
            'qty_remaining': stock,
            'unit_cost': item.cost,
            'received_at': anchor.toIso8601String(),
            'expiry_date': item.expiry?.toIso8601String(),
          });
          await txn.insert('stock_moves', {
            'product_id': id,
            'flow': 'in',
            'volume': stock,
            'unit_cost': item.cost,
            'operator': operator,
            'reason': 'seed opening inventory; ${item.lot}',
            'at': anchor.toIso8601String(),
            'lot_id': lotId,
          });
        }
        await txn.insert('product_changes', {
          'product_id': id,
          'at': anchor.toIso8601String(),
          'operator': operator,
          'action': 'seed_opening',
          'field': 'stock_count',
          'old_value': '0',
          'new_value': '$stock',
          'quantity': stock,
          'unit_cost': item.cost,
          'status': i % 17 == 0 ? 'attention' : 'recorded',
          'note': '${item.sku}; ${item.supplier}; ${item.lot}',
        });
      }

      const openingCash = 300000000.0;
      final openingEntry = await Ledger.post(
        type: 'opening_balance',
        ref: 'AGRI-DEMO-OPENING',
        memo: 'Deterministic Agri POS test opening balances',
        operator: operator,
        at: anchor,
        executor: txn,
        lines: [
          {'account': Ledger.inventory, 'debit': openingInventory},
          {'account': Ledger.cash, 'debit': openingCash},
          {'account': Ledger.equity, 'credit': openingInventory + openingCash},
        ],
      );
      await txn.update(
        'product_changes',
        {'journal_entry_id': openingEntry},
        where: 'action = ?',
        whereArgs: ['seed_opening'],
      );

      await _seedRestocks(txn, products, ids, operator);
      await _seedDodoForceLots(txn, products, ids, operator);
      final loans = await _seedSales(
        txn,
        products,
        ids,
        operator,
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      );
      await _seedDodoForceSales(
        txn,
        products,
        ids,
        operator,
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      );
      await _seedLoanPayments(txn, loans, operator);
      await _seedSellingPriceEdits(txn, products, ids, operator);
      await _seedExpenses(txn, operator);
      await _seedStockCorrections(txn, products, ids, operator);
      await _seedShiftsAndAudit(txn, managerId, operator);

      final reconciliation = await Ledger.inventoryReconciliation(
        executor: txn,
      );
      if (!reconciliation.balanced) {
        throw StateError(
          'Seed inventory does not reconcile: physical='
          '${reconciliation.physicalValue}, history='
          '${reconciliation.expectedValue}, journal='
          '${reconciliation.journalValue}',
        );
      }
      final balance = await txn.rawQuery(
        'SELECT COALESCE(SUM(debit), 0) debit, '
        'COALESCE(SUM(credit), 0) credit FROM journal_lines',
      );
      final debit = (balance.single['debit'] as num).toDouble();
      final credit = (balance.single['credit'] as num).toDouble();
      if ((debit - credit).abs() > 0.01) {
        throw StateError('Seed trial balance is out by ${debit - credit}');
      }

      return SeedSummary(
        products: products.length,
        openingInventory: openingInventory,
        openingCash: openingCash,
        endingInventory: reconciliation.physicalValue,
        journalDebits: debit,
        journalCredits: credit,
      );
    });
  }

  static Future<void> _assertAgriSchema(DatabaseExecutor txn) async {
    const required = {
      'products',
      'inventory_lots',
      'sale_item_lots',
      'stock_moves',
      'product_changes',
      'sales',
      'sale_items',
      'loans',
      'loan_payments',
      'expenses',
      'shifts',
      'staff',
      'accounts',
      'journal_entries',
      'journal_lines',
      'inventory_baselines',
      'commodity_catalog',
    };
    final rows = await txn.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final actual = rows.map((row) => row['name'] as String).toSet();
    final missing = required.difference(actual);
    if (missing.isNotEmpty) {
      throw StateError(
        'Refusing destructive seed: database is not the Agri POS schema '
        '(missing ${missing.join(', ')}).',
      );
    }
  }

  static void _assertUniqueProducts(List<_SeedProduct> products) {
    String normalized(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    final names = <String>{};
    final skus = <String>{};
    final barcodes = <String>{};
    for (final product in products) {
      if (!names.add(normalized(product.name))) {
        throw StateError('Duplicate normalized product name: ${product.name}');
      }
      if (!skus.add(normalized(product.sku))) {
        throw StateError('Duplicate product SKU: ${product.sku}');
      }
      if (!barcodes.add(product.barcode)) {
        throw StateError('Duplicate product barcode: ${product.barcode}');
      }
    }
  }

  static Future<void> _clearOperationalData(DatabaseExecutor txn) async {
    const tables = [
      'loan_payments',
      'loans',
      'sale_item_lots',
      'sale_items',
      'sales',
      'product_changes',
      'stock_moves',
      'inventory_lots',
      'expenses',
      'audit_log',
      'shifts',
      'inventory_baselines',
      'journal_lines',
      'journal_entries',
      'products',
    ];
    for (final table in tables) {
      await txn.delete(table);
    }
    final placeholders = List.filled(tables.length, '?').join(',');
    await txn.rawDelete(
      'DELETE FROM sqlite_sequence WHERE name IN ($placeholders)',
      tables,
    );
  }

  static List<_SeedProduct> _buildProducts() {
    final suppliers = [
      'Bukoola Chemical Industries',
      'Balton Uganda',
      'Naseco Seeds',
      'Uganda Crop Care',
      'Biyinzika Enterprises',
      'Koudijs Uganda',
      'Coopers Uganda',
      'Victoria Seeds',
    ];
    final products = <_SeedProduct>[];
    for (var familyIndex = 0; familyIndex < _families.length; familyIndex++) {
      final family = _families[familyIndex];
      for (var packIndex = 0; packIndex < family.packs.length; packIndex++) {
        final index = products.length;
        final pack = family.packs[packIndex];
        final cost = _money(family.baseCost * pack.multiplier);
        final limit = _money(cost * (1.12 + (index % 3) * 0.02));
        final retail = _money(limit * (1.10 + (index % 4) * 0.025));
        final stockPattern = <double>[0, 2, 5, 12, 30, 75, 8, 1, 20, 50];
        final stock = stockPattern[index % stockPattern.length];
        final threshold = <double>[3, 5, 8, 12][index % 4];
        final sku =
            'AG-${family.categoryCode}-'
            '${(familyIndex + 1).toString().padLeft(2, '0')}-'
            '${(packIndex + 1).toString().padLeft(2, '0')}';
        final supplier =
            suppliers[(familyIndex + packIndex) % suppliers.length];
        final lot = 'LOT-${anchor.year}-${(index + 101).toString()}';
        final expiry = family.shelfLife
            ? switch (index % 5) {
                0 => null,
                1 => anchor.subtract(const Duration(days: 45)),
                2 => anchor.add(const Duration(days: 21)),
                3 => anchor.add(const Duration(days: 210)),
                _ => anchor.add(const Duration(days: 720)),
              }
            : null;
        products.add(
          _SeedProduct(
            name: '${family.name} — ${pack.label} · SKU $sku',
            category: family.category,
            unit: pack.unit,
            cost: cost,
            limit: limit,
            retail: retail,
            stock: stock,
            threshold: threshold,
            expiry: expiry,
            barcode: BarcodeGenerator.ean13(index + 1),
            sku: sku,
            supplier: supplier,
            lot: lot,
            active: index % 17 != 0,
          ),
        );
      }
    }
    // Keep exactly 200 unique SKUs; swap the last row for Dodo Force scenario.
    if (products.isNotEmpty) {
      products[products.length - 1] = _SeedProduct(
        name: 'Dodo Force insecticide — 1 L bottle · SKU $dodoSku',
        category: 'Insecticides',
        unit: 'bottle',
        cost: dodoBuy,
        limit: dodoFloor,
        retail: dodoRetail,
        stock: 20,
        threshold: 5,
        expiry: anchor.add(const Duration(days: 400)),
        barcode: dodoBarcode,
        sku: dodoSku,
        supplier: 'Bukoola Chemical Industries',
        lot: 'LOT-DODO-OPEN',
        active: true,
      );
    }
    return products;
  }

  static Future<void> _seedRestocks(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    final indices = List.generate(40, (index) => 3 + index * 5);
    for (var n = 0; n < indices.length; n++) {
      final productIndex = indices[n];
      final item = products[productIndex];
      final deliveries = [
        (quantity: 4.0 + n % 5, factor: 1.14, suffix: 'A'),
        (quantity: 3.0 + n % 4, factor: 0.86, suffix: 'B'),
      ];
      for (
        var deliveryIndex = 0;
        deliveryIndex < deliveries.length;
        deliveryIndex++
      ) {
        final delivery = deliveries[deliveryIndex];
        final old = await _product(txn, ids[productIndex]);
        final oldQty = (old['stock_count'] as num).toDouble();
        final oldCost = (old['buying_cost'] as num).toDouble();
        final deliveryCost = _money(item.cost * delivery.factor);
        final newQty = oldQty + delivery.quantity;
        final average =
            ((oldQty * oldCost) + (delivery.quantity * deliveryCost)) / newQty;
        final at = anchor.add(Duration(hours: 1 + deliveryIndex, minutes: n));
        final lotCode = '${item.lot}-R${delivery.suffix}';
        // Restock expiry differs from opening so the same SKU holds multiple lots.
        final lotExpiry = item.expiry == null
            ? null
            : item.expiry!.add(Duration(days: 30 + deliveryIndex * 90));
        final lotId = await txn.insert('inventory_lots', {
          'product_id': ids[productIndex],
          'lot_code': lotCode,
          'qty_remaining': delivery.quantity,
          'unit_cost': deliveryCost,
          'received_at': at.toIso8601String(),
          'expiry_date': lotExpiry?.toIso8601String(),
        });
        await txn.update(
          'products',
          {'stock_count': newQty, 'buying_cost': average},
          where: 'id = ?',
          whereArgs: [ids[productIndex]],
        );
        await InventoryTransactions.syncProductFromLots(
          txn,
          ids[productIndex],
          now: at,
        );
        await txn.update(
          'products',
          {'buying_cost': average},
          where: 'id = ?',
          whereArgs: [ids[productIndex]],
        );
        await txn.insert('stock_moves', {
          'product_id': ids[productIndex],
          'flow': 'in',
          'volume': delivery.quantity,
          'unit_cost': deliveryCost,
          'operator': operator,
          'reason':
              'supplier restock ${item.supplier}; '
              '$lotCode',
          'at': at.toIso8601String(),
          'lot_id': lotId,
        });
        final journalId = await Ledger.postStockPurchase(
          value: delivery.quantity * deliveryCost,
          memo: 'restock ${item.name} from ${item.supplier}',
          operator: operator,
          at: at,
          executor: txn,
        );
        await txn.insert('product_changes', {
          'product_id': ids[productIndex],
          'at': at.toIso8601String(),
          'operator': operator,
          'action': 'restock',
          'field': 'stock_count',
          'old_value': '$oldQty',
          'new_value': '$newQty',
          'quantity': delivery.quantity,
          'unit_cost': deliveryCost,
          'journal_entry_id': journalId,
          'status': 'recorded',
          'note':
              'Purchase ${delivery.suffix}: cost $deliveryCost; '
              'lot $lotCode; weighted cost $oldCost → $average',
        });
      }
    }
  }

  static int _dodoIndex(List<_SeedProduct> products) {
    final index = products.indexWhere((p) => p.sku == dodoSku);
    if (index < 0) throw StateError('Dodo Force seed product missing');
    return index;
  }

  static Future<void> _seedDodoForceLots(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    final index = _dodoIndex(products);
    final productId = ids[index];
    // Cheaper then dearer restocks on the same SKU (immutable purchase history).
    final deliveries = [
      (
        qty: 10.0,
        cost: 3500.0,
        lot: 'LOT-DODO-CHEAP',
        at: anchor.add(const Duration(hours: 3)),
        expiry: anchor.add(const Duration(days: 500)),
      ),
      (
        qty: 10.0,
        cost: 4800.0,
        lot: 'LOT-DODO-DEAR',
        at: anchor.add(const Duration(hours: 4)),
        expiry: anchor.add(const Duration(days: 520)),
      ),
      (
        qty: 8.0,
        cost: dodoBuy,
        lot: 'LOT-DODO-NEAR',
        at: anchor.add(const Duration(hours: 5)),
        expiry: anchor.add(const Duration(days: 15)),
      ),
      (
        qty: 6.0,
        cost: dodoBuy,
        lot: 'LOT-DODO-EXPIRED',
        at: anchor.add(const Duration(hours: 6)),
        expiry: anchor.subtract(const Duration(days: 20)),
      ),
    ];
    for (final delivery in deliveries) {
      final old = await _product(txn, productId);
      final oldQty = (old['stock_count'] as num).toDouble();
      final oldCost = (old['buying_cost'] as num).toDouble();
      final newQty = oldQty + delivery.qty;
      final average =
          ((oldQty * oldCost) + (delivery.qty * delivery.cost)) / newQty;
      final lotId = await txn.insert('inventory_lots', {
        'product_id': productId,
        'lot_code': delivery.lot,
        'qty_remaining': delivery.qty,
        'unit_cost': delivery.cost,
        'received_at': delivery.at.toIso8601String(),
        'expiry_date': delivery.expiry.toIso8601String(),
      });
      await txn.update(
        'products',
        {'stock_count': newQty, 'buying_cost': average},
        where: 'id = ?',
        whereArgs: [productId],
      );
      await InventoryTransactions.syncProductFromLots(
        txn,
        productId,
        now: delivery.at,
      );
      await txn.update(
        'products',
        {'buying_cost': average},
        where: 'id = ?',
        whereArgs: [productId],
      );
      await txn.insert('stock_moves', {
        'product_id': productId,
        'flow': 'in',
        'volume': delivery.qty,
        'unit_cost': delivery.cost,
        'operator': operator,
        'reason':
            'supplier restock Bukoola Chemical Industries; ${delivery.lot}',
        'at': delivery.at.toIso8601String(),
        'lot_id': lotId,
      });
      final journalId = await Ledger.postStockPurchase(
        value: delivery.qty * delivery.cost,
        memo: 'Dodo Force restock ${delivery.lot}',
        operator: operator,
        at: delivery.at,
        executor: txn,
      );
      await txn.insert('product_changes', {
        'product_id': productId,
        'at': delivery.at.toIso8601String(),
        'operator': operator,
        'action': 'restock',
        'field': 'stock_count',
        'old_value': '$oldQty',
        'new_value': '$newQty',
        'quantity': delivery.qty,
        'unit_cost': delivery.cost,
        'journal_entry_id': journalId,
        'status': 'recorded',
        'note':
            'Dodo Force ${delivery.lot}: cost ${delivery.cost}; '
            'weighted $oldCost → $average',
      });
    }
  }

  static Future<List<_SeedLoan>> _seedSales(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator, {
    required bool taxEnabled,
    required double vatRate,
  }) async {
    // Indices avoid expired-only opening lots so FEFO unexpired sales succeed.
    const saleIndices = [
      [3, 24, 55],
      [14, 47, 78],
      [42, 69, 104],
      [58, 83, 127],
      [25, 152, 184],
      [39, 89, 159],
      [5, 28, 63],
      [8, 33, 75],
      [15, 48, 93],
      [18, 53, 85],
      [35, 69, 103],
      [45, 98, 123],
    ];
    const channels = [
      'cash',
      'mobile',
      'loan',
      'cash',
      'mobile',
      'loan',
      'cash',
      'mobile',
      'loan',
      'cash',
      'mobile',
      'loan',
    ];
    const saleDays = [1, 2, 3, 4, 5, 6, 7, 7, 7, 4, 5, 6];
    const loanKinds = ['open', 'partial', 'paid', 'overdue'];
    const loanCustomers = [
      ('Nabirye Mixed Farm', '0772123456'),
      ('Kato Dairy Unit', '0701987654'),
      ('Achen Poultry Project', '0755123401'),
      ('Mukasa Vegetable Growers', '0788456123'),
    ];
    final loans = <_SeedLoan>[];
    var loanNumber = 0;
    for (var s = 0; s < saleIndices.length; s++) {
      final at = anchor.add(Duration(days: saleDays[s], minutes: s));
      final receipt =
          'RCP-${at.year}${at.month.toString().padLeft(2, '0')}'
          '${at.day.toString().padLeft(2, '0')}-'
          '${(s + 1).toString().padLeft(4, '0')}';
      final cart = <CartItem>[];
      var total = 0.0;
      for (var lineNo = 0; lineNo < saleIndices[s].length; lineNo++) {
        final i = saleIndices[s][lineNo];
        final current = await InventoryTransactions.loadProductWithLots(
          txn,
          ids[i],
          now: at,
        );
        final quantity = lineNo == 0 ? 2.0 : 1.0;
        if (current.unexpiredStock + 0.0001 < quantity) {
          throw StateError(
            'Seed sale lacks unexpired stock for ${current.name}',
          );
        }
        final price = current.retailPrice;
        total += quantity * price;
        cart.add(CartItem(current, quantity, unitPrice: price));
      }
      final cashFractions = [0.25, 0.15, 0.20, 0.10];
      final cashNow = channels[s] == 'loan'
          ? _money(total * cashFractions[loanNumber])
          : total;
      final saleId = await txn.insert('sales', {
        'receipt_no': receipt,
        'at': at.toIso8601String(),
        'operator': operator,
        'channel': channels[s],
        'total': total,
        'cash_received': cashNow,
        'change_due': 0,
      });
      final costOfGoods = await InventoryTransactions.recordSaleItems(
        executor: txn,
        saleId: saleId,
        receiptNo: receipt,
        items: cart,
        operator: operator,
        at: at,
      );
      await _postSale(
        txn,
        receipt: receipt,
        channel: channels[s],
        total: total,
        costOfGoods: costOfGoods,
        cashNow: cashNow,
        operator: operator,
        at: at,
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      );
      if (channels[s] == 'loan') {
        final kind = loanKinds[loanNumber];
        final customer = loanCustomers[loanNumber];
        final balance = total - cashNow;
        final pledgedDate = switch (kind) {
          'open' => anchor.add(const Duration(days: 19)),
          'partial' => anchor.add(const Duration(days: 17)),
          'paid' => anchor.add(const Duration(days: 9)),
          _ => at.add(const Duration(hours: 12)),
        };
        final loanId = await txn.insert('loans', {
          'sale_id': saleId,
          'customer_name': customer.$1,
          'contact': customer.$2,
          'cash_paid': cashNow,
          'balance': balance,
          'pledged_date': pledgedDate.toIso8601String(),
          'status': 'open',
          'at': at.toIso8601String(),
        });
        loans.add(_SeedLoan(loanId, balance, customer.$1, kind, at));
        loanNumber++;
      }
    }
    return loans;
  }

  static Future<void> _seedDodoForceSales(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator, {
    required bool taxEnabled,
    required double vatRate,
  }) async {
    final index = _dodoIndex(products);
    final productId = ids[index];
    final scenarios =
        <
          ({
            String receiptSuffix,
            double qty,
            double price,
            SaleOverrideKind overrideKind,
            SellStockPreference preference,
            String reason,
            String channel,
            Duration after,
          })
        >[
          (
            receiptSuffix: 'D001',
            qty: 1,
            price: dodoRetail,
            overrideKind: SaleOverrideKind.none,
            preference: SellStockPreference.unexpired,
            reason: '',
            channel: 'cash',
            after: const Duration(days: 2, hours: 1),
          ),
          (
            receiptSuffix: 'D002',
            qty: 1,
            price: 6500,
            overrideKind: SaleOverrideKind.none,
            preference: SellStockPreference.unexpired,
            reason: '',
            channel: 'mobile',
            after: const Duration(days: 2, hours: 2),
          ),
          (
            receiptSuffix: 'D003',
            qty: 1,
            price: 4500,
            overrideKind: SaleOverrideKind.nearExpiryMarkdown,
            preference: SellStockPreference.unexpired,
            reason: 'Near-expiry clearance below floor',
            channel: 'cash',
            after: const Duration(days: 3, hours: 1),
          ),
          (
            receiptSuffix: 'D004',
            qty: 1,
            price: 3000,
            overrideKind: SaleOverrideKind.expiredOverride,
            preference: SellStockPreference.expired,
            reason: 'Manager override for expired lot disposal sale',
            channel: 'cash',
            after: const Duration(days: 3, hours: 2),
          ),
        ];

    for (final scenario in scenarios) {
      final at = anchor.add(scenario.after);
      final product = await InventoryTransactions.loadProductWithLots(
        txn,
        productId,
        now: at,
      );
      final decision = PricingRules.evaluate(
        product: product,
        unitPrice: scenario.price,
        stockClass: scenario.preference == SellStockPreference.expired
            ? SellStockClass.expired
            : (scenario.overrideKind == SaleOverrideKind.nearExpiryMarkdown
                  ? SellStockClass.nearExpiry
                  : SellStockClass.fresh),
        now: at,
        alreadyApproved: scenario.overrideKind,
      );
      if (!decision.allowed) {
        throw StateError('Dodo Force scenario blocked: ${decision.message}');
      }
      // Reject-below-floor is proven in unit tests; seed only stores allowed paths.
      final receipt =
          'RCP-${at.year}${at.month.toString().padLeft(2, '0')}'
          '${at.day.toString().padLeft(2, '0')}-${scenario.receiptSuffix}';
      final cart = [
        CartItem(
          product,
          scenario.qty,
          unitPrice: scenario.price,
          overrideKind: scenario.overrideKind,
          overrideReason: scenario.reason,
          overrideManager: scenario.overrideKind.isOrange ? operator : '',
          stockPreference: scenario.preference,
        ),
      ];
      final total = scenario.qty * scenario.price;
      final saleId = await txn.insert('sales', {
        'receipt_no': receipt,
        'at': at.toIso8601String(),
        'operator': operator,
        'channel': scenario.channel,
        'total': total,
        'cash_received': total,
        'change_due': 0,
      });
      final costOfGoods = await InventoryTransactions.recordSaleItems(
        executor: txn,
        saleId: saleId,
        receiptNo: receipt,
        items: cart,
        operator: operator,
        at: at,
      );
      await _postSale(
        txn,
        receipt: receipt,
        channel: scenario.channel,
        total: total,
        costOfGoods: costOfGoods,
        cashNow: total,
        operator: operator,
        at: at,
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      );
      if (scenario.overrideKind.isOrange) {
        await txn.insert('audit_log', {
          'at': at.toIso8601String(),
          'operator': operator,
          'action': scenario.overrideKind.dbValue,
          'details':
              'ORANGE $receipt Dodo Force qty=${scenario.qty} '
              'price=${scenario.price} floor=$dodoFloor retail=$dodoRetail '
              'reason=${scenario.reason}. ${PricingRules.expiredSafetyWarning}',
        });
      }
    }

    // Document the rejected below-floor attempt for fresh stock (not sold).
    await txn.insert('audit_log', {
      'at': anchor.add(const Duration(days: 2, minutes: 30)).toIso8601String(),
      'operator': operator,
      'action': 'price_rejected',
      'details':
          'Dodo Force rejected sale below floor: attempted 4500 < floor $dodoFloor '
          'on unexpired/non-markdown stock (buy=$dodoBuy retail=$dodoRetail)',
    });
  }

  static Future<void> _postSale(
    DatabaseExecutor txn, {
    required String receipt,
    required String channel,
    required double total,
    required double costOfGoods,
    required double cashNow,
    required String operator,
    required DateTime at,
    required bool taxEnabled,
    required double vatRate,
  }) async {
    final vat = taxEnabled && vatRate > 0
        ? total - total / (1 + vatRate / 100)
        : 0.0;
    final lines = <Map<String, dynamic>>[];
    if (channel == 'loan') {
      lines.add({'account': Ledger.cash, 'debit': cashNow});
      lines.add({'account': Ledger.receivable, 'debit': total - cashNow});
    } else {
      lines.add({
        'account': channel == 'mobile' ? Ledger.mobileMoney : Ledger.cash,
        'debit': total,
      });
    }
    lines.add({'account': Ledger.salesRevenue, 'credit': total - vat});
    lines.add({'account': Ledger.vatPayable, 'credit': vat});
    lines.add({'account': Ledger.costOfSales, 'debit': costOfGoods});
    lines.add({'account': Ledger.inventory, 'credit': costOfGoods});
    await Ledger.post(
      type: 'sale',
      ref: receipt,
      memo: '$channel test sale',
      operator: operator,
      at: at,
      executor: txn,
      lines: lines,
    );
  }

  static Future<void> _seedLoanPayments(
    DatabaseExecutor txn,
    List<_SeedLoan> loans,
    String operator,
  ) async {
    for (final loan in loans) {
      final payments = switch (loan.kind) {
        'open' => <({double amount, String channel, Duration after})>[],
        'partial' => [
          (
            amount: _money(loan.balance * 0.40),
            channel: 'mobile',
            after: const Duration(hours: 6),
          ),
        ],
        'paid' => [
          (
            amount: _money(loan.balance * 0.45),
            channel: 'mobile',
            after: const Duration(minutes: 20),
          ),
          (
            amount: loan.balance - _money(loan.balance * 0.45),
            channel: 'cash',
            after: const Duration(minutes: 40),
          ),
        ],
        _ => [
          (
            amount: _money(loan.balance * 0.15),
            channel: 'cash',
            after: const Duration(hours: 4),
          ),
        ],
      };
      var remaining = loan.balance;
      for (final payment in payments) {
        final at = loan.saleAt.add(payment.after);
        await txn.insert('loan_payments', {
          'loan_id': loan.id,
          'amount': payment.amount,
          'operator': operator,
          'at': at.toIso8601String(),
        });
        remaining -= payment.amount;
        await txn.rawUpdate(
          'UPDATE loans SET cash_paid = cash_paid + ?, balance = ?, status = ? '
          'WHERE id = ?',
          [
            payment.amount,
            remaining,
            remaining <= 0.01 ? 'cleared' : 'open',
            loan.id,
          ],
        );
        await Ledger.postLoanPayment(
          ref: '${loan.customer} #${loan.id}',
          amount: payment.amount,
          operator: operator,
          channel: payment.channel,
          at: at,
          executor: txn,
        );
      }
    }
  }

  static Future<void> _seedSellingPriceEdits(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    const indices = [
      3,
      5,
      8,
      14,
      15,
      18,
      25,
      35,
      36,
      39,
      45,
      58,
      69,
      83,
      98,
      104,
      123,
      127,
      151,
      184,
    ];
    for (var n = 0; n < indices.length; n++) {
      final index = indices[n];
      final row = await _product(txn, ids[index]);
      final oldPrice = (row['retail_price'] as num).toDouble();
      final limit = (row['limit_price'] as num).toDouble();
      final candidate = _money(oldPrice * (n.isEven ? 1.07 : 0.96));
      final newPrice = candidate < limit ? limit : candidate;
      final at = anchor.add(Duration(days: 7, hours: 1, minutes: n));
      await txn.update(
        'products',
        {'retail_price': newPrice},
        where: 'id = ?',
        whereArgs: [ids[index]],
      );
      await txn.insert('product_changes', {
        'product_id': ids[index],
        'at': at.toIso8601String(),
        'operator': operator,
        'action': 'price_adjustment',
        'field': 'retail_price',
        'old_value': '$oldPrice',
        'new_value': '$newPrice',
        'status': 'attention',
        'note':
            'Independent selling-price edit; purchase cost and prior sales '
            'unchanged for ${products[index].sku}.',
      });
    }
  }

  static Future<void> _seedExpenses(
    DatabaseExecutor txn,
    String operator,
  ) async {
    const expenses = [
      ('Shop rent', 'premises', 850000.0),
      ('UMEME electricity', 'utilities', 185000.0),
      ('Delivery boda and fuel', 'transport', 95000.0),
      ('Receipt rolls and labels', 'supplies', 68000.0),
      ('Market-day casual labour', 'wages', 120000.0),
      ('Store cleaning and sanitation', 'maintenance', 55000.0),
    ];
    const expenseDays = [0, 1, 3, 5, 6, 7];
    for (var i = 0; i < expenses.length; i++) {
      final expense = expenses[i];
      final at = anchor.add(Duration(days: expenseDays[i], minutes: 30 + i));
      await txn.insert('expenses', {
        'description': expense.$1,
        'category': expense.$2,
        'amount': expense.$3,
        'operator': operator,
        'at': at.toIso8601String(),
      });
      await Ledger.post(
        type: 'expense',
        ref: expense.$1,
        memo: expense.$1,
        operator: operator,
        at: at,
        executor: txn,
        lines: [
          {'account': Ledger.operatingExpense, 'debit': expense.$3},
          {'account': Ledger.cash, 'credit': expense.$3},
        ],
      );
    }
  }

  static Future<void> _seedStockCorrections(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    const corrections = [(7, 2.0), (49, -1.0), (116, 3.0), (173, -2.0)];
    for (var i = 0; i < corrections.length; i++) {
      final correction = corrections[i];
      final current = await _product(txn, ids[correction.$1]);
      final oldQty = (current['stock_count'] as num).toDouble();
      final cost = (current['buying_cost'] as num).toDouble();
      final delta = correction.$2;
      if (oldQty + delta < 0) {
        throw StateError('Seed correction would create negative stock');
      }
      final product = Product.fromRow(current);
      await InventoryTransactions.adjustStock(
        product: product,
        newQuantity: oldQty + delta,
        operator: operator,
        reason: delta > 0 ? 'units found during count' : 'damaged or missing',
        executor: txn,
      );
      // cost retained for clarity in the seed narrative / future asserts.
      assert(cost >= 0);
    }
  }

  static Future<void> _seedShiftsAndAudit(
    DatabaseExecutor txn,
    int managerId,
    String operator,
  ) async {
    for (var i = 0; i < 3; i++) {
      final login = anchor.add(Duration(days: 5 + i));
      await txn.insert('shifts', {
        'staff_id': managerId,
        'username': operator,
        'login_at': login.toIso8601String(),
        'logout_at': i == 2
            ? null
            : login.add(const Duration(hours: 9)).toIso8601String(),
      });
    }
    const events = [
      ('demo_seed', 'Reset and loaded 200 Agri POS test products with lots'),
      ('opening_inventory', 'Opening inventory and equity posted'),
      ('restock', '80 deliveries: two changing costs for 40 products'),
      ('sale', '12 multi-line sales across cash, mobile and loan'),
      (
        'dodo_force',
        'Dodo Force buy 4000 / floor 5000 / retail 6000 scenarios',
      ),
      ('loan_payment', 'Open, partial, paid and overdue credit examples'),
      (
        'price_adjustment',
        '20 selling-price edits without product duplication',
      ),
      ('expense', '6 operating expenses across categories and dates'),
      ('stock_adjustment', '4 physical count corrections'),
      (
        'expiry_review',
        'Expired + fresh lots on same SKUs; FEFO unexpired sales',
      ),
    ];
    for (var i = 0; i < events.length; i++) {
      await txn.insert('audit_log', {
        'at': anchor
            .add(Duration(days: i > 7 ? 7 : i, minutes: i))
            .toIso8601String(),
        'operator': operator,
        'action': events[i].$1,
        'details': events[i].$2,
      });
    }
  }

  static Future<Map<String, Object?>> _product(
    DatabaseExecutor txn,
    int id,
  ) async {
    final rows = await txn.query('products', where: 'id = ?', whereArgs: [id]);
    if (rows.length != 1) throw StateError('Missing seed product $id');
    return rows.single;
  }

  static double _money(double value) => (value / 100).round() * 100.0;
}

class SeedSummary {
  final int products;
  final double openingInventory;
  final double openingCash;
  final double endingInventory;
  final double journalDebits;
  final double journalCredits;

  const SeedSummary({
    required this.products,
    required this.openingInventory,
    required this.openingCash,
    required this.endingInventory,
    required this.journalDebits,
    required this.journalCredits,
  });
}

class _SeedProduct {
  final String name;
  final String category;
  final String unit;
  final double cost;
  final double limit;
  final double retail;
  final double stock;
  final double threshold;
  final DateTime? expiry;
  final String barcode;
  final String sku;
  final String supplier;
  final String lot;
  final bool active;

  const _SeedProduct({
    required this.name,
    required this.category,
    required this.unit,
    required this.cost,
    required this.limit,
    required this.retail,
    required this.stock,
    required this.threshold,
    required this.expiry,
    required this.barcode,
    required this.sku,
    required this.supplier,
    required this.lot,
    required this.active,
  });

  Map<String, Object?> get row => {
    'name': name,
    'category': category,
    'unit': unit,
    'buying_cost': cost,
    'limit_price': limit,
    'retail_price': retail,
    'stock_count': stock,
    'low_stock_threshold': threshold,
    'expiry_date': expiry?.toIso8601String(),
    'barcode': barcode,
    'tag': '$sku | $supplier | $lot',
    'active': active ? 1 : 0,
    'created_at': AgriDemoSeed.anchor.toIso8601String(),
  };
}

class _SeedLoan {
  final int id;
  final double balance;
  final String customer;
  final String kind;
  final DateTime saleAt;
  const _SeedLoan(this.id, this.balance, this.customer, this.kind, this.saleAt);
}

class _Pack {
  final String label;
  final String unit;
  final double multiplier;
  const _Pack(this.label, this.unit, this.multiplier);
}

class _Family {
  final String name;
  final String category;
  final String categoryCode;
  final double baseCost;
  final bool shelfLife;
  final List<_Pack> packs;
  const _Family(
    this.name,
    this.category,
    this.categoryCode,
    this.baseCost,
    this.shelfLife,
    this.packs,
  );
}

const _seedPacks = [
  _Pack('100 g sachet', 'sachet', 0.1),
  _Pack('500 g pack', 'pack', 0.45),
  _Pack('1 kg pack', 'pack', 0.82),
  _Pack('5 kg bag', 'bag', 3.7),
  _Pack('10 kg bag', 'bag', 7.0),
];
const _chemicalPacks = [
  _Pack('100 ml bottle', 'bottle', 0.16),
  _Pack('250 ml bottle', 'bottle', 0.34),
  _Pack('500 ml bottle', 'bottle', 0.62),
  _Pack('1 L bottle', 'bottle', 1),
  _Pack('5 L jerrycan', 'jerrycan', 4.5),
];
const _fertilizerPacks = [
  _Pack('1 kg pack', 'pack', 0.025),
  _Pack('5 kg bag', 'bag', 0.12),
  _Pack('10 kg bag', 'bag', 0.23),
  _Pack('25 kg bag', 'bag', 0.55),
  _Pack('50 kg bag', 'bag', 1),
];
const _vetPacks = [
  _Pack('10 ml vial', 'vial', 0.25),
  _Pack('50 ml vial', 'vial', 0.6),
  _Pack('100 ml bottle', 'bottle', 1),
  _Pack('500 ml bottle', 'bottle', 4.1),
  _Pack('1 L bottle', 'bottle', 7.5),
];
const _feedPacks = [
  _Pack('1 kg pack', 'pack', 0.04),
  _Pack('5 kg bag', 'bag', 0.18),
  _Pack('10 kg bag', 'bag', 0.34),
  _Pack('25 kg bag', 'bag', 0.72),
  _Pack('50 kg bag', 'bag', 1.3),
];
const _toolPacks = [
  _Pack('economy', 'pc', 0.65),
  _Pack('standard', 'pc', 1),
  _Pack('heavy duty', 'pc', 1.55),
  _Pack('professional', 'pc', 2.1),
  _Pack('contractor pack', 'set', 4.2),
];
const _producePacks = [
  _Pack('1 kg', 'kg', 1),
  _Pack('5 kg', 'bag', 4.7),
  _Pack('10 kg', 'bag', 9),
  _Pack('25 kg', 'bag', 21),
  _Pack('50 kg', 'bag', 39),
];

const List<_Family> _families = [
  _Family(
    'Longe 10H hybrid maize seed',
    'Seeds',
    'SED',
    90000,
    true,
    _seedPacks,
  ),
  _Family(
    'Longe 5D drought-tolerant maize seed',
    'Seeds',
    'SED',
    82000,
    true,
    _seedPacks,
  ),
  _Family(
    'NABE 17 climbing bean seed',
    'Seeds',
    'SED',
    48000,
    true,
    _seedPacks,
  ),
  _Family('NABE 15 bush bean seed', 'Seeds', 'SED', 44000, true, _seedPacks),
  _Family('NERICA 4 upland rice seed', 'Seeds', 'SED', 36000, true, _seedPacks),
  _Family(
    'Serenut 14R groundnut seed',
    'Seeds',
    'SED',
    62000,
    true,
    _seedPacks,
  ),
  _Family('Sorghum SESO 3 seed', 'Seeds', 'SED', 33000, true, _seedPacks),
  _Family(
    'Sukuma wiki vegetable seed',
    'Seeds',
    'SED',
    125000,
    true,
    _seedPacks,
  ),
  _Family(
    'NPK 17-17-17 fertilizer',
    'Fertilizers',
    'FER',
    185000,
    true,
    _fertilizerPacks,
  ),
  _Family(
    'DAP 18-46-0 fertilizer',
    'Fertilizers',
    'FER',
    205000,
    true,
    _fertilizerPacks,
  ),
  _Family(
    'Urea 46% N fertilizer',
    'Fertilizers',
    'FER',
    170000,
    true,
    _fertilizerPacks,
  ),
  _Family(
    'CAN top-dressing fertilizer',
    'Fertilizers',
    'FER',
    155000,
    true,
    _fertilizerPacks,
  ),
  _Family(
    'Glyphosate 480 SL herbicide',
    'Herbicides',
    'HER',
    32000,
    true,
    _chemicalPacks,
  ),
  _Family(
    '2,4-D Amine 720 SL herbicide',
    'Herbicides',
    'HER',
    28000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Atrazine 500 SC herbicide',
    'Herbicides',
    'HER',
    42000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Paraquat alternative contact herbicide',
    'Herbicides',
    'HER',
    39000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Lambda-cyhalothrin 50 EC insecticide',
    'Insecticides',
    'INS',
    36000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Imidacloprid 200 SL insecticide',
    'Insecticides',
    'INS',
    52000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Cypermethrin 10 EC insecticide',
    'Insecticides',
    'INS',
    30000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Emamectin benzoate 5 WG insecticide',
    'Insecticides',
    'INS',
    76000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Mancozeb 80 WP fungicide',
    'Fungicides',
    'FUN',
    42000,
    true,
    _seedPacks,
  ),
  _Family(
    'Metalaxyl + Mancozeb fungicide',
    'Fungicides',
    'FUN',
    68000,
    true,
    _seedPacks,
  ),
  _Family(
    'Copper oxychloride 50 WP fungicide',
    'Fungicides',
    'FUN',
    56000,
    true,
    _seedPacks,
  ),
  _Family(
    'Oxytetracycline 10% injection',
    'Veterinary Medicines',
    'VET',
    24000,
    true,
    _vetPacks,
  ),
  _Family(
    'Ivermectin 1% injection',
    'Veterinary Medicines',
    'VET',
    28000,
    true,
    _vetPacks,
  ),
  _Family(
    'Albendazole oral suspension',
    'Veterinary Medicines',
    'VET',
    18000,
    true,
    _vetPacks,
  ),
  _Family(
    'Multivitamin poultry solution',
    'Veterinary Medicines',
    'VET',
    16000,
    true,
    _vetPacks,
  ),
  _Family(
    'Amitraz 12.5% tick wash',
    'Veterinary Medicines',
    'VET',
    30000,
    true,
    _chemicalPacks,
  ),
  _Family(
    'Dairy meal concentrate',
    'Animal Feeds',
    'FED',
    68000,
    true,
    _feedPacks,
  ),
  _Family(
    'Broiler starter mash',
    'Animal Feeds',
    'FED',
    76000,
    true,
    _feedPacks,
  ),
  _Family('Layer growers mash', 'Animal Feeds', 'FED', 71000, true, _feedPacks),
  _Family('Pig finisher meal', 'Animal Feeds', 'FED', 64000, true, _feedPacks),
  _Family('Knapsack sprayer', 'Farm Tools', 'TOL', 115000, false, _toolPacks),
  _Family(
    'Garden hoe with handle',
    'Farm Tools',
    'TOL',
    18000,
    false,
    _toolPacks,
  ),
  _Family('Panga machete', 'Farm Tools', 'TOL', 22000, false, _toolPacks),
  _Family('Watering can', 'Farm Tools', 'TOL', 26000, false, _toolPacks),
  _Family('Dry maize grain', 'Produce', 'PRO', 1800, true, _producePacks),
  _Family('NABE dry beans', 'Produce', 'PRO', 4200, true, _producePacks),
  _Family('Fresh matooke fingers', 'Produce', 'PRO', 1600, true, _producePacks),
  _Family('Sunflower seed grain', 'Produce', 'PRO', 3000, true, _producePacks),
];
