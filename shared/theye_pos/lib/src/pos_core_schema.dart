import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'features.dart';
import 'ledger.dart';

/// The tables every THEYE point-of-sale product has, regardless of what it
/// sells: who is logged in, who did what, and the books.
///
/// In the five products that shipped before this package, these eight tables
/// were written out longhand in each product's own `pos_database.dart`. They
/// were identical, so keeping them identical was left to whoever remembered.
/// Here they are defined once, and a product's own `_create` calls
/// [PosCoreSchema.create] and then adds only its domain tables.
class PosCoreSchema {
  PosCoreSchema._();

  /// Salted per product, so the same password on two THEYE systems does not
  /// produce the same hash.
  static String hashPassword(String productSalt, String password) =>
      sha256.convert(utf8.encode('$productSalt::$password')).toString();

  /// Creates the shared tables, seeds the chart of accounts, and installs the
  /// first manager account.
  ///
  /// [productSalt] must be the product's own name — it salts the password hash
  /// and must never change afterwards, or every existing login breaks.
  static Future<void> create(
    Database d, {
    required String productSalt,
    String firstManagerUsername = 'manager',
    String firstManagerPassword = 'manager',
  }) async {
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
      )
    ''');

    await d.execute('''
      CREATE TABLE shifts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        staff_id INTEGER NOT NULL REFERENCES staff(id),
        username TEXT NOT NULL,
        login_at TEXT NOT NULL,
        logout_at TEXT
      )
    ''');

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
      )
    ''');

    await d.execute('''
      CREATE TABLE expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        description TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'general',
        amount REAL NOT NULL,
        operator TEXT NOT NULL,
        at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE audit_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        operator TEXT NOT NULL,
        action TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE accounts(
        code TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('asset','liability','equity','income','expense'))
      )
    ''');

    await d.execute('''
      CREATE TABLE journal_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        type TEXT NOT NULL,
        ref TEXT NOT NULL DEFAULT '',
        memo TEXT NOT NULL DEFAULT '',
        operator TEXT NOT NULL DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE journal_lines(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL REFERENCES journal_entries(id),
        account_code TEXT NOT NULL REFERENCES accounts(code),
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0
      )
    ''');

    for (final account in Ledger.chartOfAccounts) {
      await d.insert('accounts', {
        'code': account[0],
        'name': account[1],
        'kind': account[2],
      });
    }

    // Somebody has to be able to log in on a fresh install. The setup wizard
    // tells the operator to change this immediately, and the manager screen
    // shows staff credentials in the clear so they can.
    await d.insert('staff', {
      'username': firstManagerUsername,
      'password_hash': hashPassword(productSalt, firstManagerPassword),
      'password_plain': firstManagerPassword,
      'role': 'manager',
      'commission_rate': 0,
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });

    // The feature switches the control app sets. Created here so every
    // product has it whether or not it has ever synced.
    await Features.createTable(d);
  }

  /// Appends to the audit trail. Every product should call this for anything a
  /// manager might later need to explain.
  static Future<void> audit(
    DatabaseExecutor d, {
    required String operator,
    required String action,
    String details = '',
  }) async {
    await d.insert('audit_log', {
      'at': DateTime.now().toIso8601String(),
      'operator': operator,
      'action': action,
      'details': details,
    });
  }
}
