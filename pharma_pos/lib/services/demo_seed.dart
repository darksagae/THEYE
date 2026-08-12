import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import 'barcode_generator.dart';
import 'csv_codec.dart';
import 'ledger.dart';

/// Deterministic, destructive Pharma POS test-data seed.
///
/// Loads [productCount] medicines from [data/pharma_demo_seed.csv] (curated
/// from the THEYE drug catalogue), then writes products with batch/expiry,
/// barcodes, stock moves and balanced opening books. Staff accounts and the
/// chart of accounts are preserved.
///
/// The caller must supply the already-confirmed Pharma POS database. Prefer
/// temp storage via [TheyeStorage.overrideRootForTesting]; the live bin runner
/// requires `--confirm-pharma-reset`.
class PharmaDemoSeed {
  PharmaDemoSeed._();

  static const productCount = 259;
  static final anchor = DateTime.utc(2026, 8, 1, 9);
  static const operatorName = 'manager';
  static const defaultCatalogPath = 'data/pharma_demo_seed.csv';
  static const sentinelSku = 'PH-SENT-01';
  static const sentinelBarcode = '2902608999992';
  static const sentinelName = 'Panadol Extra 500 mg tablet · SKU PH-SENT-01';

  static Future<SeedSummary> resetAndSeed(
    Database database, {
    String? catalogPath,
    bool taxEnabled = false,
    double vatRate = 18,
  }) async {
    if (vatRate < 0 || vatRate >= 100) {
      throw ArgumentError.value(vatRate, 'vatRate', 'Must be 0..<100');
    }
    final catalog = await _loadCatalog(catalogPath ?? defaultCatalogPath);
    return database.transaction((txn) async {
      await _assertPharmaSchema(txn);
      final manager = await txn.rawQuery(
        "SELECT id, username FROM staff WHERE role = 'manager' "
        'ORDER BY active DESC, id LIMIT 1',
      );
      if (manager.isEmpty) {
        throw StateError(
          'Pharma POS seed requires an existing manager account.',
        );
      }
      final managerId = manager.single['id'] as int;
      final operator = manager.single['username'] as String;

      await _clearOperationalData(txn);
      final products = _buildProducts(catalog);
      if (products.length != productCount) {
        throw StateError(
          'Expected $productCount products, got ${products.length}',
        );
      }
      _assertUniqueProducts(products);

      for (final row in catalog) {
        await txn.insert(
          'drug_catalog',
          {
            'name': row.name,
            'generic_name': row.genericName,
            'form': row.form,
            'strength': row.strength,
            'category': row.category,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      var openingInventory = 0.0;
      final ids = <int>[];
      for (var i = 0; i < products.length; i++) {
        final item = products[i];
        final err = item.asProduct.validate();
        if (err != null) {
          throw StateError('Invalid seed medicine ${item.name}: $err');
        }
        final id = await txn.insert('products', item.row);
        ids.add(id);
        final stock = item.stock;
        if (stock > 0) {
          openingInventory += stock * item.cost;
          await txn.insert('stock_moves', {
            'product_id': id,
            'flow': 'in',
            'volume': stock,
            'unit_cost': item.cost,
            'operator': operator,
            'reason': 'seed opening inventory; ${item.batch}',
            'at': anchor.toIso8601String(),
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
          'note': '${item.sku}; ${item.supplier}; ${item.batch}',
        });
      }

      const openingCash = 50000000.0;
      final openingEntry = await Ledger.post(
        type: 'opening_balance',
        ref: 'PHARMA-DEMO-OPENING',
        memo: 'Deterministic Pharma POS test opening balances',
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
      await _seedSales(
        txn,
        products,
        ids,
        operator,
        taxEnabled: taxEnabled,
        vatRate: vatRate,
      );
      await _seedExpenses(txn, operator);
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
        drugCatalog: products.length,
        openingInventory: openingInventory,
        openingCash: openingCash,
        endingInventory: reconciliation.physicalValue,
        journalDebits: debit,
        journalCredits: credit,
      );
    });
  }

  static Future<List<_CatalogRow>> _loadCatalog(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw StateError(
        'Pharma demo seed catalogue missing at $path '
        '(run from pharma_pos or pass an absolute path).',
      );
    }
    final lines = await file.readAsLines();
    if (lines.isEmpty) {
      throw StateError('Pharma demo seed catalogue is empty: $path');
    }
    final header = CsvCodec.decodeRow(lines.first)
        .map((h) => h.trim().toLowerCase())
        .toList();
    String cell(List<String> cells, String column) {
      final at = header.indexOf(column);
      return at >= 0 && at < cells.length ? cells[at].trim() : '';
    }

    final rows = <_CatalogRow>[];
    final seen = <String>{};
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) continue;
      final cells = CsvCodec.decodeRow(lines[i]);
      final name = cell(cells, 'name');
      if (name.isEmpty) continue;
      final form = cell(cells, 'form');
      final strength = cell(cells, 'strength');
      final key =
          '${name.toLowerCase()}|${strength.toLowerCase()}|${form.toLowerCase()}';
      if (!seen.add(key)) continue;
      rows.add(
        _CatalogRow(
          name: name,
          genericName: cell(cells, 'generic_name'),
          form: form,
          strength: strength,
          category: cell(cells, 'category'),
        ),
      );
      if (rows.length >= productCount) break;
    }
    if (rows.length < productCount) {
      throw StateError(
        'Catalogue has only ${rows.length} unique medicines; '
        'need $productCount.',
      );
    }
    return rows.take(productCount).toList();
  }

  static Future<void> _assertPharmaSchema(DatabaseExecutor txn) async {
    const required = {
      'products',
      'drug_catalog',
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
    };
    final rows = await txn.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final actual = rows.map((row) => row['name'] as String).toSet();
    final missing = required.difference(actual);
    if (missing.isNotEmpty) {
      throw StateError(
        'Refusing destructive seed: database is not the Pharma POS schema '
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
    final batches = <String>{};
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
      if (!batches.add(product.batch)) {
        throw StateError('Duplicate batch number: ${product.batch}');
      }
    }
  }

  static Future<void> _clearOperationalData(DatabaseExecutor txn) async {
    const tables = [
      'loan_payments',
      'loans',
      'return_items',
      'returns',
      'sale_payments',
      'sale_items',
      'sales',
      'purchase_order_items',
      'purchase_orders',
      'drawer_reconciliations',
      'product_changes',
      'stock_moves',
      'expenses',
      'audit_log',
      'shifts',
      'inventory_baselines',
      'journal_lines',
      'journal_entries',
      'products',
      'drug_catalog',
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

  static List<_SeedProduct> _buildProducts(List<_CatalogRow> catalog) {
    final suppliers = [
      'Joint Medical Store',
      'Abacus Pharma',
      'Surgipharm Uganda',
      'Quality Chemicals',
      'Cipla Quality Chemical',
      'Kampala Pharmaceutical',
      'Medipharm Distributors',
      'Crown Healthcare',
    ];
    final products = <_SeedProduct>[];
    for (var i = 0; i < catalog.length; i++) {
      final row = catalog[i];
      final cost = _money(800 + (i % 40) * 250 + (i % 7) * 100);
      final limit = _money(cost * (1.10 + (i % 3) * 0.03));
      final retail = _money(limit * (1.08 + (i % 4) * 0.04));
      final stockPattern = <double>[0, 2, 5, 12, 30, 75, 8, 1, 20, 50];
      final stock = stockPattern[i % stockPattern.length];
      final threshold = <double>[3, 5, 8, 12][i % 4];
      final sku =
          'PH-${_categoryCode(row.category)}-'
          '${(i + 1).toString().padLeft(3, '0')}';
      final supplier = suppliers[i % suppliers.length];
      final batch = 'BATCH-2026-${(i + 101).toString().padLeft(3, '0')}';
      // Pharmacy rules require expiry; vary status for UI / expiry filters.
      final expiry = switch (i % 5) {
        0 => anchor.subtract(const Duration(days: 30)),
        1 => anchor.add(const Duration(days: 21)),
        2 => anchor.add(const Duration(days: 120)),
        3 => anchor.add(const Duration(days: 400)),
        _ => anchor.add(const Duration(days: 720)),
      };
      final displayName = [
        row.name,
        if (row.strength.isNotEmpty) row.strength,
        if (row.form.isNotEmpty) row.form,
      ].join(' ');
      products.add(
        _SeedProduct(
          catalogName: row.name,
          name: '$displayName · SKU $sku',
          genericName: row.genericName,
          form: row.form,
          strength: row.strength,
          category: row.category.isEmpty ? 'Other medicine' : row.category,
          cost: cost,
          limit: limit,
          retail: retail,
          stock: stock,
          threshold: threshold,
          expiry: expiry,
          barcode: BarcodeGenerator.ean13(i + 1),
          sku: sku,
          supplier: supplier,
          batch: batch,
          active: i % 19 != 0,
        ),
      );
    }
    // Swap the last row for a fixed protect-existing / barcode sentinel.
    if (products.isNotEmpty) {
      products[products.length - 1] = _SeedProduct(
        catalogName: 'Panadol Extra',
        name: sentinelName,
        genericName: 'Paracetamol',
        form: 'Tablet',
        strength: '500 mg',
        category: 'Analgesics',
        cost: 700,
        limit: 1000,
        retail: 1200,
        stock: 24,
        threshold: 5,
        expiry: anchor.add(const Duration(days: 500)),
        barcode: sentinelBarcode,
        sku: sentinelSku,
        supplier: 'Joint Medical Store',
        batch: 'BATCH-SENT-OPEN',
        active: true,
      );
    }
    return products;
  }

  static String _categoryCode(String category) {
    final words = category
        .trim()
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'MED';
    if (words.length == 1) {
      final w = words.first.toUpperCase();
      return (w.length >= 3 ? w.substring(0, 3) : w.padRight(3, 'X'));
    }
    return words.take(3).map((w) => w[0].toUpperCase()).join().padRight(3, 'X');
  }

  static Future<void> _seedRestocks(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    final indices = List.generate(25, (index) => 4 + index * 9)
        .where((i) => i < products.length)
        .toList();
    for (var n = 0; n < indices.length; n++) {
      final productIndex = indices[n];
      final item = products[productIndex];
      final qty = 5.0 + n % 4;
      final deliveryCost = _money(item.cost * (n.isEven ? 1.12 : 0.94));
      final old = await _product(txn, ids[productIndex]);
      final oldQty = (old['stock_count'] as num).toDouble();
      final oldCost = (old['buying_cost'] as num).toDouble();
      final newQty = oldQty + qty;
      final average = newQty <= 0
          ? deliveryCost
          : ((oldQty * oldCost) + (qty * deliveryCost)) / newQty;
      final at = anchor.add(Duration(hours: 2, minutes: n));
      final lotCode = '${item.batch}-R${n + 1}';
      await txn.update(
        'products',
        {
          'stock_count': newQty,
          'buying_cost': average,
          // Keep a single current batch on the product row (pharmacy model).
          'batch_no': lotCode,
          'expiry_date': item.expiry
              .add(Duration(days: 30 + n * 10))
              .toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [ids[productIndex]],
      );
      await txn.insert('stock_moves', {
        'product_id': ids[productIndex],
        'flow': 'in',
        'volume': qty,
        'unit_cost': deliveryCost,
        'operator': operator,
        'reason': 'supplier restock ${item.supplier}; $lotCode',
        'at': at.toIso8601String(),
      });
      final journalId = await Ledger.postStockPurchase(
        value: qty * deliveryCost,
        memo: 'restock ${item.name}',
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
        'quantity': qty,
        'unit_cost': deliveryCost,
        'journal_entry_id': journalId,
        'status': 'recorded',
        'note': 'Restock batch $lotCode; weighted $oldCost → $average',
      });
    }
  }

  static Future<void> _seedSales(
    DatabaseExecutor txn,
    List<_SeedProduct> products,
    List<int> ids,
    String operator, {
    required bool taxEnabled,
    required double vatRate,
  }) async {
    // Prefer unexpired, in-stock lines (indices with stock and future expiry).
    const saleIndices = [
      [3, 14, 28],
      [8, 22, 41],
      [11, 33, 55],
      [16, 44, 72],
      [19, 48, 88],
      [24, 61, 99],
    ];
    const channels = ['cash', 'mobile', 'loan', 'cash', 'card', 'mobile'];
    for (var s = 0; s < saleIndices.length; s++) {
      final at = anchor.add(Duration(days: 1 + s, minutes: s * 7));
      final receipt =
          'RCP-${at.year}${at.month.toString().padLeft(2, '0')}'
          '${at.day.toString().padLeft(2, '0')}-'
          '${(s + 1).toString().padLeft(4, '0')}';
      final cart = <CartItem>[];
      var total = 0.0;
      for (var lineNo = 0; lineNo < saleIndices[s].length; lineNo++) {
        final i = saleIndices[s][lineNo];
        if (i >= products.length) continue;
        final row = await _product(txn, ids[i]);
        final product = Product.fromRow(row);
        if (product.stockCount < 1) continue;
        if (product.expired) continue;
        final quantity = lineNo == 0 ? 2.0 : 1.0;
        if (product.stockCount + 0.0001 < quantity) continue;
        total += quantity * product.retailPrice;
        cart.add(CartItem(product, quantity));
      }
      if (cart.isEmpty || total <= 0) continue;

      final cashNow = channels[s] == 'loan' ? _money(total * 0.25) : total;
      final saleId = await txn.insert('sales', {
        'receipt_no': receipt,
        'at': at.toIso8601String(),
        'operator': operator,
        'channel': channels[s],
        'total': total,
        'cash_received': cashNow,
        'change_due': 0,
        'pay_method': channels[s] == 'card' ? 'chip' : '',
        'discount': 0,
        'commission': 0,
      });
      var costOfGoods = 0.0;
      for (final line in cart) {
        final p = line.product;
        costOfGoods += line.qty * p.buyingCost;
        await txn.insert('sale_items', {
          'sale_id': saleId,
          'product_id': p.id,
          'name': p.name,
          'qty': line.qty,
          'unit_price': p.retailPrice,
          'total': line.qty * p.retailPrice,
          'batch_no': p.batchNo,
          'expiry_date': p.expiryDate?.toIso8601String(),
        });
        await txn.rawUpdate(
          'UPDATE products SET stock_count = stock_count - ? WHERE id = ?',
          [line.qty, p.id],
        );
        await txn.insert('stock_moves', {
          'product_id': p.id,
          'flow': 'out',
          'volume': line.qty,
          'unit_cost': p.buyingCost,
          'operator': operator,
          'reason': 'sale $receipt',
          'at': at.toIso8601String(),
        });
      }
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
        await txn.insert('loans', {
          'sale_id': saleId,
          'customer_name': 'Amina N.',
          'contact': '0772000111',
          'cash_paid': cashNow,
          'balance': total - cashNow,
          'pledged_date': anchor.add(const Duration(days: 14)).toIso8601String(),
          'status': 'open',
          'at': at.toIso8601String(),
        });
      }
    }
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
    } else if (channel == 'card') {
      lines.add({'account': Ledger.cardBank, 'debit': total});
    } else {
      lines.add({
        'account': channel == 'mobile' ? Ledger.mobileMoney : Ledger.cash,
        'debit': total,
      });
    }
    lines.add({'account': Ledger.salesRevenue, 'credit': total - vat});
    if (vat > 0) {
      lines.add({'account': Ledger.vatPayable, 'credit': vat});
    }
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

  static Future<void> _seedExpenses(
    DatabaseExecutor txn,
    String operator,
  ) async {
    const expenses = [
      ('Shop rent', 'premises', 1200000.0),
      ('UMEME electricity', 'utilities', 210000.0),
      ('Fridge maintenance', 'maintenance', 95000.0),
      ('Receipt rolls', 'supplies', 42000.0),
    ];
    for (var i = 0; i < expenses.length; i++) {
      final expense = expenses[i];
      final at = anchor.add(Duration(days: i + 1, minutes: 40));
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

  static Future<void> _seedShiftsAndAudit(
    DatabaseExecutor txn,
    int managerId,
    String operator,
  ) async {
    for (var i = 0; i < 2; i++) {
      final login = anchor.add(Duration(days: 2 + i));
      await txn.insert('shifts', {
        'staff_id': managerId,
        'username': operator,
        'login_at': login.toIso8601String(),
        'logout_at': i == 1
            ? null
            : login.add(const Duration(hours: 8)).toIso8601String(),
      });
    }
    const events = [
      (
        'demo_seed',
        'Reset and loaded 259 Pharma POS test medicines with batch/expiry',
      ),
      ('opening_inventory', 'Opening inventory and equity posted'),
      ('restock', 'Supplier restocks with new batch numbers'),
      ('sale', 'Multi-line sales across cash, mobile, card and loan'),
      ('expense', 'Operating expenses posted to books'),
      (
        'expiry_review',
        'Expired, near-expiry and future batches present on product rows',
      ),
    ];
    for (var i = 0; i < events.length; i++) {
      await txn.insert('audit_log', {
        'at': anchor.add(Duration(days: i, minutes: i)).toIso8601String(),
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
  final int drugCatalog;
  final double openingInventory;
  final double openingCash;
  final double endingInventory;
  final double journalDebits;
  final double journalCredits;

  const SeedSummary({
    required this.products,
    required this.drugCatalog,
    required this.openingInventory,
    required this.openingCash,
    required this.endingInventory,
    required this.journalDebits,
    required this.journalCredits,
  });
}

class _CatalogRow {
  final String name;
  final String genericName;
  final String form;
  final String strength;
  final String category;

  const _CatalogRow({
    required this.name,
    required this.genericName,
    required this.form,
    required this.strength,
    required this.category,
  });
}

class _SeedProduct {
  final String catalogName;
  final String name;
  final String genericName;
  final String form;
  final String strength;
  final String category;
  final double cost;
  final double limit;
  final double retail;
  final double stock;
  final double threshold;
  final DateTime expiry;
  final String barcode;
  final String sku;
  final String supplier;
  final String batch;
  final bool active;

  const _SeedProduct({
    required this.catalogName,
    required this.name,
    required this.genericName,
    required this.form,
    required this.strength,
    required this.category,
    required this.cost,
    required this.limit,
    required this.retail,
    required this.stock,
    required this.threshold,
    required this.expiry,
    required this.barcode,
    required this.sku,
    required this.supplier,
    required this.batch,
    required this.active,
  });

  Product get asProduct => Product(
        name: name,
        category: category,
        buyingCost: cost,
        limitPrice: limit,
        retailPrice: retail,
        stockCount: stock,
        lowStockThreshold: threshold,
        expiryDate: expiry,
        barcode: barcode,
        tag: [
          if (genericName.isNotEmpty) genericName,
          if (strength.isNotEmpty) strength,
          if (form.isNotEmpty) form,
        ].join(' · '),
        batchNo: batch,
        supplier: supplier,
        genericName: genericName,
        strength: strength,
        form: form,
        qtyPerPack: 1,
        packCost: cost,
        packSalePrice: retail,
      );

  Map<String, Object?> get row => {
        'name': name,
        'category': category,
        'buying_cost': cost,
        'limit_price': limit,
        'retail_price': retail,
        'stock_count': stock,
        'low_stock_threshold': threshold,
        'expiry_date': expiry.toIso8601String(),
        'barcode': barcode,
        'tag': [
          if (genericName.isNotEmpty) genericName,
          if (strength.isNotEmpty) strength,
          if (form.isNotEmpty) form,
        ].join(' · '),
        'batch_no': batch,
        'sales_ledger': '',
        'reorder_qty': threshold * 2,
        'supplier': supplier,
        'generic_name': genericName,
        'strength': strength,
        'form': form,
        'usage_text': '',
        'description': '',
        'qty_per_pack': 1,
        'pack_cost': cost,
        'pack_sale_price': retail,
        'active': active ? 1 : 0,
        'created_at': PharmaDemoSeed.anchor.toIso8601String(),
      };
}
