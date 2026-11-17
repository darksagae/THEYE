import 'package:sqflite_common/sqlite_api.dart';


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

  /// Where the books live, and the VAT rate to split out of a sale.
  ///
  /// In the products this was lifted from, both were reached through
  /// `PosDatabase.instance` and `PosConfig.instance` directly. A package cannot
  /// know either of those, so each product wires them up once at startup:
  ///
  /// ```dart
  /// Ledger.configure(
  ///   database: () => SchoolDatabase.instance.db,
  ///   vatRate: () => PosConfig.instance.profile.vatRate,
  /// );
  /// ```
  static Future<Database> Function()? _database;
  static double Function()? _vatRate;

  static void configure({
    required Future<Database> Function() database,
    required double Function() vatRate,
  }) {
    _database = database;
    _vatRate = vatRate;
  }

  static Future<Database> get _db {
    final provider = _database;
    if (provider == null) {
      throw StateError(
        'Ledger.configure() was never called. Every product must point the '
        'ledger at its own database before posting to it.',
      );
    }
    return provider();
  }

  // Chart of accounts — the fixed codes [PosCoreSchema.create] seeds.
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
  ];

  static const _debitNormal = {'asset', 'expense'};

  /// The account code money lands in for a POS channel.
  /// Which asset account money arriving by this route lands in.
  ///
  /// 'bank' matters as much as 'card': a school fee or a month's rent paid by
  /// transfer is extremely common, and booking it to Cash on Hand would make
  /// the drawer reconciliation expect physical notes that were never handed
  /// over. Anything unrecognised still falls back to cash, because an
  /// unbookable payment is worse than a slightly wrong account.
  static String channelAccount(String channel) => switch (channel) {
        'mobile' => mobileMoney,
        'card' || 'bank' || 'transfer' => cardBank,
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

    Future<int> write(DatabaseExecutor txn) async {
      final entryId = await txn.insert('journal_entries', {
        'at': (at ?? DateTime.now()).toIso8601String(),
        'type': type,
        'ref': ref,
        'memo': memo,
        'operator': operator,
      });
      for (final l in kept) {
        await txn.insert('journal_lines', {
          'entry_id': entryId,
          'account_code': l['account'],
          'debit': (l['debit'] as num?)?.toDouble() ?? 0,
          'credit': (l['credit'] as num?)?.toDouble() ?? 0,
        });
      }
      return entryId;
    }

    if (executor != null) return write(executor);
    return (await _db).transaction(write);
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
  }) async {
    final vat = _vatOf(total);
    final net = total - vat;

    final lines = <Map<String, dynamic>>[];
    if (channel == 'loan') {
      final paid = cashNow.clamp(0, total).toDouble();
      lines.add({'account': cash, 'debit': paid});
      lines.add({'account': receivable, 'debit': total - paid});
    } else if (channel == 'split' && tenders != null) {
      // Each tender lands in its own account (part cash, part card, ...).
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
  }) async {
    final vat = _vatOf(refundTotal);
    final net = refundTotal - vat;
    await post(
      type: 'return',
      ref: creditNo,
      memo: '$channel refund',
      operator: operator,
      at: at,
      lines: [
        // Revenue side unwound; money paid back out.
        {'account': salesRevenue, 'debit': net},
        {'account': vatPayable, 'debit': vat},
        {'account': channelAccount(channel), 'credit': refundTotal},
        // Cost side unwound; goods back on the shelf.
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
  }) async {
    await post(
      type: 'loan_payment',
      ref: ref,
      memo: 'loan repayment',
      operator: operator,
      at: at,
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
  }) async {
    await post(
      type: 'expense',
      ref: memo,
      memo: memo,
      operator: operator,
      at: at,
      lines: [
        {'account': operatingExpense, 'debit': amount},
        {'account': cash, 'credit': amount},
      ],
    );
  }

  /// Stock received into the shop: inventory rises, paid out of cash. Keeps the
  /// Inventory account funded so cost-of-sales draws against a real balance.
  static Future<void> postStockPurchase({
    required double value,
    required String memo,
    required String operator,
    DateTime? at,
  }) async {
    await post(
      type: 'purchase',
      ref: memo,
      memo: memo,
      operator: operator,
      at: at,
      lines: [
        {'account': inventory, 'debit': value},
        {'account': cash, 'credit': value},
      ],
    );
  }

  /// VAT carved out of a tax-inclusive amount, or zero when tax is off.
  static double _vatOf(double inclusiveTotal) {
    // A rate of zero means tax is off. The products this came from checked a
    // separate `taxEnabled` flag as well; collapsing the two removes a state
    // where tax is "enabled" at 0% and the books disagree about whether a VAT
    // line should exist.
    final rate = _vatRate?.call() ?? 0;
    if (rate <= 0) return 0;
    final r = rate / 100.0;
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
    final d = await _db;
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
    double bal(String code) =>
        tb.firstWhere((b) => b.code == code,
            orElse: () => LedgerBalance.empty(code)).balance;
    final revenue = bal(salesRevenue);
    final cogs = bal(costOfSales);
    final expenses = bal(operatingExpense);
    final vat = bal(vatPayable);
    return ProfitAndLoss(
      revenue: revenue,
      costOfSales: cogs,
      expenses: expenses,
      vatCollected: vat,
    );
  }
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

  factory LedgerBalance.empty(String code) =>
      LedgerBalance(code: code, name: code, kind: 'asset', debit: 0, credit: 0, balance: 0);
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
