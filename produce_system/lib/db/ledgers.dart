import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// Where a saved POE sheet goes.
enum FiledAs { offloading, onloading, pending }

/// The money side of the yard: loans advanced to traders, and POE sheets
/// being saved and filed. Kept apart from the screens so the arithmetic that
/// decides who owes what can be tested without drawing anything.
class Ledgers {
  Ledgers._();

  static String _now() => DateTime.now().toIso8601String();

  /// Every person who has ever had a loan, with what they still owe.
  ///
  /// People who have paid off are kept, at zero: the history is the record.
  static Future<Map<String, double>> loanBalances(DatabaseExecutor d) async {
    final rows = await d.rawQuery('''
      SELECT person,
             SUM(CASE kind WHEN 'given' THEN amount ELSE -amount END) AS owed
        FROM loan_entries
       GROUP BY person''');
    return {
      for (final r in rows)
        r['person'] as String: (r['owed'] as num).toDouble(),
    };
  }

  static Future<void> giveLoan(
    DatabaseExecutor d, {
    required String person,
    required double amount,
    required String operator,
    String note = '',
  }) =>
      d.insert('loan_entries', {
        'person': normalisePerson(person),
        'kind': 'given',
        'amount': amount,
        'note': note.trim(),
        'operator': operator,
        'at': _now(),
      });

  /// Money handed back instead of goods.
  static Future<void> repay(
    DatabaseExecutor d, {
    required String person,
    required double amount,
    required String operator,
    String note = '',
  }) =>
      d.insert('loan_entries', {
        'person': normalisePerson(person),
        'kind': 'repaid',
        'amount': amount,
        'note': note.trim(),
        'operator': operator,
        'at': _now(),
      });

  /// The sheet being recorded at the POE, or a fresh one when there is none.
  static Future<int> activeSheet(
    DatabaseExecutor d, {
    required String operator,
    required double laborPerBag,
  }) async {
    final open = await d.query('poe_sheets',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'started_at DESC',
        limit: 1);
    if (open.isNotEmpty) return open.first['id'] as int;
    return d.insert('poe_sheets', {
      'name': '',
      'labor_per_bag': laborPerBag,
      'operator': operator,
      'started_at': _now(),
    });
  }

  /// A sheet's weights, by position, with empty cells as 0.
  static Future<List<double>> cells(DatabaseExecutor d, int sheetId) async {
    final rows = await d.query('poe_bags',
        where: 'sheet_id = ?', whereArgs: [sheetId], orderBy: 'position');
    final size = rows.isEmpty ? 0 : (rows.last['position'] as int) + 1;
    final out = List<double>.filled(size, 0);
    for (final r in rows) {
      out[r['position'] as int] = (r['kg'] as num).toDouble();
    }
    return out;
  }

  /// Why a sheet cannot be saved yet, or null when it can.
  static String? whyNotSavable(String name, PoeTotals t) {
    if (name.trim().isEmpty) return 'Write a name on the sheet first';
    if (t.bags == 0) return 'Enter at least one bag weight';
    if (t.pricePerKg <= 0) return 'Enter the price per kg';
    return null;
  }

  /// Save the sheet: lock it, file it, and settle the trader's loan out of
  /// the goods. Returns the amount of loan the goods settled.
  static Future<double> saveSheet(
    Database d, {
    required int sheetId,
    required FiledAs filedAs,
    required String operator,
    String? trader,
  }) {
    return d.transaction((tx) async {
      final s = (await tx
              .query('poe_sheets', where: 'id = ?', whereArgs: [sheetId]))
          .single;
      final totals = PoeTotals(
        await cells(tx, sheetId),
        pricePerKg: (s['price_per_kg'] as num).toDouble(),
        laborPerBag: (s['labor_per_bag'] as num).toDouble(),
      );
      var settled = 0.0;
      if (trader != null) {
        final owed = (await loanBalances(tx))[trader] ?? 0;
        settled = totals.settleable(owed);
        if (settled > 0) {
          await tx.insert('loan_entries', {
            'person': trader,
            'kind': 'settled',
            'amount': settled,
            'note': s['name'],
            'poe_sheet_id': sheetId,
            'operator': operator,
            'at': _now(),
          });
        }
      }
      await tx.update(
        'poe_sheets',
        {
          'status': 'registered',
          'registered_at': _now(),
          'filed_as': filedAs.name,
          'trader': trader,
          'loan_settled': settled,
        },
        where: 'id = ?',
        whereArgs: [sheetId],
      );
      return settled;
    });
  }

  /// Move a saved sheet — usually a pending one — to where it belongs.
  static Future<void> fileSheet(
          DatabaseExecutor d, int sheetId, FiledAs filedAs) =>
      d.update('poe_sheets', {'filed_as': filedAs.name},
          where: "id = ? AND status = 'registered'", whereArgs: [sheetId]);
}
