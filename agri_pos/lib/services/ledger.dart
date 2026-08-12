import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';

/// The "you sell, it does the books" engine.
///
/// Every money-moving action in the POS (a sale, an expense, a loan payment, a
/// restock) posts a balanced double-entry journal here. The cashier never sees
/// it — this is the complicated backend under the one-screen till. From these
/// journals the owner/accountant gets a trial balance, a P&L and figures that
/// an auditor (or Tally, via export) recognises.
///
/// Convention: assets and expenses are debit-normal; income, liabilities and
/// equity are credit-normal. Each journal is balanced by construction, so a
/// posting can never quietly corrupt the books.
class Ledger {
  Ledger._();

  // Chart of accounts — the fixed codes the seed in [PosDatabase] installs.
  static const cash = '1000'; // Cash on Hand (asset)
  static const mobileMoney = '1010'; // Mobile Money (asset)
  static const cardBank = '1020'; // Card / Bank Settlement (asset)
  static const receivable = '1100'; // Accounts Receivable / debtors (asset)
  static const inventory = '1200'; // Inventory at cost (asset)
  static const vatPayable = '2000'; // VAT Payable to URA (liability)
  static const payable = '2100'; // Accounts Payable / suppliers (liability)
  static const equity = '3000'; // Owner's Equity (equity)
  static const salesRevenue = '4000'; // Sales Revenue (income)
  static const costOfSales = '5000'; // Cost of Goods Sold (expense)
  static const operatingExpense = '6000'; // Operating Expenses (expense)
  static const inventoryAdjustment = '6100'; // Stock valuation gains/losses

  /// The seed chart of accounts. Kept here so the DB migration and any report
  /// share one source of truth. Order is the natural statement order.
  static const List<List<String>> chartOfAccounts = [
    [cash, 'Cash on Hand', 'asset'],
    [mobileMoney, 'Mobile Money', 'asset'],
    [cardBank, 'Card / Bank Settlement', 'asset'],
    [receivable, 'Accounts Receivable', 'asset'],
    [inventory, 'Inventory', 'asset'],
    [vatPayable, 'VAT Payable', 'liability'],
    [payable, 'Accounts Payable', 'liability'],
    [equity, "Owner's Equity", 'equity'],
    [salesRevenue, 'Sales Revenue', 'income'],
    [costOfSales, 'Cost of Goods Sold', 'expense'],
    [operatingExpense, 'Operating Expenses', 'expense'],
    [inventoryAdjustment, 'Inventory Adjustments', 'expense'],
  ];

  static const _debitNormal = {'asset', 'expense'};

  /// The account code money lands in for a POS channel.
  static String channelAccount(String channel) => switch (channel) {
        'mobile' => mobileMoney,
        'card' => cardBank,
        _ => cash,
      };

  // ---------------------------------------------------------------------------
  // Posting primitive
  // ---------------------------------------------------------------------------

  /// Post one balanced journal entry. [lines] is a list of `{account, debit,
  /// credit}`; zero-value legs are dropped. Throws if debits != credits so a
  /// programming error surfaces instead of silently unbalancing the books.
  static Future<int> post({
    required String type,
    required String ref,
    required String memo,
    required String operator,
    required List<Map<String, dynamic>> lines,
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    final kept = lines
        .where(
          (l) =>
              ((l['debit'] as num?)?.toDouble() ?? 0).abs() > 0.0001 ||
              ((l['credit'] as num?)?.toDouble() ?? 0).abs() > 0.0001,
        )
        .toList();
    if (kept.isEmpty) return -1;

    double debits = 0, credits = 0;
    for (final l in kept) {
      debits += (l['debit'] as num?)?.toDouble() ?? 0;
      credits += (l['credit'] as num?)?.toDouble() ?? 0;
    }
    if ((debits - credits).abs() > 0.01) {
      throw StateError(
        'Ledger.post: unbalanced $type $ref — debits=$debits credits=$credits',
      );
    }

    Future<int> write(DatabaseExecutor target) async {
      final entryId = await target.insert('journal_entries', {
        'at': (at ?? DateTime.now()).toIso8601String(),
        'type': type,
        'ref': ref,
        'memo': memo,
        'operator': operator,
      });
      for (final l in kept) {
        await target.insert('journal_lines', {
          'entry_id': entryId,
          'account_code': l['account'],
          'debit': (l['debit'] as num?)?.toDouble() ?? 0,
          'credit': (l['credit'] as num?)?.toDouble() ?? 0,
        });
      }
      return entryId;
    }

    if (executor != null) return write(executor);
    final d = await PosDatabase.instance.db;
    return d.transaction(write);
  }

  // ---------------------------------------------------------------------------
  // Typed postings — one per money-moving action on the till
  // ---------------------------------------------------------------------------

  /// A completed sale. [total] is the price the customer owes (VAT-inclusive
  /// when tax is on); [costOfGoods] is the buying cost of what left the shelf.
  /// For a loan sale, [cashNow] is paid immediately and the rest becomes a
  /// debtor balance. Splits VAT out of the total when tax is registered.
  static Future<void> postSale({
    required String receiptNo,
    required String channel,
    required double total,
    required double costOfGoods,
    required String operator,
    double cashNow = 0,
    List<({String channel, double amount})>? tenders,
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    final vat = _vatOf(total);
    final net = total - vat;

    final lines = <Map<String, dynamic>>[];
    if (channel == 'loan') {
      final paid = cashNow.clamp(0, total).toDouble();
      lines.add({'account': cash, 'debit': paid});
      lines.add({'account': receivable, 'debit': total - paid});
    } else if (channel == 'split' && tenders != null) {
      for (final t in tenders) {
        lines.add({'account': channelAccount(t.channel), 'debit': t.amount});
      }
    } else {
      lines.add({'account': channelAccount(channel), 'debit': total});
    }
    lines.add({'account': salesRevenue, 'credit': net});
    lines.add({'account': vatPayable, 'credit': vat});
    // Cost side: goods move out of inventory into cost of sales.
    lines.add({'account': costOfSales, 'debit': costOfGoods});
    lines.add({'account': inventory, 'credit': costOfGoods});

    await post(
      type: 'sale',
      ref: receiptNo,
      memo: '$channel sale',
      operator: operator,
      at: at,
      executor: executor,
      lines: lines,
    );
  }

  /// A refund against a past sale — the mirror image of [postSale] for the
  /// returned portion. Money leaves the till/settlement account, revenue and
  /// VAT are unwound, and the goods come back into inventory out of cost of
  /// sales. [refundTotal] is VAT-inclusive; [costOfGoods] is the cost basis of
  /// the packs coming back onto the shelf.
  static Future<void> postReturn({
    required String creditNo,
    required String channel,
    required double refundTotal,
    required double costOfGoods,
    required String operator,
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    final vat = _vatOf(refundTotal);
    final net = refundTotal - vat;
    await post(
      type: 'return',
      ref: creditNo,
      memo: '$channel refund',
      operator: operator,
      at: at,
      executor: executor,
      lines: [
        {'account': salesRevenue, 'debit': net},
        {'account': vatPayable, 'debit': vat},
        {'account': channelAccount(channel), 'credit': refundTotal},
        {'account': inventory, 'debit': costOfGoods},
        {'account': costOfSales, 'credit': costOfGoods},
      ],
    );
  }

  /// Cash (or mobile) taken later against an open loan: debtor balance falls.
  static Future<void> postLoanPayment({
    required String ref,
    required double amount,
    required String operator,
    String channel = 'cash',
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    await post(
      type: 'loan_payment',
      ref: ref,
      memo: 'loan repayment',
      operator: operator,
      at: at,
      executor: executor,
      lines: [
        {'account': channelAccount(channel), 'debit': amount},
        {'account': receivable, 'credit': amount},
      ],
    );
  }

  /// An operating expense paid out of cash.
  static Future<void> postExpense({
    required double amount,
    required String memo,
    required String operator,
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    await post(
      type: 'expense',
      ref: memo,
      memo: memo,
      operator: operator,
      at: at,
      executor: executor,
      lines: [
        {'account': operatingExpense, 'debit': amount},
        {'account': cash, 'credit': amount},
      ],
    );
  }

  /// Stock received into the shop: inventory rises, paid out of cash. Keeps the
  /// Inventory account funded so cost-of-sales draws against a real balance.
  static Future<int> postStockPurchase({
    required double value,
    required String memo,
    required String operator,
    DateTime? at,
    DatabaseExecutor? executor,
  }) async {
    return post(
      type: 'purchase',
      ref: memo,
      memo: memo,
      operator: operator,
      at: at,
      executor: executor,
      lines: [
        {'account': inventory, 'debit': value},
        {'account': cash, 'credit': value},
      ],
    );
  }

  /// Revalue stock after an explicit cost correction. A write-down is an
  /// expense; a write-up is a credit to the same adjustment account. This
  /// preserves every prior sale/purchase journal instead of rewriting history.
  static Future<int> postInventoryRevaluation({
    required double delta,
    required String ref,
    required String memo,
    required String operator,
    DateTime? at,
    DatabaseExecutor? executor,
  }) {
    return post(
      type: 'inventory_adjustment',
      ref: ref,
      memo: memo,
      operator: operator,
      at: at,
      executor: executor,
      lines: delta >= 0
          ? [
              {'account': inventory, 'debit': delta},
              {'account': inventoryAdjustment, 'credit': delta},
            ]
          : [
              {'account': inventoryAdjustment, 'debit': -delta},
              {'account': inventory, 'credit': -delta},
            ],
    );
  }

  /// Correct a counted quantity without pretending stock was purchased or
  /// sold. The stock move explains the quantity change; this balanced entry
  /// keeps the general ledger at the same value as the physical stock.
  static Future<int> postStockAdjustment({
    required double delta,
    required String ref,
    required String memo,
    required String operator,
    DateTime? at,
    DatabaseExecutor? executor,
  }) {
    return post(
      type: 'stock_adjustment',
      ref: ref,
      memo: memo,
      operator: operator,
      at: at,
      executor: executor,
      lines: delta >= 0
          ? [
              {'account': inventory, 'debit': delta},
              {'account': inventoryAdjustment, 'credit': delta},
            ]
          : [
              {'account': inventoryAdjustment, 'debit': -delta},
              {'account': inventory, 'credit': -delta},
            ],
    );
  }

  /// VAT carved out of a tax-inclusive amount, or zero when tax is off.
  static double _vatOf(double inclusiveTotal) {
    final p = PosConfig.instance.profile;
    if (!p.taxEnabled || p.vatRate <= 0) return 0;
    final r = p.vatRate / 100.0;
    return inclusiveTotal - (inclusiveTotal / (1 + r));
  }

  // ---------------------------------------------------------------------------
  // Reports — read models the owner/accountant screens render
  // ---------------------------------------------------------------------------

  /// Per-account debit/credit totals and net balance across [from]..[to].
  /// Net balance is signed toward each account's normal side (a positive
  /// asset/expense means a debit balance; positive income/liability a credit).
  static Future<List<LedgerBalance>> trialBalance({
    DateTime? from,
    DateTime? to,
  }) async {
    final d = await PosDatabase.instance.db;
    // The date filter lives in the journal_entries join, not a WHERE, so that
    // accounts with no activity in the period still appear (with zero totals),
    // and lines whose entry falls outside the period contribute nothing.
    final onDate = <String>[];
    final args = <Object?>[];
    if (from != null) {
      onDate.add('e.at >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      onDate.add('e.at <= ?');
      args.add(to.toIso8601String());
    }
    final dateJoin = onDate.isEmpty ? '' : 'AND ${onDate.join(' AND ')}';
    final rows = await d.rawQuery('''
      SELECT a.code, a.name, a.kind,
             COALESCE(SUM(CASE WHEN e.id IS NOT NULL THEN l.debit  ELSE 0 END), 0) AS debit,
             COALESCE(SUM(CASE WHEN e.id IS NOT NULL THEN l.credit ELSE 0 END), 0) AS credit
      FROM accounts a
      LEFT JOIN journal_lines l ON l.account_code = a.code
      LEFT JOIN journal_entries e ON e.id = l.entry_id $dateJoin
      GROUP BY a.code, a.name, a.kind
      ORDER BY a.code
    ''', args);
    return rows.map((r) {
      final debit = (r['debit'] as num).toDouble();
      final credit = (r['credit'] as num).toDouble();
      final kind = r['kind'] as String;
      final signed = _debitNormal.contains(kind)
          ? debit - credit
          : credit - debit;
      return LedgerBalance(
        code: r['code'] as String,
        name: r['name'] as String,
        kind: kind,
        debit: debit,
        credit: credit,
        balance: signed,
      );
    }).toList();
  }

  /// Profit & loss for a period, built straight from the income and expense
  /// accounts — the number the owner actually cares about.
  static Future<ProfitAndLoss> profitAndLoss({
    DateTime? from,
    DateTime? to,
  }) async {
    final tb = await trialBalance(from: from, to: to);
    double bal(String code) => tb
        .firstWhere(
          (b) => b.code == code,
          orElse: () => LedgerBalance.empty(code),
        )
        .balance;
    final revenue = bal(salesRevenue);
    final cogs = bal(costOfSales);
    final expenses = bal(operatingExpense) + bal(inventoryAdjustment);
    final vat = bal(vatPayable);
    return ProfitAndLoss(
      revenue: revenue,
      costOfSales: cogs,
      expenses: expenses,
      vatCollected: vat,
    );
  }

  /// Reconcile the perpetual inventory sub-ledger (quantity × current weighted
  /// average cost) to the all-time general-ledger Inventory account.
  static Future<InventoryReconciliation> inventoryReconciliation({
    DatabaseExecutor? executor,
  }) async {
    final d = executor ?? await PosDatabase.instance.db;
    final stock = await d.rawQuery('''
      SELECT COALESCE(SUM(stock_count * buying_cost), 0) AS value
      FROM products''');
    final physicalValue = (stock.first['value'] as num).toDouble();
    final journal = await d.rawQuery(
      '''
      SELECT COALESCE(SUM(debit - credit), 0) AS value
      FROM journal_lines WHERE account_code = ?''',
      [inventory],
    );
    final journalValue = (journal.first['value'] as num).toDouble();
    final movement = await d.rawQuery('''
      SELECT COALESCE(SUM(
        CASE WHEN flow = 'in' THEN volume * unit_cost
             ELSE -(volume * unit_cost) END
      ), 0) AS value
      FROM stock_moves''');
    final revaluations = await d.rawQuery(
      '''
      SELECT COALESCE(SUM(l.debit - l.credit), 0) AS value
      FROM journal_lines l
      JOIN journal_entries e ON e.id = l.entry_id
      WHERE l.account_code = ? AND e.type = 'inventory_adjustment' ''',
      [inventory],
    );
    final baselines = await d.rawQuery('''
      SELECT COALESCE(SUM(value_delta), 0) AS value
      FROM inventory_baselines''');
    final legacy = await d.rawQuery(
      '''
      SELECT
        (SELECT COUNT(*) FROM products p
         WHERE NOT EXISTS (
           SELECT 1 FROM product_changes c WHERE c.product_id = p.id
         )) AS untracked_products,
        (SELECT COUNT(*) FROM sale_items WHERE unit_cost = 0) AS uncosted_sales''',
    );
    final expectedValue =
        (movement.first['value'] as num).toDouble() +
        (revaluations.first['value'] as num).toDouble() +
        (baselines.first['value'] as num).toDouble();
    return InventoryReconciliation(
      expectedValue: expectedValue,
      physicalValue: physicalValue,
      journalValue: journalValue,
      untrackedProducts:
          (legacy.first['untracked_products'] as num?)?.toInt() ?? 0,
      uncostedLegacySales:
          (legacy.first['uncosted_sales'] as num?)?.toInt() ?? 0,
    );
  }

  /// Establish an auditable starting point for stock created before journals
  /// and cost snapshots existed. This does not alter product quantities. It
  /// records only the deltas required to make history and the Inventory
  /// account agree with the physical valuation at this moment.
  static Future<void> establishInventoryOpeningBalance({
    required String operator,
    String note = 'Legacy inventory opening balance',
  }) async {
    final d = await PosDatabase.instance.db;
    await d.transaction((txn) async {
      final current = await inventoryReconciliation(executor: txn);
      final historyDelta = current.physicalValue - current.expectedValue;
      final journalDelta = current.physicalValue - current.journalValue;
      final at = DateTime.now();
      int? journalEntryId;
      if (journalDelta.abs() > 0.0001) {
        journalEntryId = await post(
          type: 'inventory_opening_balance',
          ref: 'legacy-stock',
          memo: note,
          operator: operator,
          at: at,
          executor: txn,
          lines: journalDelta >= 0
              ? [
                  {'account': inventory, 'debit': journalDelta},
                  {'account': equity, 'credit': journalDelta},
                ]
              : [
                  {'account': equity, 'debit': -journalDelta},
                  {'account': inventory, 'credit': -journalDelta},
                ],
        );
      }
      if (historyDelta.abs() > 0.0001 || journalEntryId != null) {
        await txn.insert('inventory_baselines', {
          'at': at.toIso8601String(),
          'value_delta': historyDelta,
          'journal_entry_id': journalEntryId,
          'operator': operator,
          'note': note,
        });
      }
    });
  }
}

class InventoryReconciliation {
  final double expectedValue;
  final double physicalValue;
  final double journalValue;
  final int untrackedProducts;
  final int uncostedLegacySales;

  const InventoryReconciliation({
    required this.expectedValue,
    required this.physicalValue,
    required this.journalValue,
    this.untrackedProducts = 0,
    this.uncostedLegacySales = 0,
  });

  double get journalVariance => journalValue - physicalValue;
  double get historyVariance => expectedValue - physicalValue;
  bool get balanced =>
      journalVariance.abs() <= 0.01 && historyVariance.abs() <= 0.01;
  bool get hasLegacyEvidence =>
      untrackedProducts > 0 || uncostedLegacySales > 0;
  bool get canEstablishOpeningBalance => !balanced && hasLegacyEvidence;
}

/// One row of a trial balance / account listing.
class LedgerBalance {
  final String code;
  final String name;
  final String kind;
  final double debit;
  final double credit;
  final double balance;

  const LedgerBalance({
    required this.code,
    required this.name,
    required this.kind,
    required this.debit,
    required this.credit,
    required this.balance,
  });

  factory LedgerBalance.empty(String code) => LedgerBalance(
    code: code,
    name: code,
    kind: 'asset',
    debit: 0,
    credit: 0,
    balance: 0,
  );
}

/// A period profit & loss summary.
class ProfitAndLoss {
  final double revenue; // net of VAT
  final double costOfSales;
  final double expenses;
  final double vatCollected;

  const ProfitAndLoss({
    required this.revenue,
    required this.costOfSales,
    required this.expenses,
    required this.vatCollected,
  });

  double get grossProfit => revenue - costOfSales;
  double get netProfit => grossProfit - expenses;
}
