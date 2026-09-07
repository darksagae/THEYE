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
        version: 6,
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
        image_path TEXT,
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
    await _createProductChanges(d);
    await d.execute('''
      CREATE TABLE sales(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receipt_no TEXT NOT NULL UNIQUE,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        channel TEXT NOT NULL CHECK(channel IN ('cash','mobile','loan')),
        total REAL NOT NULL,
        cash_received REAL NOT NULL DEFAULT 0,
        change_due REAL NOT NULL DEFAULT 0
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
      // An optional picture of the product. Nullable and never required: a
      // shelf of items with no pictures must keep working exactly as it does
      // now, and a product without one shows its initials rather than a
      // bundled placeholder.
      await d.execute('ALTER TABLE products ADD COLUMN image_path TEXT');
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
    for (final a in Ledger.chartOfAccounts) {
      await d.insert('accounts', {'code': a[0], 'name': a[1], 'kind': a[2]});
    }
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
  /// Puts a picture on a product, or takes it off with null.
  ///
  /// The path is stored, never the bytes: PhotoStore has already copied the
  /// file into this product's own folder, so the row points at somewhere that
  /// survives the original being tidied out of Downloads.
  Future<void> setProductImage(int productId, String? path) async =>
      (await db).update(
        'products',
        {'image_path': path},
        where: 'id = ?',
        whereArgs: [productId],
      );
}
