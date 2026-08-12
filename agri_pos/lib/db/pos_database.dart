import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../services/ledger.dart';

String hashPassword(String password) =>
    sha256.convert(utf8.encode('agri_pos::$password')).toString();

/// Single local database for the POS. In "online"/"both" modes a sync service
/// mirrors these tables to the client's own Neon Postgres database.
class PosDatabase {
  PosDatabase._();
  static final PosDatabase instance = PosDatabase._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await databaseFactoryFfi.openDatabase(
      await TheyeStorage.databaseFile('agri_pos.db'),
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return _db!;
  }

  /// Reference catalogue of agro & veterinary products, imported from the
  /// client's own CSV (their supplier's price list). It only speeds up adding a
  /// commodity to stock — it never carries prices, stock counts or expiry.
  static const String _commodityCatalogTable = '''
      CREATE TABLE commodity_catalog(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        active_ingredient TEXT NOT NULL DEFAULT '',
        type TEXT NOT NULL DEFAULT '',
        pack_size TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT '',
        UNIQUE(name, pack_size)
      )''';

  Future<void> _create(Database d, int v) async {
    await d.execute(_commodityCatalogTable);
    await d.execute('''
      CREATE TABLE staff(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        password_plain TEXT NOT NULL, -- manager can view staff credentials
        role TEXT NOT NULL CHECK(role IN ('staff','manager')),
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT '',
        unit TEXT NOT NULL DEFAULT '',
        buying_cost REAL NOT NULL,
        limit_price REAL NOT NULL,
        retail_price REAL NOT NULL,
        stock_count REAL NOT NULL DEFAULT 0,
        low_stock_threshold REAL NOT NULL DEFAULT 5,
        expiry_date TEXT,
        barcode TEXT,
        tag TEXT NOT NULL DEFAULT '',
        reorder_qty REAL NOT NULL DEFAULT 0,
        supplier TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    await _createLotTables(d);
    await d.execute('''
      CREATE TABLE stock_moves(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL REFERENCES products(id),
        flow TEXT NOT NULL CHECK(flow IN ('in','out')),
        volume REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        operator TEXT NOT NULL,
        reason TEXT NOT NULL,
        at TEXT NOT NULL,
        lot_id INTEGER REFERENCES inventory_lots(id)
      )''');
    await _createProductChanges(d);
    await d.execute('''
      CREATE TABLE sales(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receipt_no TEXT NOT NULL UNIQUE,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        channel TEXT NOT NULL CHECK(channel IN ('cash','card','mobile','loan','split')),
        total REAL NOT NULL,
        cash_received REAL NOT NULL DEFAULT 0,
        change_due REAL NOT NULL DEFAULT 0,
        pay_method TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE sale_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        qty REAL NOT NULL,
        unit_price REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL,
        override_kind TEXT NOT NULL DEFAULT 'none',
        override_reason TEXT NOT NULL DEFAULT '',
        override_manager TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE sale_item_lots(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_item_id INTEGER NOT NULL REFERENCES sale_items(id),
        lot_id INTEGER NOT NULL REFERENCES inventory_lots(id),
        qty REAL NOT NULL,
        unit_cost REAL NOT NULL
      )''');
    await _createSalePayments(d);
    await _createReturns(d);
    await _createDrawer(d);
    await _createPurchaseOrders(d);
    // Loans exist ONLY as part of a POS sale — this is not a lending business.
    await d.execute('''
      CREATE TABLE loans(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        customer_name TEXT NOT NULL,
        contact TEXT NOT NULL,
        cash_paid REAL NOT NULL,
        balance REAL NOT NULL,
        pledged_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','cleared')),
        at TEXT NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE loan_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        loan_id INTEGER NOT NULL REFERENCES loans(id),
        amount REAL NOT NULL,
        operator TEXT NOT NULL,
        at TEXT NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        description TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'general',
        amount REAL NOT NULL,
        operator TEXT NOT NULL,
        at TEXT NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE audit_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        action TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE shifts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        staff_id INTEGER NOT NULL REFERENCES staff(id),
        username TEXT NOT NULL,
        login_at TEXT NOT NULL,
        logout_at TEXT
      )''');
    await _createLedger(d);
    // First-run manager account; owner is told to change it in setup.
    await d.insert('staff', {
      'username': 'manager',
      'password_hash': hashPassword('manager'),
      'password_plain': 'manager',
      'role': 'manager',
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) {
      // The double-entry books that sit under the till (see [Ledger]).
      await _createLedger(d);
    }
    if (from < 3) {
      // The importable agro/vet reference catalogue.
      await d.execute(_commodityCatalogTable);
    }
    if (from < 4) {
      // Unit of measure on the item master, so a CSV import can carry it.
      // Existing rows get '' — the same as an item whose unit was never set.
      await d.execute(
        "ALTER TABLE products ADD COLUMN unit TEXT NOT NULL "
        "DEFAULT ''",
      );
    }
    if (from < 5) {
      // Immutable inventory/item-master history and a cost snapshot on every
      // sale line. Existing sale lines cannot be reconstructed safely, so they
      // retain zero; all new sales carry their actual weighted-average cost.
      await d.execute(
        'ALTER TABLE sale_items ADD COLUMN unit_cost REAL NOT NULL DEFAULT 0',
      );
      await _createProductChanges(d);
      await d.insert('accounts', {
        'code': Ledger.inventoryAdjustment,
        'name': 'Inventory Adjustments',
        'kind': 'expense',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    if (from < 6) {
      await _createInventoryBaselines(d);
    }
    if (from < 7) {
      await _upgradeToLots(d);
    }
    if (from < 8) {
      // Card / split tenders, returns, cash drawer, purchase orders.
      await d.execute('PRAGMA foreign_keys = OFF');
      await d.execute('''
        CREATE TABLE sales_v8(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receipt_no TEXT NOT NULL UNIQUE,
          at TEXT NOT NULL,
          operator TEXT NOT NULL,
          channel TEXT NOT NULL CHECK(channel IN ('cash','card','mobile','loan','split')),
          total REAL NOT NULL,
          cash_received REAL NOT NULL DEFAULT 0,
          change_due REAL NOT NULL DEFAULT 0,
          pay_method TEXT NOT NULL DEFAULT ''
        )''');
      await d.execute('''
        INSERT INTO sales_v8
          (id, receipt_no, at, operator, channel, total, cash_received, change_due, pay_method)
        SELECT id, receipt_no, at, operator, channel, total, cash_received, change_due, ''
        FROM sales''');
      await d.execute('DROP TABLE sales');
      await d.execute('ALTER TABLE sales_v8 RENAME TO sales');
      await d.execute('PRAGMA foreign_keys = ON');
      await d.insert(
        'accounts',
        {
          'code': Ledger.cardBank,
          'name': 'Card / Bank Settlement',
          'kind': 'asset',
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await _createSalePayments(d);
      await _createReturns(d);
      await _createDrawer(d);
      await _createPurchaseOrders(d);
      final cols = await d.rawQuery('PRAGMA table_info(products)');
      final names = cols.map((c) => c['name'] as String).toSet();
      if (!names.contains('reorder_qty')) {
        await d.execute(
          'ALTER TABLE products ADD COLUMN reorder_qty REAL NOT NULL DEFAULT 0',
        );
      }
      if (!names.contains('supplier')) {
        await d.execute(
          "ALTER TABLE products ADD COLUMN supplier TEXT NOT NULL DEFAULT ''",
        );
      }
    }
  }

  Future<void> _createPurchaseOrders(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS purchase_orders(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        po_no TEXT NOT NULL UNIQUE,
        supplier TEXT NOT NULL DEFAULT '',
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'draft'
          CHECK(status IN ('draft','sent','received')),
        total_cost REAL NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS purchase_order_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        po_id INTEGER NOT NULL REFERENCES purchase_orders(id),
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        qty REAL NOT NULL,
        unit_cost REAL NOT NULL,
        total REAL NOT NULL
      )''');
  }

  Future<void> _createDrawer(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS drawer_reconciliations(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        operator TEXT NOT NULL,
        at TEXT NOT NULL,
        opening_float REAL NOT NULL DEFAULT 0,
        cash_sales REAL NOT NULL DEFAULT 0,
        cash_refunds REAL NOT NULL DEFAULT 0,
        expected REAL NOT NULL,
        counted REAL NOT NULL,
        variance REAL NOT NULL,
        note TEXT NOT NULL DEFAULT ''
      )''');
  }

  Future<void> _createSalePayments(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS sale_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        channel TEXT NOT NULL,
        method TEXT NOT NULL DEFAULT '',
        amount REAL NOT NULL
      )''');
  }

  Future<void> _createReturns(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS returns(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        receipt_no TEXT NOT NULL,
        credit_no TEXT NOT NULL UNIQUE,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        channel TEXT NOT NULL,
        refund_total REAL NOT NULL,
        reason TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS return_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        return_id INTEGER NOT NULL REFERENCES returns(id),
        sale_item_id INTEGER NOT NULL REFERENCES sale_items(id),
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        qty REAL NOT NULL,
        unit_price REAL NOT NULL,
        total REAL NOT NULL
      )''');
  }

  Future<void> _createLotTables(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS inventory_lots(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL REFERENCES products(id),
        lot_code TEXT NOT NULL,
        qty_remaining REAL NOT NULL DEFAULT 0,
        unit_cost REAL NOT NULL,
        received_at TEXT NOT NULL,
        expiry_date TEXT
      )''');
    await d.execute(
      'CREATE INDEX IF NOT EXISTS idx_inventory_lots_product '
      'ON inventory_lots(product_id, expiry_date, received_at)',
    );
  }

  Future<void> _upgradeToLots(Database d) async {
    await _createLotTables(d);
    await d.execute('''
      CREATE TABLE IF NOT EXISTS sale_item_lots(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_item_id INTEGER NOT NULL REFERENCES sale_items(id),
        lot_id INTEGER NOT NULL REFERENCES inventory_lots(id),
        qty REAL NOT NULL,
        unit_cost REAL NOT NULL
      )''');
    final saleCols = await d.rawQuery('PRAGMA table_info(sale_items)');
    final saleNames = saleCols.map((c) => c['name'] as String).toSet();
    if (!saleNames.contains('override_kind')) {
      await d.execute(
        "ALTER TABLE sale_items ADD COLUMN override_kind TEXT NOT NULL "
        "DEFAULT 'none'",
      );
      await d.execute(
        "ALTER TABLE sale_items ADD COLUMN override_reason TEXT NOT NULL "
        "DEFAULT ''",
      );
      await d.execute(
        "ALTER TABLE sale_items ADD COLUMN override_manager TEXT NOT NULL "
        "DEFAULT ''",
      );
    }
    final moveCols = await d.rawQuery('PRAGMA table_info(stock_moves)');
    final moveNames = moveCols.map((c) => c['name'] as String).toSet();
    if (!moveNames.contains('lot_id')) {
      await d.execute(
        'ALTER TABLE stock_moves ADD COLUMN lot_id INTEGER '
        'REFERENCES inventory_lots(id)',
      );
    }
    // One opening lot per product that still has quantity and no lots yet.
    final products = await d.query('products');
    for (final row in products) {
      final id = row['id'] as int;
      final existing = await d.rawQuery(
        'SELECT COUNT(*) c FROM inventory_lots WHERE product_id = ?',
        [id],
      );
      if (((existing.first['c'] as num?) ?? 0).toInt() > 0) continue;
      final qty = (row['stock_count'] as num).toDouble();
      if (qty <= 0) continue;
      await d.insert('inventory_lots', {
        'product_id': id,
        'lot_code': 'LEGACY-$id',
        'qty_remaining': qty,
        'unit_cost': (row['buying_cost'] as num).toDouble(),
        'received_at':
            (row['created_at'] as String?) ?? DateTime.now().toIso8601String(),
        'expiry_date': row['expiry_date'],
      });
    }
  }

  Future<void> _createProductChanges(Database d) async {
    await d.execute('''
      CREATE TABLE product_changes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL REFERENCES products(id),
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        action TEXT NOT NULL,
        field TEXT NOT NULL,
        old_value TEXT NOT NULL DEFAULT '',
        new_value TEXT NOT NULL DEFAULT '',
        quantity REAL,
        unit_cost REAL,
        journal_entry_id INTEGER REFERENCES journal_entries(id),
        status TEXT NOT NULL DEFAULT 'recorded',
        note TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute(
      'CREATE INDEX idx_product_changes_product ON product_changes(product_id, at)',
    );
  }

  /// The accounting tables + seeded chart of accounts. Shared by fresh installs
  /// and the v2 upgrade so both land on identical books.
  Future<void> _createLedger(Database d) async {
    await d.execute('''
      CREATE TABLE accounts(
        code TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('asset','liability','equity','income','expense'))
      )''');
    await d.execute('''
      CREATE TABLE journal_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        type TEXT NOT NULL,
        ref TEXT NOT NULL DEFAULT '',
        memo TEXT NOT NULL DEFAULT '',
        operator TEXT NOT NULL DEFAULT ''
      )''');
    await d.execute('''
      CREATE TABLE journal_lines(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL REFERENCES journal_entries(id),
        account_code TEXT NOT NULL REFERENCES accounts(code),
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0
      )''');
    await d.execute(
      'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)',
    );
    await d.execute(
      'CREATE INDEX idx_journal_lines_account ON journal_lines(account_code)',
    );
    await _createInventoryBaselines(d);
    for (final a in Ledger.chartOfAccounts) {
      await d.insert('accounts', {'code': a[0], 'name': a[1], 'kind': a[2]});
    }
  }

  Future<void> _createInventoryBaselines(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS inventory_baselines(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        value_delta REAL NOT NULL,
        journal_entry_id INTEGER REFERENCES journal_entries(id),
        operator TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT ''
      )''');
  }

  Future<void> audit(
    String operator,
    String action, [
    String details = '',
  ]) async {
    final d = await db;
    await d.insert('audit_log', {
      'at': DateTime.now().toIso8601String(),
      'operator': operator,
      'action': action,
      'details': details,
    });
  }

  /// Next receipt number like RCP-20260719-0007 (per-day counter).
  Future<String> nextReceiptNo() async {
    final d = await db;
    final today = DateTime.now();
    final stamp =
        '${today.year}${today.month.toString().padLeft(2, '0')}${today.day.toString().padLeft(2, '0')}';
    final row = await d.rawQuery(
      "SELECT COUNT(*) c FROM sales WHERE receipt_no LIKE 'RCP-$stamp-%'",
    );
    final n = (row.first['c'] as int) + 1;
    return 'RCP-$stamp-${n.toString().padLeft(4, '0')}';
  }

  /// Next credit-note number like CRN-20260719-0002 (per-day counter).
  Future<String> nextCreditNo() async {
    final d = await db;
    final today = DateTime.now();
    final stamp =
        '${today.year}${today.month.toString().padLeft(2, '0')}${today.day.toString().padLeft(2, '0')}';
    final row = await d.rawQuery(
      "SELECT COUNT(*) c FROM returns WHERE credit_no LIKE 'CRN-$stamp-%'",
    );
    final n = (row.first['c'] as int) + 1;
    return 'CRN-$stamp-${n.toString().padLeft(4, '0')}';
  }

  /// Next purchase-order number like PO-20260719-0003 (per-day counter).
  Future<String> nextPoNo() async {
    final d = await db;
    final today = DateTime.now();
    final stamp =
        '${today.year}${today.month.toString().padLeft(2, '0')}${today.day.toString().padLeft(2, '0')}';
    final row = await d.rawQuery(
      "SELECT COUNT(*) c FROM purchase_orders WHERE po_no LIKE 'PO-$stamp-%'",
    );
    final n = (row.first['c'] as int) + 1;
    return 'PO-$stamp-${n.toString().padLeft(4, '0')}';
  }
}
