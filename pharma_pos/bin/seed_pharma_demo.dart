import 'dart:io';

import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/demo_seed.dart';
import 'package:pharma_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Destructive live-DB seed for local Pharma POS demos.
///
/// Default path: `<Theye root>/data/pharma_pos.db`
/// (Linux/macOS: `~/Theye/data/pharma_pos.db`).
///
/// Prefer tests (`flutter test test/demo_seed_test.dart`) which use a temp
/// Theye root and never touch the live database.
Future<void> main(List<String> arguments) async {
  if (!arguments.contains('--confirm-pharma-reset')) {
    stderr.writeln(
      'Refusing destructive reset. Re-run with --confirm-pharma-reset after '
      'confirming this is the local Pharma POS test database.\n'
      'Live path: ~/Theye/data/pharma_pos.db (or C:\\Users\\Public\\Theye\\data\\'
      'pharma_pos.db on Windows).\n'
      'Safe alternative: flutter test test/demo_seed_test.dart',
    );
    exitCode = 64;
    return;
  }

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final path = await TheyeStorage.databaseFile('pharma_pos.db');
  await PosConfig.instance.load();
  final database = await PosDatabase.instance.db;
  final attached = await database.rawQuery('PRAGMA database_list');
  final actual = attached.singleWhere((row) => row['name'] == 'main')['file'];
  if (actual != path) {
    throw StateError(
      'Configured Pharma POS path mismatch; refusing reset. '
      'configured=$path open=$actual',
    );
  }

  String? catalogArg;
  for (final arg in arguments) {
    if (arg.startsWith('--catalog=')) {
      catalogArg = arg.substring('--catalog='.length);
    }
  }

  final summary = await PharmaDemoSeed.resetAndSeed(
    database,
    catalogPath: catalogArg,
    taxEnabled: PosConfig.instance.profile.taxEnabled,
    vatRate: PosConfig.instance.profile.vatRate,
  );
  final reconciliation = await Ledger.inventoryReconciliation();
  final counts = <String, int>{};
  for (final table in [
    'products',
    'drug_catalog',
    'stock_moves',
    'product_changes',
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
  stdout.writeln('drug_catalog=${summary.drugCatalog}');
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
    'inventory_history_variance='
    '${reconciliation.historyVariance.toStringAsFixed(6)}',
  );
  stdout.writeln(
    'inventory_journal_variance='
    '${reconciliation.journalVariance.toStringAsFixed(6)}',
  );
  for (final entry in counts.entries) {
    stdout.writeln('${entry.key}=${entry.value}');
  }
  exit(0);
}
