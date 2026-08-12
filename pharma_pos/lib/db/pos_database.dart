import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../services/ledger.dart';

String hashPassword(String password) =>
    sha256.convert(utf8.encode('pharma_pos::$password')).toString();

/// Single local database for the POS. In "online"/"both" modes a sync service
/// mirrors these tables to the client's own Neon Postgres database.
class PosDatabase {
  PosDatabase._();
  static final PosDatabase instance = PosDatabase._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await databaseFactoryFfi.openDatabase(
      await TheyeStorage.databaseFile('pharma_pos.db'),
      options: OpenDatabaseOptions(
        version: 12,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return _db!;
  }

  /// Close and forget the cached connection so tests can point
  /// [TheyeStorage] at a fresh root without sharing the previous file.
  Future<void> closeForTesting() async {
    await _db?.close();
    _db = null;
  }

  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) {
      // Sales ledger: which staff may sell this medicine. Empty = everybody.
      await d.execute(
          "ALTER TABLE products ADD COLUMN sales_ledger TEXT NOT NULL DEFAULT ''");
      await d.execute(
          "ALTER TABLE sale_items ADD COLUMN batch_no TEXT NOT NULL DEFAULT ''");
      await d.execute('ALTER TABLE sale_items ADD COLUMN expiry_date TEXT');
      await d.execute(_drugCatalogTable);
    }
    if (from < 3) {
      // The double-entry books that sit under the till (see [Ledger]).
      await _createLedger(d);
    }
    if (from < 4) {
      // Card takings and the tender method (QR / contactless / chip). SQLite
      // cannot widen a CHECK constraint in place, so the sales table is rebuilt
      // to add 'card' to the allowed channels; the new pay_method column then
      // records how a card/mobile payment was actually taken.
      await d.execute('PRAGMA foreign_keys = OFF');
      await d.execute('''
        CREATE TABLE sales_v4(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receipt_no TEXT NOT NULL UNIQUE,
          at TEXT NOT NULL,
          operator TEXT NOT NULL,
          channel TEXT NOT NULL CHECK(channel IN ('cash','card','mobile','loan')),
          total REAL NOT NULL,
          cash_received REAL NOT NULL DEFAULT 0,
          change_due REAL NOT NULL DEFAULT 0,
          pay_method TEXT NOT NULL DEFAULT ''
        )''');
      await d.execute('''
        INSERT INTO sales_v4
          (id, receipt_no, at, operator, channel, total, cash_received, change_due, pay_method)
        SELECT id, receipt_no, at, operator, channel, total, cash_received, change_due, ''
        FROM sales''');
      await d.execute('DROP TABLE sales');
      await d.execute('ALTER TABLE sales_v4 RENAME TO sales');
      await d.execute('PRAGMA foreign_keys = ON');
      // Books opened before v4 have no Card / Bank account — add it so card
      // takings have a home. INSERT OR IGNORE keeps this safe if it exists.
      await d.insert(
          'accounts',
          {'code': Ledger.cardBank, 'name': 'Card / Bank Settlement', 'kind': 'asset'},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    if (from < 5) {
      // A checkout discount, held in currency on the sale. The line items keep
      // their full price; this is the amount knocked off the subtotal.
      await d.execute(
          'ALTER TABLE sales ADD COLUMN discount REAL NOT NULL DEFAULT 0');
    }
    if (from < 6) {
      // Returns / refunds against a past sale.
      await _createReturns(d);
    }
    if (from < 7) {
      // Split payments: a sale settled with more than one tender. 'split' joins
      // the allowed channels (another CHECK widening, so the table is rebuilt),
      // and each tender lands in sale_payments.
      await d.execute('PRAGMA foreign_keys = OFF');
      await d.execute('''
        CREATE TABLE sales_v7(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receipt_no TEXT NOT NULL UNIQUE,
          at TEXT NOT NULL,
          operator TEXT NOT NULL,
          channel TEXT NOT NULL CHECK(channel IN ('cash','card','mobile','loan','split')),
          total REAL NOT NULL,
          cash_received REAL NOT NULL DEFAULT 0,
          change_due REAL NOT NULL DEFAULT 0,
          pay_method TEXT NOT NULL DEFAULT '',
          discount REAL NOT NULL DEFAULT 0
        )''');
      await d.execute('''
        INSERT INTO sales_v7
        SELECT id, receipt_no, at, operator, channel, total, cash_received,
               change_due, pay_method, discount FROM sales''');
      await d.execute('DROP TABLE sales');
      await d.execute('ALTER TABLE sales_v7 RENAME TO sales');
      await d.execute('PRAGMA foreign_keys = ON');
      await _createSalePayments(d);
    }
    if (from < 8) {
      // Commission: a per-staff rate, and the commission each sale earned its
      // operator (frozen at sale time so a later rate change is not retroactive).
      await d.execute(
          'ALTER TABLE staff ADD COLUMN commission_rate REAL NOT NULL DEFAULT 0');
      await d.execute(
          'ALTER TABLE sales ADD COLUMN commission REAL NOT NULL DEFAULT 0');
      // Cash-drawer reconciliations (count the till against expected cash).
      await _createDrawer(d);
    }
    if (from < 9) {
      // Reorder workflow: a per-product order quantity + supplier, and the
      // purchase orders raised from low stock.
      await d.execute(
          'ALTER TABLE products ADD COLUMN reorder_qty REAL NOT NULL DEFAULT 0');
      await d.execute(
          "ALTER TABLE products ADD COLUMN supplier TEXT NOT NULL DEFAULT ''");
      await _createPurchaseOrders(d);
    }
    if (from < 10) {
      // Inventory change history + opening-balance baselines (books/export).
      await _createProductChanges(d);
      await _createInventoryBaselines(d);
      await d.insert(
        'accounts',
        {
          'code': Ledger.inventoryAdjustment,
          'name': 'Inventory Adjustments',
          'kind': 'expense',
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    if (from < 11) {
      // Structured medicine details + pack pricing (retail/wholesale).
      await d.execute(
          "ALTER TABLE products ADD COLUMN generic_name TEXT NOT NULL DEFAULT ''");
      await d.execute(
          "ALTER TABLE products ADD COLUMN strength TEXT NOT NULL DEFAULT ''");
      await d.execute(
          "ALTER TABLE products ADD COLUMN form TEXT NOT NULL DEFAULT ''");
      await d.execute(
          "ALTER TABLE products ADD COLUMN usage_text TEXT NOT NULL DEFAULT ''");
      await d.execute(
          "ALTER TABLE products ADD COLUMN description TEXT NOT NULL DEFAULT ''");
      await d.execute(
          'ALTER TABLE products ADD COLUMN qty_per_pack REAL NOT NULL DEFAULT 1');
      await d.execute(
          'ALTER TABLE products ADD COLUMN pack_cost REAL NOT NULL DEFAULT 0');
      await d.execute(
          'ALTER TABLE products ADD COLUMN pack_sale_price REAL NOT NULL DEFAULT 0');
      // Backfill pack prices from existing unit prices (qty_per_pack = 1).
      await d.execute('''
        UPDATE products SET
          pack_cost = buying_cost,
          pack_sale_price = retail_price
        WHERE pack_cost = 0 AND pack_sale_price = 0
      ''');
    }
    if (from < 12) {
      // Units actually removed from shelf (packs × qty_per_pack, or plain units).
      // Needed so returns / COGS stay aligned with inventory valuation.
      await d.execute(
          'ALTER TABLE sale_items ADD COLUMN stock_units REAL NOT NULL DEFAULT 0');
      await d.execute(
          'UPDATE sale_items SET stock_units = qty WHERE stock_units = 0');
    }
  }

  /// Purchase orders raised from low stock, and their line items. Receiving a
  /// PO restocks the goods and funds the Inventory account (see [Ledger]).
  Future<void> _createPurchaseOrders(Database d) async {
    await d.execute('''
      CREATE TABLE purchase_orders(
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
      CREATE TABLE purchase_order_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        po_id INTEGER NOT NULL REFERENCES purchase_orders(id),
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        qty REAL NOT NULL,
        unit_cost REAL NOT NULL,
        total REAL NOT NULL
      )''');
  }

  /// End-of-till cash counts: expected cash vs what was physically counted.
  Future<void> _createDrawer(Database d) async {
    await d.execute('''
      CREATE TABLE drawer_reconciliations(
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

  /// One tender leg of a split-payment sale (part cash, part card, part mobile).
  Future<void> _createSalePayments(Database d) async {
    await d.execute('''
      CREATE TABLE sale_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        channel TEXT NOT NULL,
        method TEXT NOT NULL DEFAULT '',
        amount REAL NOT NULL
      )''');
  }

  /// Returns and their line items. A return credits goods back to inventory and
  /// reverses the books; [return_items] pins each refund to the exact sale line
  /// so a pack can never be returned more times than it was sold.
  Future<void> _createReturns(Database d) async {
    await d.execute('''
      CREATE TABLE returns(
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
      CREATE TABLE return_items(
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

  /// The accounting tables + seeded chart of accounts. Shared by fresh installs
  /// and the v3 upgrade so both land on identical books.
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
        'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)');
    await d.execute(
        'CREATE INDEX idx_journal_lines_account ON journal_lines(account_code)');
    await _createInventoryBaselines(d);
    for (final a in Ledger.chartOfAccounts) {
      await d.insert('accounts', {'code': a[0], 'name': a[1], 'kind': a[2]});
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

  /// Drug catalogue imported from the client's own CSV (NDA register or their
  /// supplier list) — it only speeds up typing a medicine name, it never
  /// carries prices, batches or expiry.
  static const String _drugCatalogTable = '''
      CREATE TABLE drug_catalog(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        generic_name TEXT NOT NULL DEFAULT '',
        form TEXT NOT NULL DEFAULT '',
        strength TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT '',
        UNIQUE(name, strength, form)
      )''';

  Future<void> _create(Database d, int v) async {
    await d.execute('''
      CREATE TABLE staff(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        password_plain TEXT NOT NULL, -- manager can view staff credentials
        role TEXT NOT NULL CHECK(role IN ('staff','manager')),
        commission_rate REAL NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT '',
        buying_cost REAL NOT NULL,
        limit_price REAL NOT NULL,
        retail_price REAL NOT NULL,
        stock_count REAL NOT NULL DEFAULT 0,
        low_stock_threshold REAL NOT NULL DEFAULT 5,
        expiry_date TEXT,
        barcode TEXT,
        tag TEXT NOT NULL DEFAULT '',
        batch_no TEXT NOT NULL DEFAULT '',
        sales_ledger TEXT NOT NULL DEFAULT '',
        reorder_qty REAL NOT NULL DEFAULT 0,
        supplier TEXT NOT NULL DEFAULT '',
        generic_name TEXT NOT NULL DEFAULT '',
        strength TEXT NOT NULL DEFAULT '',
        form TEXT NOT NULL DEFAULT '',
        usage_text TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL DEFAULT '',
        qty_per_pack REAL NOT NULL DEFAULT 1,
        pack_cost REAL NOT NULL DEFAULT 0,
        pack_sale_price REAL NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    await d.execute(_drugCatalogTable);
    await d.execute('''
      CREATE TABLE stock_moves(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL REFERENCES products(id),
        flow TEXT NOT NULL CHECK(flow IN ('in','out')),
        volume REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        operator TEXT NOT NULL,
        reason TEXT NOT NULL,
        at TEXT NOT NULL
      )''');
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
        pay_method TEXT NOT NULL DEFAULT '',
        discount REAL NOT NULL DEFAULT 0,
        commission REAL NOT NULL DEFAULT 0
      )''');
    await d.execute('''
      CREATE TABLE sale_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL REFERENCES sales(id),
        product_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        qty REAL NOT NULL,
        unit_price REAL NOT NULL,
        total REAL NOT NULL,
        batch_no TEXT NOT NULL DEFAULT '',
        expiry_date TEXT,
        stock_units REAL NOT NULL DEFAULT 0
      )''');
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
    await _createReturns(d);
    await _createSalePayments(d);
    await _createDrawer(d);
    await _createPurchaseOrders(d);
    await _createLedger(d);
    await _createProductChanges(d);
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

  Future<void> audit(String operator, String action, [String details = '']) async {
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
        "SELECT COUNT(*) c FROM sales WHERE receipt_no LIKE 'RCP-$stamp-%'");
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
        "SELECT COUNT(*) c FROM returns WHERE credit_no LIKE 'CRN-$stamp-%'");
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
        "SELECT COUNT(*) c FROM purchase_orders WHERE po_no LIKE 'PO-$stamp-%'");
    final n = (row.first['c'] as int) + 1;
    return 'PO-$stamp-${n.toString().padLeft(4, '0')}';
  }
}
