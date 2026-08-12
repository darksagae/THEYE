import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../services/ledger.dart';

String hashPassword(String password) =>
    sha256.convert(utf8.encode('supermarket_pos::$password')).toString();

/// Single local database for the POS. In "online"/"both" modes a sync service
/// mirrors these tables to the client's own Neon Postgres database.
class PosDatabase {
  PosDatabase._();
  static final PosDatabase instance = PosDatabase._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await databaseFactoryFfi.openDatabase(
      await TheyeStorage.databaseFile('supermarket_pos.db'),
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return _db!;
  }

  Future<void> _create(Database d, int v) async {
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
        reorder_qty REAL NOT NULL DEFAULT 0,
        supplier TEXT NOT NULL DEFAULT '',
        expiry_date TEXT,
        barcode TEXT,
        tag TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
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
        total REAL NOT NULL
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
    await _createLedger(d);
    await _createReturns(d);
    await _createSalePayments(d);
    await _createDrawer(d);
    await _createPurchaseOrders(d);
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
      // Unit of measure on the item master, so a CSV import can carry it.
      // Existing rows get '' — the same as an item whose unit was never set.
      await d.execute("ALTER TABLE products ADD COLUMN unit TEXT NOT NULL "
          "DEFAULT ''");
    }
    if (from < 4) {
      // Card + split tenders, returns, cash drawer, purchase orders, supplier.
      await d.execute('PRAGMA foreign_keys = OFF');
      await d.execute('''
        CREATE TABLE sales_v4(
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
        INSERT INTO sales_v4
          (id, receipt_no, at, operator, channel, total, cash_received, change_due, pay_method)
        SELECT id, receipt_no, at, operator, channel, total, cash_received, change_due, ''
        FROM sales''');
      await d.execute('DROP TABLE sales');
      await d.execute('ALTER TABLE sales_v4 RENAME TO sales');
      await d.execute('PRAGMA foreign_keys = ON');

      await d.execute(
          "ALTER TABLE products ADD COLUMN reorder_qty REAL NOT NULL DEFAULT 0");
      await d.execute(
          "ALTER TABLE products ADD COLUMN supplier TEXT NOT NULL DEFAULT ''");

      await d.insert(
          'accounts',
          {
            'code': Ledger.cardBank,
            'name': 'Card / Bank Settlement',
            'kind': 'asset'
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);

      await _createReturns(d);
      await _createSalePayments(d);
      await _createDrawer(d);
      await _createPurchaseOrders(d);
    }
  }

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
        'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)');
    await d.execute(
        'CREATE INDEX idx_journal_lines_account ON journal_lines(account_code)');
    for (final a in Ledger.chartOfAccounts) {
      await d.insert('accounts', {'code': a[0], 'name': a[1], 'kind': a[2]});
    }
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
