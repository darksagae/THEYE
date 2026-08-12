import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import 'csv_codec.dart';
import 'ledger.dart';

/// Exports the books to CSV files an accountant can import into QuickBooks,
/// Xero or Tally — a general journal (every double-entry line) and a trial
/// balance for a period. Files land in the visible `Theye/exports` folder.
class AccountingExport {
  AccountingExport._();

  static final _date = DateFormat('dd/MM/yyyy');
  static final _stamp = DateFormat('yyyyMMdd');
  static String encodeField(Object? value) => CsvCodec.encodeField(value);

  static String encodeRow(Iterable<Object?> values) =>
      CsvCodec.encodeRow(values);

  static String formatMoney(num value) => CsvCodec.formatMoney(value);

  static String _rawMoney(num value) => CsvCodec.rawMoney(value);

  /// General journal: one row per posted debit/credit line across [from]..[to].
  static Future<String> journalCsv({
    required DateTime from,
    required DateTime to,
  }) async {
    final d = await PosDatabase.instance.db;
    final rows = await d.rawQuery(
      '''
      SELECT e.id AS entry_id, e.at, e.type, e.ref, e.memo, e.operator,
             l.account_code, a.name AS account_name, l.debit, l.credit
      FROM journal_entries e
      JOIN journal_lines l ON l.entry_id = e.id
      JOIN accounts a ON a.code = l.account_code
      WHERE e.at >= ? AND e.at <= ?
      ORDER BY e.at, e.id, l.id
    ''',
      [from.toIso8601String(), to.toIso8601String()],
    );
    final changes = await d.rawQuery(
      '''
      SELECT c.*, p.name AS product_name
      FROM product_changes c
      JOIN products p ON p.id = c.product_id
      WHERE c.at >= ? AND c.at <= ?
      ORDER BY c.at, c.id
    ''',
      [from.toIso8601String(), to.toIso8601String()],
    );

    final buf = StringBuffer()
      ..writeln(
        encodeRow([
          'Date',
          'Entry No',
          'Type',
          'Reference',
          'Memo',
          'Account Code',
          'Account Name',
          'Debit',
          'Credit',
          'Debit (formatted)',
          'Credit (formatted)',
          'Operator',
          'Action',
          'Status',
          'Change Field',
          'Previous Value',
          'New Value',
        ]),
      );
    for (final r in rows) {
      buf.writeln(
        encodeRow([
          _date.format(DateTime.parse(r['at'] as String)),
          r['entry_id'],
          r['type'],
          r['ref'],
          r['memo'],
          r['account_code'],
          r['account_name'],
          _rawMoney(r['debit'] as num),
          _rawMoney(r['credit'] as num),
          formatMoney(r['debit'] as num),
          formatMoney(r['credit'] as num),
          r['operator'],
          r['type'],
          'recorded',
          '',
          '',
          '',
        ]),
      );
    }
    for (final c in changes) {
      buf.writeln(
        encodeRow([
          _date.format(DateTime.parse(c['at'] as String)),
          c['journal_entry_id'],
          'inventory_change',
          c['product_name'],
          c['note'],
          '',
          '',
          '',
          '',
          '',
          '',
          c['operator'],
          c['action'],
          c['status'],
          c['field'],
          c['old_value'],
          c['new_value'],
        ]),
      );
    }
    return buf.toString();
  }

  /// Trial balance: per-account debit/credit totals and net balance for the
  /// period — the report an accountant reconciles against.
  static Future<String> trialBalanceCsv({
    required DateTime from,
    required DateTime to,
  }) async {
    final tb = await Ledger.trialBalance(from: from, to: to);
    final buf = StringBuffer()
      ..writeln(
        encodeRow([
          'Account Code',
          'Account Name',
          'Type',
          'Debit',
          'Credit',
          'Balance',
          'Debit (formatted)',
          'Credit (formatted)',
          'Balance (formatted)',
        ]),
      );
    for (final a in tb) {
      buf.writeln(
        encodeRow([
          a.code,
          a.name,
          a.kind,
          _rawMoney(a.debit),
          _rawMoney(a.credit),
          _rawMoney(a.balance),
          formatMoney(a.debit),
          formatMoney(a.credit),
          formatMoney(a.balance),
        ]),
      );
    }
    return buf.toString();
  }

  /// Write a CSV to the visible `Theye/exports` folder and return the file.
  static Future<File> save(String baseName, String csv) async {
    final dir = await TheyeStorage.exports();
    final name = '${baseName}_${_stamp.format(DateTime.now())}.csv';
    final f = File(p.join(dir.path, name));
    await f.writeAsString(csv);
    return f;
  }
}
