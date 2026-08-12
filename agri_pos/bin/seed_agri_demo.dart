import 'dart:io';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/services/demo_seed.dart';
import 'package:agri_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> main(List<String> arguments) async {
  if (!arguments.contains('--confirm-agri-reset')) {
    stderr.writeln(
      'Refusing destructive reset. Re-run with --confirm-agri-reset after '
      'confirming this is the local Agri POS test database.',
    );
    exitCode = 64;
    return;
  }

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final path = await TheyeStorage.databaseFile('agri_pos.db');
  await PosConfig.instance.load();
  final database = await PosDatabase.instance.db;
  final attached = await database.rawQuery('PRAGMA database_list');
  final actual = attached.singleWhere((row) => row['name'] == 'main')['file'];
  if (actual != path) {
    throw StateError(
      'Configured Agri POS path mismatch; refusing reset. '
      'configured=$path open=$actual',
    );
  }

  final summary = await AgriDemoSeed.resetAndSeed(
    database,
    taxEnabled: PosConfig.instance.profile.taxEnabled,
    vatRate: PosConfig.instance.profile.vatRate,
  );
  final reconciliation = await Ledger.inventoryReconciliation();
  final counts = <String, int>{};
  for (final table in [
    'products',
    'inventory_lots',
    'stock_moves',
    'product_changes',
    'sales',
    'sale_items',
    'sale_item_lots',
    'loans',
    'loan_payments',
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
