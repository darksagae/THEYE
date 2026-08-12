import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/accounting_export.dart';
import 'package:agri_pos/services/csv_codec.dart';
import 'package:agri_pos/services/inventory_transactions.dart';
import 'package:agri_pos/services/item_master_import.dart';
import 'package:agri_pos/services/ledger.dart';
import 'package:agri_pos/services/manager_stats.dart';

class _TemporaryPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TemporaryPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temporaryRoot;

  setUpAll(() async {
    temporaryRoot = await Directory.systemTemp.createTemp(
      'agri_business_stress_',
    );
    PathProviderPlatform.instance = _TemporaryPathProvider(temporaryRoot.path);
    TheyeStorage.overrideRootForTesting(temporaryRoot);
  });

  tearDownAll(() async {
    if (await temporaryRoot.exists()) {
      await temporaryRoot.delete(recursive: true);
    }
  });

  setUp(() async {
    final db = await PosDatabase.instance.db;
    for (final table in [
      'loan_payments',
      'loans',
      'sale_item_lots',
      'sale_items',
      'sales',
      'expenses',
      'product_changes',
      'stock_moves',
      'inventory_lots',
      'products',
      'inventory_baselines',
      'journal_lines',
      'journal_entries',
      'audit_log',
      'shifts',
    ]) {
      await db.delete(table);
    }
    PosConfig.instance.profile = PosProfile()
      ..taxEnabled = true
      ..vatRate = 18
      ..defaultLowStockThreshold = 5;
  });

  Future<Product> product(int id, [DatabaseExecutor? executor]) async {
    final db = executor ?? await PosDatabase.instance.db;
    return Product.fromRow(
      (await db.query('products', where: 'id = ?', whereArgs: [id])).single,
    );
  }

  Future<int> completeSale({
    required String receipt,
    required String channel,
    required List<(int, double)> lines,
    required DateTime at,
    double cashNow = 0,
  }) async {
    final db = await PosDatabase.instance.db;
    return db.transaction((txn) async {
      final cart = <CartItem>[];
      for (final line in lines) {
        cart.add(CartItem(await product(line.$1, txn), line.$2));
      }
      final total = cart.fold<double>(0, (sum, item) => sum + item.total);
      final saleId = await txn.insert('sales', {
        'receipt_no': receipt,
        'at': at.toIso8601String(),
        'operator': 'stress-cashier',
        'channel': channel,
        'total': total,
        'cash_received': channel == 'loan' ? cashNow : total,
        'change_due': 0,
      });
      final cost = await InventoryTransactions.recordSaleItems(
        executor: txn,
        saleId: saleId,
        receiptNo: receipt,
        items: cart,
        operator: 'stress-cashier',
        at: at,
      );
      if (channel == 'loan') {
        await txn.insert('loans', {
          'sale_id': saleId,
          'customer_name': 'Stress Customer',
          'contact': '0700000000',
          'cash_paid': cashNow,
          'balance': total - cashNow,
          'pledged_date': at.add(const Duration(days: 14)).toIso8601String(),
          'status': 'open',
          'at': at.toIso8601String(),
        });
      }
      await Ledger.postSale(
        receiptNo: receipt,
        channel: channel,
        total: total,
        costOfGoods: cost,
        operator: 'stress-cashier',
        cashNow: cashNow,
        at: at,
        executor: txn,
      );
      return saleId;
    });
  }

  Future<void> repayLoan({
    required int loanId,
    required double amount,
    required String channel,
    required DateTime at,
  }) async {
    final db = await PosDatabase.instance.db;
    await db.transaction((txn) async {
      final loan = (await txn.query(
        'loans',
        where: 'id = ?',
        whereArgs: [loanId],
      )).single;
      final oldBalance = (loan['balance'] as num).toDouble();
      if (amount <= 0 || amount > oldBalance) {
        throw ArgumentError.value(amount, 'amount');
      }
      final balance = oldBalance - amount;
      await txn.insert('loan_payments', {
        'loan_id': loanId,
        'amount': amount,
        'operator': 'stress-cashier',
        'at': at.toIso8601String(),
      });
      await txn.update(
        'loans',
        {'balance': balance, 'status': balance == 0 ? 'cleared' : 'open'},
        where: 'id = ?',
        whereArgs: [loanId],
      );
      await Ledger.postLoanPayment(
        ref: 'Stress Customer #$loanId',
        amount: amount,
        channel: channel,
        operator: 'stress-cashier',
        at: at,
        executor: txn,
      );
    });
  }

  Future<Map<String, double>> balances() async {
    final result = <String, double>{};
    for (final row in await Ledger.trialBalance()) {
      result[row.code] = row.balance;
    }
    return result;
  }

  Future<void> expectEveryJournalBalanced() async {
    final db = await PosDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT e.id, SUM(l.debit) AS debit, SUM(l.credit) AS credit
      FROM journal_entries e
      JOIN journal_lines l ON l.entry_id = e.id
      GROUP BY e.id
    ''');
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(
        (row['debit'] as num).toDouble(),
        closeTo((row['credit'] as num).toDouble(), 0.001),
        reason: 'journal entry ${row['id']} must balance',
      );
    }
  }

  test(
    '200-product lifecycle reconciles stock, books, tax, credit and cash',
    () async {
      final csv = <String>[
        'name,category,unit,retail_price,limit_price,buying_cost,'
            'low_stock_threshold,barcode,initial_stock',
        for (var i = 0; i < 200; i++)
          'Product $i,Agri,bag,${1500 + i},${1400 + i},${1000 + i},'
              '3,AGRI-${i.toString().padLeft(3, '0')},10',
      ];
      final plan = await ItemMasterImport.previewLines(csv);
      expect(plan.toAdd, 200);
      final imported = await ItemMasterImport.apply(plan, 'stress-manager');
      expect(imported.added, 200);

      final db = await PosDatabase.instance.db;
      final rows = await db.query('products', orderBy: 'id');
      expect(rows, hasLength(200));
      final ids = rows.map((row) => row['id'] as int).toList();
      expect(await db.query('stock_moves'), hasLength(200));
      expect(await db.query('product_changes'), hasLength(200));

      var first = await product(ids[0]);
      expect(
        await InventoryTransactions.restock(
          product: first,
          quantity: 10,
          unitCost: 1100,
          operator: 'stress-manager',
          reason: 'delivery one',
        ),
        1050,
      );
      first = await product(ids[0]);
      expect(
        await InventoryTransactions.restock(
          product: first,
          quantity: 20,
          unitCost: 1200,
          operator: 'stress-manager',
          reason: 'delivery two',
        ),
        1125,
      );

      final period = DateTime(2026, 8, 8, 10);
      final manager = (await db.query(
        'staff',
        where: 'username = ?',
        whereArgs: ['manager'],
      )).single;
      final shiftId = await db.insert('shifts', {
        'staff_id': manager['id'],
        'username': 'manager',
        'login_at': period
            .subtract(const Duration(minutes: 30))
            .toIso8601String(),
      });
      await completeSale(
        receipt: 'RCP-STRESS-CASH',
        channel: 'cash',
        lines: [(ids[0], 5)],
        at: period,
      );
      await completeSale(
        receipt: 'RCP-STRESS-MOBILE',
        channel: 'mobile',
        lines: [(ids[2], 2)],
        at: period.add(const Duration(minutes: 1)),
      );
      await completeSale(
        receipt: 'RCP-STRESS-LOAN',
        channel: 'loan',
        lines: [(ids[3], 3)],
        cashNow: 1000,
        at: period.add(const Duration(minutes: 2)),
      );
      await completeSale(
        receipt: 'RCP-STRESS-FULL',
        channel: 'cash',
        lines: [(ids[1], 10)],
        at: period.add(const Duration(minutes: 3)),
      );

      final loan = (await db.query('loans')).single;
      final loanId = loan['id'] as int;
      expect(loan['status'], 'open');
      expect(loan['balance'], 3509);
      await repayLoan(
        loanId: loanId,
        amount: 1000,
        channel: 'cash',
        at: period.add(const Duration(hours: 1)),
      );
      await repayLoan(
        loanId: loanId,
        amount: 2509,
        channel: 'mobile',
        at: period.add(const Duration(hours: 2)),
      );
      final cleared = (await db.query(
        'loans',
        where: 'id = ?',
        whereArgs: [loanId],
      )).single;
      expect(cleared['balance'], 0);
      expect(cleared['status'], 'cleared');

      await db.transaction((txn) async {
        await txn.insert('expenses', {
          'description': 'Delivery fuel',
          'category': 'transport',
          'amount': 700,
          'operator': 'stress-manager',
          'at': period.toIso8601String(),
        });
        await Ledger.postExpense(
          amount: 700,
          memo: 'Delivery fuel',
          operator: 'stress-manager',
          at: period,
          executor: txn,
        );
      });

      final counted = await product(ids[4]);
      await InventoryTransactions.adjustStock(
        product: counted,
        newQuantity: 8,
        operator: 'stress-manager',
        reason: 'two damaged bags',
      );
      final beforeCostEdit = await product(ids[5]);
      final afterCostEdit = Product.fromRow(beforeCostEdit.toRow())
        ..buyingCost = 1010
        ..retailPrice = 1600;
      await InventoryTransactions.editProduct(
        before: beforeCostEdit,
        after: afterCostEdit,
        operator: 'stress-manager',
      );

      await db.update(
        'products',
        {'active': 0},
        where: 'id IN (?, ?)',
        whereArgs: [ids[1], ids[6]],
      );
      expect((await product(ids[1])).stockCount, 0);
      await InventoryTransactions.restock(
        product: await product(ids[1]),
        quantity: 3,
        unitCost: 1100,
        operator: 'stress-manager',
        reason: 'reactivate after stockout',
      );
      expect((await product(ids[1])).active, isTrue);
      expect((await product(ids[6])).active, isFalse);

      final expiryEdit = await product(ids[7]);
      final expiring = Product.fromRow(expiryEdit.toRow())
        ..expiryDate = DateTime(2026, 8, 20);
      await InventoryTransactions.editProduct(
        before: expiryEdit,
        after: expiring,
        operator: 'stress-manager',
      );

      final reconciliation = await Ledger.inventoryReconciliation();
      expect(reconciliation.balanced, isTrue);
      expect(reconciliation.journalVariance, closeTo(0, 0.001));
      expect(reconciliation.historyVariance, closeTo(0, 0.001));

      const openingPurchases = 2199000.0;
      const laterPurchases = 38300.0;
      const cogs = 20648.0;
      const grossSales = 30023.0;
      final account = await balances();
      expect(
        account[Ledger.inventory],
        closeTo(openingPurchases + laterPurchases - cogs - 2008 + 50, 0.001),
      );
      expect(
        account[Ledger.cash],
        closeTo(
          -openingPurchases - laterPurchases + 7500 + 15010 + 1000 + 1000 - 700,
          0.001,
        ),
      );
      expect(account[Ledger.mobileMoney], closeTo(5513, 0.001));
      expect(account[Ledger.receivable], closeTo(0, 0.001));

      final netSales = grossSales / 1.18;
      final vat = grossSales - netSales;
      expect(account[Ledger.salesRevenue], closeTo(netSales, 0.001));
      expect(account[Ledger.vatPayable], closeTo(vat, 0.001));
      expect(account[Ledger.costOfSales], closeTo(cogs, 0.001));
      expect(account[Ledger.inventoryAdjustment], closeTo(1958, 0.001));
      final profit = await Ledger.profitAndLoss();
      expect(profit.expenses, closeTo(2658, 0.001));
      expect(profit.netProfit, closeTo(netSales - cogs - 2658, 0.001));

      final soldLines = await db.query('sale_items');
      expect(soldLines, hasLength(4));
      expect(
        soldLines.firstWhere((row) => row['product_id'] == ids[0])['unit_cost'],
        1125,
        reason: 'COGS must snapshot the weighted cost at sale time',
      );
      expect((await product(ids[0])).buyingCost, 1125);
      expect((await product(ids[0])).stockCount, 35);

      final stats = await ManagerStatsService.load(now: period, executor: db);
      expect(stats.salesToday, grossSales);
      expect(stats.salesWeek, grossSales);
      expect(stats.receiptsToday, 4);
      expect(stats.expensesMonth, 700);
      expect(stats.openLoans, 0);
      expect(stats.outstandingLoans, 0);
      expect(stats.catalogItems, 199);
      expect(stats.stockedItems, 199);
      expect(stats.expiringSoon, 1);
      await db.update(
        'shifts',
        {'logout_at': period.add(const Duration(hours: 3)).toIso8601String()},
        where: 'id = ?',
        whereArgs: [shiftId],
      );
      final shift = (await db.query(
        'shifts',
        where: 'id = ?',
        whereArgs: [shiftId],
      )).single;
      expect(shift['username'], 'manager');
      expect(shift['logout_at'], isNotNull);

      final audit = await db.query('audit_log');
      expect(
        audit.where((row) => row['action'] == 'item_master_import'),
        hasLength(1),
      );
      expect(
        await db.query(
          'product_changes',
          where: 'action = ?',
          whereArgs: ['restock'],
        ),
        hasLength(3),
      );
      await expectEveryJournalBalanced();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'duplicate and failed sales roll back every stock and accounting write',
    () async {
      PosConfig.instance.profile = PosProfile()..taxEnabled = false;
      final firstId = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Concurrency seed',
          buyingCost: 100,
          limitPrice: 120,
          retailPrice: 150,
          stockCount: 2,
        ),
        operator: 'tester',
      );
      final secondId = await InventoryTransactions.addProduct(
        product: Product(
          name: 'Rollback fertilizer',
          buyingCost: 200,
          limitPrice: 220,
          retailPrice: 250,
          stockCount: 0,
        ),
        operator: 'tester',
      );
      final before = await Ledger.inventoryReconciliation();

      Future<Object?> submit() async {
        try {
          return await completeSale(
            receipt: 'RCP-DOUBLE-SUBMIT',
            channel: 'cash',
            lines: [(firstId, 1)],
            at: DateTime(2026, 8, 8),
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait([submit(), submit()]);
      expect(results.whereType<int>(), hasLength(1));
      expect(results.whereType<DatabaseException>(), hasLength(1));
      final db = await PosDatabase.instance.db;
      expect(await db.query('sales'), hasLength(1));
      expect(await db.query('sale_items'), hasLength(1));
      expect((await product(firstId)).stockCount, 1);

      final entriesBeforeFailure = (await db.query('journal_entries')).length;
      await expectLater(
        completeSale(
          receipt: 'RCP-ROLLBACK',
          channel: 'cash',
          lines: [(firstId, 1), (secondId, 1)],
          at: DateTime(2026, 8, 8, 1),
        ),
        throwsStateError,
      );
      expect(
        await db.query(
          'sales',
          where: 'receipt_no = ?',
          whereArgs: ['RCP-ROLLBACK'],
        ),
        isEmpty,
      );
      expect((await product(firstId)).stockCount, 1);
      expect((await product(secondId)).stockCount, 0);
      expect((await db.query('journal_entries')).length, entriesBeforeFailure);

      await expectLater(
        db.transaction((txn) async {
          await txn.insert('expenses', {
            'description': 'Must roll back',
            'category': 'test',
            'amount': 25,
            'operator': 'tester',
            'at': DateTime(2026, 8, 8).toIso8601String(),
          });
          await Ledger.postExpense(
            amount: 25,
            memo: 'Must roll back',
            operator: 'tester',
            executor: txn,
          );
          throw StateError('force rollback after both expense writes');
        }),
        throwsStateError,
      );
      expect(
        await db.query(
          'expenses',
          where: 'description = ?',
          whereArgs: ['Must roll back'],
        ),
        isEmpty,
      );
      expect(
        await db.query(
          'journal_entries',
          where: 'ref = ?',
          whereArgs: ['Must roll back'],
        ),
        isEmpty,
      );

      await expectLater(
        Ledger.post(
          type: 'broken',
          ref: 'must-not-land',
          memo: 'unbalanced',
          operator: 'tester',
          lines: [
            {'account': Ledger.cash, 'debit': 10},
            {'account': Ledger.salesRevenue, 'credit': 9},
          ],
        ),
        throwsStateError,
      );
      expect(
        await db.query(
          'journal_entries',
          where: 'ref = ?',
          whereArgs: ['must-not-land'],
        ),
        isEmpty,
      );

      final after = await Ledger.inventoryReconciliation();
      expect(after.balanced, isTrue);
      expect(before.physicalValue - after.physicalValue, closeTo(100, 0.001));
      await expectEveryJournalBalanced();
    },
  );

  test(
    'grouped-money exports round-trip and preserve exact period totals',
    () async {
      PosConfig.instance.profile = PosProfile()..taxEnabled = false;
      final id = await InventoryTransactions.addProduct(
        product: Product(
          name: 'High value sprayer',
          buyingCost: 98500.25,
          limitPrice: 120000,
          retailPrice: 125000.50,
          stockCount: 2,
        ),
        operator: 'tester',
      );
      await completeSale(
        receipt: 'RCP-EXPORT',
        channel: 'mobile',
        lines: [(id, 1)],
        at: DateTime(2026, 8, 8, 12),
      );

      final journal = await AccountingExport.journalCsv(
        from: DateTime(2026),
        to: DateTime(2027),
      );
      final journalRows = journal
          .trim()
          .split('\n')
          .map(CsvCodec.decodeRow)
          .toList();
      final journalHeader = journalRows.first;
      expect(
        journalRows.every((row) => row.length == journalHeader.length),
        isTrue,
      );
      final mobileLine = journalRows.firstWhere(
        (row) =>
            row[journalHeader.indexOf('Account Code')] == Ledger.mobileMoney,
      );
      expect(mobileLine[journalHeader.indexOf('Debit')], '125000.50');
      expect(
        mobileLine[journalHeader.indexOf('Debit (formatted)')],
        '125,000.50',
      );
      expect(journal, contains('"125,000.50"'));

      final trial = await AccountingExport.trialBalanceCsv(
        from: DateTime(2026),
        to: DateTime(2027),
      );
      final trialRows = trial
          .trim()
          .split('\n')
          .map(CsvCodec.decodeRow)
          .toList();
      final trialHeader = trialRows.first;
      expect(
        trialRows.every((row) => row.length == trialHeader.length),
        isTrue,
      );
      final inventory = trialRows.firstWhere(
        (row) => row.first == Ledger.inventory,
      );
      expect(inventory[trialHeader.indexOf('Balance')], '98500.25');
      expect(
        inventory[trialHeader.indexOf('Balance (formatted)')],
        '98,500.25',
      );
      await expectEveryJournalBalanced();
    },
  );
}
