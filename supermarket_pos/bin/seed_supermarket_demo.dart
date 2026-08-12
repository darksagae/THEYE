import 'dart:io';

import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/services/demo_seed.dart';
import 'package:supermarket_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Destructive local seed for supermarket_pos.
///
/// Writes to the real Theye data folder:
///   Linux/macOS: ~/Theye/data/supermarket_pos.db
///   Windows:     C:\Users\Public\Theye\data\supermarket_pos.db
///
/// Prefer `flutter test test/demo_seed_test.dart` for a temp-DB run that does
/// not touch the live shop database.
Future<void> main(List<String> arguments) async {
  if (!arguments.contains('--confirm-supermarket-reset')) {
    stderr.writeln(
      'Refusing destructive reset. Re-run with --confirm-supermarket-reset '
      'after confirming this is the local Supermarket POS test database.\n'
      'Default path: ${TheyeStorage.defaultRootPath()}/data/supermarket_pos.db',
    );
    exitCode = 64;
    return;
  }

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final path = await TheyeStorage.databaseFile('supermarket_pos.db');
  final database = await PosDatabase.instance.db;
  final attached = await database.rawQuery('PRAGMA database_list');
  final actual = attached.singleWhere((row) => row['name'] == 'main')['file'];
  if (actual != path) {
    throw StateError(
      'Configured Supermarket POS path mismatch; refusing reset. '
      'configured=$path open=$actual',
    );
  }

  final summary = await SupermarketDemoSeed.resetAndSeed(database);
  final check = await Ledger.inventoryCheck();
  final counts = <String, int>{};
  for (final table in [
    'products',
    'stock_moves',
    'sales',
    'sale_items',
    'loans',
    'expenses',
    'shifts',
    'audit_log',
    'journal_entries',
    'journal_lines',
  ]) {
    final rows = await database.rawQuery('SELECT COUNT(*) count FROM $table');
    counts[table] = (rows.single['count'] as num).toInt();
  }

  stdout.writeln('database=$path');
  stdout.writeln('products=${summary.products}');
  stdout.writeln(
    'opening_inventory=${summary.openingInventory.toStringAsFixed(2)}',
  );
  stdout.writeln('opening_cash=${summary.openingCash.toStringAsFixed(2)}');
  stdout.writeln(
    'ending_inventory=${summary.endingInventory.toStringAsFixed(2)}',
  );
  stdout.writeln('journal_debits=${summary.journalDebits.toStringAsFixed(2)}');
  stdout.writeln(
    'journal_credits=${summary.journalCredits.toStringAsFixed(2)}',
  );
  stdout.writeln(
    'inventory_history_variance=${check.historyVariance.toStringAsFixed(6)}',
  );
  stdout.writeln(
    'inventory_journal_variance=${check.journalVariance.toStringAsFixed(6)}',
  );
  for (final entry in counts.entries) {
    stdout.writeln('${entry.key}=${entry.value}');
  }
  exit(0);
}
