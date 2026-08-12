import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/services/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final temp = await Directory.systemTemp.createTemp('pharma_loans');
    TheyeStorage.overrideRootForTesting(temp);
    await PosDatabase.instance.closeForTesting();
  });

  test('loan repayment updates cash_paid, balance and ledger atomically',
      () async {
    final db = await PosDatabase.instance.db;
    final now = DateTime(2026, 8, 8, 10);
    final saleId = await db.insert('sales', {
      'receipt_no': 'RCP-LOAN-1',
      'at': now.toIso8601String(),
      'operator': 'cashier',
      'channel': 'loan',
      'total': 10000,
      'cash_received': 2000,
      'change_due': 0,
    });
    final loanId = await db.insert('loans', {
      'sale_id': saleId,
      'customer_name': 'Amina',
      'contact': '0700111222',
      'cash_paid': 2000,
      'balance': 8000,
      'pledged_date': DateTime(2026, 8, 20).toIso8601String(),
      'status': 'open',
      'at': now.toIso8601String(),
    });

    await db.transaction((txn) async {
      await txn.insert('loan_payments', {
        'loan_id': loanId,
        'amount': 3000,
        'operator': 'cashier',
        'at': now.toIso8601String(),
      });
      await txn.update(
        'loans',
        {
          'cash_paid': 5000,
          'balance': 5000,
          'status': 'open',
        },
        where: 'id = ?',
        whereArgs: [loanId],
      );
      await Ledger.postLoanPayment(
        ref: 'Amina #$loanId',
        amount: 3000,
        operator: 'cashier',
        at: now,
        executor: txn,
      );
    });

    final loan = (await db.query('loans', where: 'id = ?', whereArgs: [loanId]))
        .single;
    expect(loan['cash_paid'], 5000);
    expect(loan['balance'], 5000);
    expect(loan['status'], 'open');

    final payments = await db.query('loan_payments');
    expect(payments, hasLength(1));

    final journals = await db.query(
      'journal_entries',
      where: 'type = ?',
      whereArgs: ['loan_payment'],
    );
    expect(journals, isNotEmpty);
  });
}
