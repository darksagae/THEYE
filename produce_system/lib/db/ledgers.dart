import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// Where a saved POE sheet goes.
enum FiledAs { offloading, onloading, pending }

/// Which way a loan runs.
enum LoanSide {
  /// The yard advanced the money. They owe us, and their goods coming in
  /// settle it.
  lent,

  /// The yard took the money. We owe them, and goods sold to them out of the
  /// store pay it down.
  borrowed;

  static LoanSide from(Object? raw) =>
      raw == 'borrowed' ? LoanSide.borrowed : LoanSide.lent;
}

/// One person's two ledgers, which do not cancel each other out: a trader can
/// owe the yard for maize money while the yard owes them for a delivery.
typedef LoanBalance = ({double theyOwe, double weOwe});

/// The money side of the yard: loans advanced to traders, and POE sheets
/// being saved and filed. Kept apart from the screens so the arithmetic that
/// decides who owes what can be tested without drawing anything.
class Ledgers {
  Ledgers._();

  static String _now() => DateTime.now().toIso8601String();

  /// Every person who has ever had a loan, with what is still outstanding on
  /// each side.
  ///
  /// People who have paid off are kept, at zero: the history is the record.
  static Future<Map<String, LoanBalance>> loanBalances(
      DatabaseExecutor d) async {
    final rows = await d.rawQuery('''
      SELECT person, direction,
             SUM(CASE kind WHEN 'given' THEN amount ELSE -amount END) AS owed
        FROM loan_entries
       GROUP BY person, direction''');
    final out = <String, LoanBalance>{};
    for (final r in rows) {
      final person = r['person'] as String;
      final owed = (r['owed'] as num).toDouble();
      final now = out[person] ?? (theyOwe: 0.0, weOwe: 0.0);
      out[person] = LoanSide.from(r['direction']) == LoanSide.lent
          ? (theyOwe: now.theyOwe + owed, weOwe: now.weOwe)
          : (theyOwe: now.theyOwe, weOwe: now.weOwe + owed);
    }
    return out;
  }

  /// What is outstanding on [side] for each person who has any.
  static Future<Map<String, double>> outstanding(
    DatabaseExecutor d,
    LoanSide side,
  ) async {
    final all = await loanBalances(d);
    return {
      for (final e in all.entries)
        if (_on(e.value, side) > 0) e.key: _on(e.value, side),
    };
  }

  static double _on(LoanBalance b, LoanSide side) =>
      side == LoanSide.lent ? b.theyOwe : b.weOwe;

  /// Money advanced to a trader ([LoanSide.lent]), or taken from someone the
  /// yard will repay in goods ([LoanSide.borrowed]).
  static Future<void> giveLoan(
    DatabaseExecutor d, {
    required String person,
    required double amount,
    required String operator,
    LoanSide side = LoanSide.lent,
    String note = '',
  }) =>
      d.insert('loan_entries', {
        'person': normalisePerson(person),
        'kind': 'given',
        'direction': side.name,
        'amount': amount,
        'note': note.trim(),
        'operator': operator,
        'at': _now(),
      });

  /// Cash instead of goods — either way round.
  static Future<void> repay(
    DatabaseExecutor d, {
    required String person,
    required double amount,
    required String operator,
    LoanSide side = LoanSide.lent,
    String note = '',
  }) =>
      d.insert('loan_entries', {
        'person': normalisePerson(person),
        'kind': 'repaid',
        'direction': side.name,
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

  /// Save the sheet: lock it, file it, and settle a loan out of the goods —
  /// either the trader's debt to the yard, or the yard's debt to them when
  /// these are goods going out of the store against money already taken.
  /// Returns the amount settled.
  static Future<double> saveSheet(
    Database d, {
    required int sheetId,
    required FiledAs filedAs,
    required String operator,
    String? trader,
    LoanSide side = LoanSide.lent,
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
        final balance =
            (await loanBalances(tx))[trader] ?? (theyOwe: 0.0, weOwe: 0.0);
        settled = totals.settleable(_on(balance, side));
        if (settled > 0) {
          await tx.insert('loan_entries', {
            'person': trader,
            'kind': 'settled',
            'direction': side.name,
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
          'trader': settled > 0 ? trader : null,
          'loan_settled': settled,
          'loan_direction': settled > 0 ? side.name : null,
        },
        where: 'id = ?',
        whereArgs: [sheetId],
      );
      return settled;
    });
  }

  /// Set an already-saved sheet against a loan, for a manager tidying up
  /// after a staff member who could not see the loans at all.
  static Future<double> settleSaved(
    Database d, {
    required int sheetId,
    required String trader,
    required LoanSide side,
    required String operator,
  }) {
    return d.transaction((tx) async {
      final s = (await tx
              .query('poe_sheets', where: 'id = ?', whereArgs: [sheetId]))
          .single;
      if ((s['loan_settled'] as num).toDouble() > 0) return 0.0;
      final totals = PoeTotals(
        await cells(tx, sheetId),
        pricePerKg: (s['price_per_kg'] as num).toDouble(),
        laborPerBag: (s['labor_per_bag'] as num).toDouble(),
      );
      final balance =
          (await loanBalances(tx))[trader] ?? (theyOwe: 0.0, weOwe: 0.0);
      final settled = totals.settleable(_on(balance, side));
      if (settled <= 0) return 0.0;
      await tx.insert('loan_entries', {
        'person': trader,
        'kind': 'settled',
        'direction': side.name,
        'amount': settled,
        'note': s['name'],
        'poe_sheet_id': sheetId,
        'operator': operator,
        'at': _now(),
      });
      await tx.update(
        'poe_sheets',
        {
          'trader': trader,
          'loan_settled': settled,
          'loan_direction': side.name,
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
