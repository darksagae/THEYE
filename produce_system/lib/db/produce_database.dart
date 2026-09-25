import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

String hashPassword(String password) =>
    sha256.convert(utf8.encode('produce_system::$password')).toString();

/// Local database for the produce business: trucks and their weighed bags.
class ProduceDatabase {
  ProduceDatabase._();
  static final ProduceDatabase instance = ProduceDatabase._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    // A guest session lands on a throwaway file in temp instead, so somebody
    // working at a yard office that is not theirs never opens the owner's
    // truck registers.
    final support = await getApplicationSupportDirectory();
    final path = GuestSession.isActive
        ? GuestSession.scratchDatabaseFile('ProduceSystem')
        : p.join(support.path, 'produce_system.db');
    _db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: _create,
        onUpgrade: (d, from, to) async {
          if (from < 2) await _createPoe(d);
          if (from < 3) await _createLedgers(d);
          if (from < 4) await _addAccessAndLoanSides(d);
        },
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return _db!;
  }

  Future<void> _create(Database d, int v) async {
    await d.execute('''
      CREATE TABLE accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        password_plain TEXT NOT NULL,
        role TEXT NOT NULL CHECK(role IN ('staff','manager')),
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    // One truck = one weighing session for one seller & buyer.
    await d.execute('''
      CREATE TABLE trucks(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL CHECK(kind IN ('offloading','onloading')),
        truck_plate TEXT NOT NULL,
        seller TEXT NOT NULL,
        buyer TEXT NOT NULL,
        commodity TEXT NOT NULL DEFAULT '',
        buying_price_per_kg REAL NOT NULL DEFAULT 0,
        operator TEXT NOT NULL,
        started_at TEXT NOT NULL,
        registered_at TEXT,
        status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','registered'))
      )''');
    // Each weighed bag, in reading order. The UI groups them into blocks of
    // 5 lines with a balance under each block — exactly like the paper books.
    await d.execute('''
      CREATE TABLE bag_weights(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        truck_id INTEGER NOT NULL REFERENCES trucks(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        kg REAL NOT NULL
      )''');
    await _createPoe(d);
    await _createLedgers(d);
    await _addAccessAndLoanSides(d);
    await d.execute('''
      CREATE TABLE audit_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        action TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT ''
      )''');
    await d.insert('accounts', {
      'username': 'manager',
      'password_hash': hashPassword('manager'),
      'password_plain': 'manager',
      'role': 'manager',
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Point of Entry: one sheet per seller's delivery, laid out the way the
  /// yard already keeps it in Excel — bag weights in columns of five, then
  /// Total, Price, Bags, Labor, Total cash and Net.
  ///
  /// A cell is a row keyed by its position on the sheet. Clearing a cell sets
  /// it to 0 rather than deleting it, exactly as the spreadsheet shows an
  /// empty column as 0 — and because a delete never reaches the cloud copy,
  /// which would otherwise keep a bag the yard had taken off.
  Future<void> _createPoe(Database d) async {
    await d.execute('''
      CREATE TABLE poe_sheets(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        price_per_kg REAL NOT NULL DEFAULT 0,
        labor_per_bag REAL NOT NULL DEFAULT 0,
        operator TEXT NOT NULL,
        started_at TEXT NOT NULL,
        registered_at TEXT,
        status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open','registered'))
      )''');
    await d.execute('''
      CREATE TABLE poe_bags(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sheet_id INTEGER NOT NULL REFERENCES poe_sheets(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        kg REAL NOT NULL DEFAULT 0,
        UNIQUE(sheet_id, position)
      )''');
  }

  /// Where a saved POE sheet was filed, the loans traders are advanced, and
  /// the day's expenses.
  ///
  /// `filed_as` is null while a sheet is still being recorded, then
  /// offloading, onloading or pending. `trader` names the loan the delivery
  /// was set against and `loan_settled` how much of it the goods paid off.
  ///
  /// `expenses` is the same shape as theye_pos's core table, so the portal's
  /// month-to-date expense figure reads it without being told this product
  /// exists. Both new tables are only ever inserted into: a loan is settled
  /// by a new entry, never by editing the one that gave it.
  Future<void> _createLedgers(Database d) async {
    await d.execute('ALTER TABLE poe_sheets ADD COLUMN filed_as TEXT');
    await d.execute('ALTER TABLE poe_sheets ADD COLUMN trader TEXT');
    await d.execute(
        'ALTER TABLE poe_sheets ADD COLUMN loan_settled REAL NOT NULL DEFAULT 0');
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
      CREATE TABLE loan_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('given','settled','repaid')),
        amount REAL NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        poe_sheet_id INTEGER REFERENCES poe_sheets(id),
        operator TEXT NOT NULL,
        at TEXT NOT NULL
      )''');
  }

  /// Which tabs a staff account may open beyond POE, and which way a loan
  /// runs.
  ///
  /// `accounts.tabs` is a comma list the manager grants from Settings; empty
  /// means POE only. A manager's is ignored — they open everything.
  ///
  /// `direction` is `lent` for money the yard advanced (they owe us, and
  /// their goods coming in settle it) or `borrowed` for money the yard took
  /// (we owe, and goods sold to them out of the store pay it down). Every
  /// loan before this was one the yard gave, which is what the default says.
  Future<void> _addAccessAndLoanSides(Database d) async {
    await d.execute(
        "ALTER TABLE accounts ADD COLUMN tabs TEXT NOT NULL DEFAULT ''");
    await d.execute("ALTER TABLE loan_entries ADD COLUMN direction TEXT "
        "NOT NULL DEFAULT 'lent' CHECK(direction IN ('lent','borrowed'))");
    await d.execute('ALTER TABLE poe_sheets ADD COLUMN loan_direction TEXT');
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
}
