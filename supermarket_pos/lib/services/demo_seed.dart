import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'barcode_generator.dart';
import 'ledger.dart';

/// Deterministic, destructive Supermarket POS grocery catalogue seed.
///
/// The caller must supply the already-opened Supermarket POS database.
/// Staff accounts and the chart of accounts are preserved; operational
/// tables (products, stock, sales, journals, …) are wiped and reloaded.
class SupermarketDemoSeed {
  SupermarketDemoSeed._();

  static const productCount = 259;
  static final anchor = DateTime.utc(2026, 8, 1, 9);
  static const operatorName = 'manager';
  static const openingCash = 50000000.0;

  /// Wipe operational data and load [productCount] grocery SKUs with opening
  /// inventory posted to the books. Safe to call repeatedly — output is
  /// deterministic for the same schema/version.
  static Future<SeedSummary> resetAndSeed(Database database) async {
    await _assertSupermarketSchema(database);
    final manager = await database.rawQuery(
      "SELECT id, username FROM staff WHERE role = 'manager' "
      'ORDER BY active DESC, id LIMIT 1',
    );
    if (manager.isEmpty) {
      throw StateError(
        'Supermarket POS seed requires an existing manager account.',
      );
    }
    final managerId = manager.single['id'] as int;
    final operator = manager.single['username'] as String;

    await _clearOperationalData(database);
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
      final id = await database.insert('products', item.row);
      ids.add(id);
      final stock = item.stock;
      if (stock > 0) {
        openingInventory += stock * item.cost;
        await database.insert('stock_moves', {
          'product_id': id,
          'flow': 'in',
          'volume': stock,
          'unit_cost': item.cost,
          'operator': operator,
          'reason': 'seed opening inventory; ${item.sku}',
          'at': anchor.toIso8601String(),
        });
      }
    }

    await Ledger.post(
      type: 'opening_balance',
      ref: 'SUPER-DEMO-OPENING',
      memo: 'Deterministic supermarket POS test opening balances',
      operator: operator,
      at: anchor,
      lines: [
        {'account': Ledger.inventory, 'debit': openingInventory},
        {'account': Ledger.cash, 'debit': openingCash},
        {'account': Ledger.equity, 'credit': openingInventory + openingCash},
      ],
    );

    await _seedSales(database, products, ids, operator);
    await _seedExpenses(database, operator);
    await _seedShiftsAndAudit(database, managerId, operator);

    final check = await Ledger.inventoryCheck();
    if (!check.balanced) {
      throw StateError(
        'Seed inventory does not reconcile: physical='
        '${check.physicalValue}, history=${check.expectedValue}, '
        'journal=${check.journalValue}',
      );
    }
    final balance = await database.rawQuery(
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
      endingInventory: check.physicalValue,
      journalDebits: debit,
      journalCredits: credit,
    );
  }

  static Future<void> _assertSupermarketSchema(DatabaseExecutor txn) async {
    const required = {
      'products',
      'stock_moves',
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
      'audit_log',
    };
    final rows = await txn.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final actual = rows.map((row) => row['name'] as String).toSet();
    final missing = required.difference(actual);
    if (missing.isNotEmpty) {
      throw StateError(
        'Refusing destructive seed: database is not the Supermarket POS '
        'schema (missing ${missing.join(', ')}).',
      );
    }
    // Agri-only tables must not be present — refuse to wipe the wrong shop.
    if (actual.contains('inventory_lots') ||
        actual.contains('commodity_catalog')) {
      throw StateError(
        'Refusing destructive seed: database looks like Agri POS, not '
        'Supermarket POS.',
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
      'sale_items',
      'sales',
      'stock_moves',
      'expenses',
      'audit_log',
      'shifts',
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
      'Bidco Uganda',
      'Mukwano Industries',
      'Britannia Allied',
      'Riham Foods',
      'Fresh Cuts Kampala',
      'Nile Breweries Supply',
      'Sameer Agriculture',
      'Unilever Uganda',
    ];
    final products = <_SeedProduct>[];
    for (var familyIndex = 0; familyIndex < _families.length; familyIndex++) {
      final family = _families[familyIndex];
      for (var packIndex = 0; packIndex < family.packs.length; packIndex++) {
        final index = products.length;
        final pack = family.packs[packIndex];
        final cost = _money(family.baseCost * pack.multiplier);
        final limit = _money(cost * (1.08 + (index % 3) * 0.02));
        final retail = _money(limit * (1.08 + (index % 4) * 0.02));
        final stockPattern = <double>[0, 2, 5, 12, 30, 75, 8, 1, 20, 50];
        final stock = stockPattern[index % stockPattern.length];
        final threshold = <double>[3, 5, 8, 12][index % 4];
        final sku =
            'SM-${family.categoryCode}-'
            '${(familyIndex + 1).toString().padLeft(2, '0')}-'
            '${(packIndex + 1).toString().padLeft(2, '0')}';
        final supplier =
            suppliers[(familyIndex + packIndex) % suppliers.length];
        final expiry = family.shelfLife
            ? switch (index % 5) {
                0 => null,
                1 => anchor.subtract(const Duration(days: 10)),
                2 => anchor.add(const Duration(days: 14)),
                3 => anchor.add(const Duration(days: 90)),
                _ => anchor.add(const Duration(days: 365)),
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
            active: index % 19 != 0,
          ),
        );
      }
    }
    return products;
  }

  static Future<void> _seedSales(
    Database database,
    List<_SeedProduct> products,
    List<int> ids,
    String operator,
  ) async {
    // Distinct indices whose opening stock pattern is >= 5 (qty 2 + later lines).
    const saleIndices = [
      [2, 12, 22],
      [3, 13, 23],
      [4, 14, 24],
      [5, 15, 25],
      [6, 16, 26],
      [8, 18, 28],
    ];
    const channels = ['cash', 'mobile', 'loan', 'cash', 'mobile', 'loan'];
    const saleDays = [1, 2, 3, 4, 5, 6];
    const loanCustomers = [
      ('Nakato Household', '0772001100'),
      ('Okello Mini Mart', '0701554433'),
    ];
    var loanNumber = 0;

    for (var s = 0; s < saleIndices.length; s++) {
      final at = anchor.add(Duration(days: saleDays[s], minutes: s * 7));
      final receipt =
          'RCP-${at.year}${at.month.toString().padLeft(2, '0')}'
          '${at.day.toString().padLeft(2, '0')}-'
          '${(s + 1).toString().padLeft(4, '0')}';
      var total = 0.0;
      var costOfGoods = 0.0;
      final lines = <({int productId, String name, double qty, double price})>[];

      for (var lineNo = 0; lineNo < saleIndices[s].length; lineNo++) {
        final i = saleIndices[s][lineNo];
        final item = products[i];
        final qty = lineNo == 0 ? 2.0 : 1.0;
        if (item.stock + 0.0001 < qty) {
          throw StateError('Seed sale lacks stock for ${item.name}');
        }
        // Track remaining stock on the in-memory copy for later lines/sales.
        products[i] = item.copyWithStock(item.stock - qty);
        total += qty * item.retail;
        costOfGoods += qty * item.cost;
        lines.add((
          productId: ids[i],
          name: item.name,
          qty: qty,
          price: item.retail,
        ));
      }

      final cashNow = channels[s] == 'loan' ? _money(total * 0.25) : total;
      final saleId = await database.insert('sales', {
        'receipt_no': receipt,
        'at': at.toIso8601String(),
        'operator': operator,
        'channel': channels[s],
        'total': total,
        'cash_received': cashNow,
        'change_due': 0,
      });

      for (final line in lines) {
        await database.insert('sale_items', {
          'sale_id': saleId,
          'product_id': line.productId,
          'name': line.name,
          'qty': line.qty,
          'unit_price': line.price,
          'total': line.qty * line.price,
        });
        final current = await database.query(
          'products',
          where: 'id = ?',
          whereArgs: [line.productId],
        );
        final oldQty = (current.single['stock_count'] as num).toDouble();
        final unitCost = (current.single['buying_cost'] as num).toDouble();
        await database.update(
          'products',
          {'stock_count': oldQty - line.qty},
          where: 'id = ?',
          whereArgs: [line.productId],
        );
        await database.insert('stock_moves', {
          'product_id': line.productId,
          'flow': 'out',
          'volume': line.qty,
          'unit_cost': unitCost,
          'operator': operator,
          'reason': 'sale $receipt',
          'at': at.toIso8601String(),
        });
      }

      await Ledger.postSale(
        receiptNo: receipt,
        channel: channels[s],
        total: total,
        costOfGoods: costOfGoods,
        operator: operator,
        cashNow: cashNow,
        at: at,
      );

      if (channels[s] == 'loan') {
        final customer = loanCustomers[loanNumber % loanCustomers.length];
        final balance = total - cashNow;
        await database.insert('loans', {
          'sale_id': saleId,
          'customer_name': customer.$1,
          'contact': customer.$2,
          'cash_paid': cashNow,
          'balance': balance,
          'pledged_date':
              anchor.add(Duration(days: 14 + loanNumber)).toIso8601String(),
          'status': 'open',
          'at': at.toIso8601String(),
        });
        loanNumber++;
      }
    }
  }

  static Future<void> _seedExpenses(
    Database database,
    String operator,
  ) async {
    const expenses = [
      ('Shop rent', 'premises', 1200000.0),
      ('UMEME electricity', 'utilities', 245000.0),
      ('Delivery van fuel', 'transport', 180000.0),
      ('Till rolls and bags', 'supplies', 95000.0),
      ('Casual shelf stacking', 'wages', 150000.0),
    ];
    for (var i = 0; i < expenses.length; i++) {
      final expense = expenses[i];
      final at = anchor.add(Duration(days: i, minutes: 40 + i));
      await database.insert('expenses', {
        'description': expense.$1,
        'category': expense.$2,
        'amount': expense.$3,
        'operator': operator,
        'at': at.toIso8601String(),
      });
      await Ledger.postExpense(
        amount: expense.$3,
        memo: expense.$1,
        operator: operator,
        at: at,
      );
    }
  }

  static Future<void> _seedShiftsAndAudit(
    Database database,
    int managerId,
    String operator,
  ) async {
    for (var i = 0; i < 3; i++) {
      final login = anchor.add(Duration(days: 5 + i));
      await database.insert('shifts', {
        'staff_id': managerId,
        'username': operator,
        'login_at': login.toIso8601String(),
        'logout_at': i == 2
            ? null
            : login.add(const Duration(hours: 9)).toIso8601String(),
      });
    }
    const events = [
      (
        'demo_seed',
        'Reset and loaded 259 supermarket grocery SKUs',
      ),
      ('opening_inventory', 'Opening inventory and equity posted'),
      ('sale', '6 multi-line sales across cash, mobile and loan'),
      ('expense', '5 operating expenses across categories'),
      ('books', 'Inventory check and trial balance reconciled'),
    ];
    for (var i = 0; i < events.length; i++) {
      await database.insert('audit_log', {
        'at': anchor.add(Duration(days: i, minutes: i)).toIso8601String(),
        'operator': operator,
        'action': events[i].$1,
        'details': events[i].$2,
      });
    }
  }

  static double _money(double value) => (value / 50).round() * 50.0;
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
    required this.active,
  });

  _SeedProduct copyWithStock(double stock) => _SeedProduct(
        name: name,
        category: category,
        unit: unit,
        cost: cost,
        limit: limit,
        retail: retail,
        stock: stock,
        threshold: threshold,
        expiry: expiry,
        barcode: barcode,
        sku: sku,
        supplier: supplier,
        active: active,
      );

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
        'tag': '$sku | $supplier',
        'active': active ? 1 : 0,
        'created_at': SupermarketDemoSeed.anchor.toIso8601String(),
      };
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

const _dryPacks = [
  _Pack('250 g', 'pc', 0.25),
  _Pack('500 g', 'pc', 0.5),
  _Pack('1 kg', 'kg', 1),
  _Pack('2 kg', 'kg', 1.9),
  _Pack('5 kg', 'bag', 4.5),
  _Pack('10 kg', 'bag', 8.5),
  _Pack('25 kg', 'bag', 20),
];

const _liquidPacks = [
  _Pack('250 ml', 'bottle', 0.25),
  _Pack('500 ml', 'bottle', 0.5),
  _Pack('1 L', 'L', 1),
  _Pack('1.5 L', 'L', 1.4),
  _Pack('2 L', 'L', 1.85),
  _Pack('5 L', 'jerrycan', 4.5),
  _Pack('20 L', 'jerrycan', 17),
];

const _piecePacks = [
  _Pack('single', 'pc', 1),
  _Pack('twin pack', 'pc', 1.85),
  _Pack('3-pack', 'pack', 2.6),
  _Pack('6-pack', 'pack', 4.8),
  _Pack('12-pack', 'pack', 9),
  _Pack('24-case', 'case', 17),
  _Pack('carton', 'carton', 32),
];

const _producePacks = [
  _Pack('500 g', 'pc', 0.5),
  _Pack('1 kg', 'kg', 1),
  _Pack('2 kg', 'kg', 1.9),
  _Pack('5 kg', 'bag', 4.5),
  _Pack('10 kg', 'bag', 8.5),
  _Pack('bunch', 'bunch', 1.2),
  _Pack('crate', 'crate', 12),
];

/// 37 families × 7 packs = 259 grocery SKUs.
const List<_Family> _families = [
  _Family('Fresh whole milk', 'Dairy', 'DAI', 3200, true, _liquidPacks),
  _Family('UHT long-life milk', 'Dairy', 'DAI', 3800, true, _liquidPacks),
  _Family('Natural yoghurt', 'Dairy', 'DAI', 4500, true, _liquidPacks),
  _Family('Salted butter', 'Dairy', 'DAI', 18000, true, _dryPacks),
  _Family('Cheddar cheese block', 'Dairy', 'DAI', 22000, true, _dryPacks),
  _Family('White sandwich bread', 'Bakery', 'BAK', 4500, true, _piecePacks),
  _Family('Brown wholemeal loaf', 'Bakery', 'BAK', 5200, true, _piecePacks),
  _Family('Dinner rolls', 'Bakery', 'BAK', 600, true, _piecePacks),
  _Family('Cola soft drink', 'Beverages', 'BEV', 1800, true, _liquidPacks),
  _Family('Bottled drinking water', 'Beverages', 'BEV', 800, false, _liquidPacks),
  _Family('Black tea leaves', 'Beverages', 'BEV', 12000, true, _dryPacks),
  _Family('Instant coffee', 'Beverages', 'BEV', 28000, true, _dryPacks),
  _Family('Orange squash', 'Beverages', 'BEV', 6500, true, _liquidPacks),
  _Family('Maize flour posho', 'Dry goods', 'DRY', 2800, true, _dryPacks),
  _Family('Wheat flour', 'Dry goods', 'DRY', 3200, true, _dryPacks),
  _Family('White sugar', 'Dry goods', 'DRY', 4200, true, _dryPacks),
  _Family('Basmati rice', 'Dry goods', 'DRY', 6500, true, _dryPacks),
  _Family('Dry beans', 'Dry goods', 'DRY', 4800, true, _dryPacks),
  _Family('Cooking oil sunflower', 'Dry goods', 'DRY', 8500, true, _liquidPacks),
  _Family('Matooke fingers', 'Produce', 'PRO', 1600, true, _producePacks),
  _Family('Irish potatoes', 'Produce', 'PRO', 1800, true, _producePacks),
  _Family('Ripe tomatoes', 'Produce', 'PRO', 3500, true, _producePacks),
  _Family('Yellow onions', 'Produce', 'PRO', 2800, true, _producePacks),
  _Family('Fresh cabbage', 'Produce', 'PRO', 1500, true, _producePacks),
  _Family('Beef mince', 'Meat & Fish', 'MEA', 14000, true, _dryPacks),
  _Family('Chicken portions', 'Meat & Fish', 'MEA', 12000, true, _dryPacks),
  _Family('Nile perch fillets', 'Meat & Fish', 'MEA', 16000, true, _dryPacks),
  _Family('Frozen chips', 'Frozen', 'FRO', 7500, true, _dryPacks),
  _Family('Vanilla ice cream', 'Frozen', 'FRO', 11000, true, _piecePacks),
  _Family('Laundry bar soap', 'Household', 'HOU', 2500, false, _piecePacks),
  _Family('Liquid detergent', 'Household', 'HOU', 8000, false, _liquidPacks),
  _Family('Toilet tissue', 'Household', 'HOU', 3500, false, _piecePacks),
  _Family('Toothpaste', 'Personal care', 'PER', 4500, false, _piecePacks),
  _Family('Bathing soap', 'Personal care', 'PER', 2200, false, _piecePacks),
  _Family('Tomato ketchup', 'Condiments', 'CON', 5500, true, _liquidPacks),
  _Family('Salt iodised', 'Condiments', 'CON', 1200, false, _dryPacks),
  _Family('Potato crisps', 'Snacks', 'SNK', 2500, true, _piecePacks),
];
