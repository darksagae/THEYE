import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
    final support = await getApplicationSupportDirectory();
    _db = await databaseFactoryFfi.openDatabase(
      p.join(support.path, 'pharma_pos.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: _create,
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
        buying_cost REAL NOT NULL,
        limit_price REAL NOT NULL,
        retail_price REAL NOT NULL,
        stock_count REAL NOT NULL DEFAULT 0,
        low_stock_threshold REAL NOT NULL DEFAULT 5,
        expiry_date TEXT,
        barcode TEXT,
        tag TEXT NOT NULL DEFAULT '',
        batch_no TEXT NOT NULL DEFAULT '',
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
}
