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
        version: 1,
        onCreate: _create,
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
