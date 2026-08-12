import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import 'ledger.dart';

/// Exports the books to CSV files an accountant can import into QuickBooks,
/// Xero or Tally — a general journal (every double-entry line) and a trial
/// balance for a period. Files land in the visible `Theye/exports` folder.
class AccountingExport {
  AccountingExport._();

  static final _date = DateFormat('dd/MM/yyyy');
  static final _stamp = DateFormat('yyyyMMdd');

  /// Wrap a CSV field, escaping quotes and quoting anything risky.
  static String _f(Object? v) {
    final s = (v ?? '').toString();
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  static String _money(num v) => v.toStringAsFixed(2);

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
        'Date,Entry No,Type,Reference,Memo,Account Code,'
        'Account Name,Debit,Credit,Operator,Action,Status,Change Field,'
        'Previous Value,New Value',
      );
    for (final r in rows) {
      buf.writeln(
        [
          _f(_date.format(DateTime.parse(r['at'] as String))),
          _f(r['entry_id']),
          _f(r['type']),
          _f(r['ref']),
          _f(r['memo']),
          _f(r['account_code']),
          _f(r['account_name']),
          _money((r['debit'] as num)),
          _money((r['credit'] as num)),
          _f(r['operator']),
          _f(r['type']),
          'recorded',
          '',
          '',
          '',
        ].join(','),
      );
    }
    for (final c in changes) {
      buf.writeln(
        [
          _f(_date.format(DateTime.parse(c['at'] as String))),
          _f(c['journal_entry_id']),
          'inventory_change',
          _f(c['product_name']),
          _f(c['note']),
          '',
          '',
          '',
          '',
          _f(c['operator']),
          _f(c['action']),
          _f(c['status']),
          _f(c['field']),
          _f(c['old_value']),
          _f(c['new_value']),
        ].join(','),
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
      ..writeln('Account Code,Account Name,Type,Debit,Credit,Balance');
    for (final a in tb) {
      buf.writeln(
        [
          _f(a.code),
          _f(a.name),
          _f(a.kind),
          _money(a.debit),
          _money(a.credit),
          _money(a.balance),
        ].join(','),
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
