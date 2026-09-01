import 'package:postgres/postgres.dart';

import '../config/app_branding.dart';
import 'cloud_api.dart' show BooksSummary, BooksAccount;

/// Reads the pharmacy's live data straight from the client's own Neon Postgres
/// — the same database every branch's till mirrors to. Read-only. The
/// connection string in [AppBranding.neonUrl] is the access secret.
///
/// [branchFilter] scopes every read to one branch, or aggregates all branches
/// when null (the owner's "All branches" view).
class NeonApi {
  NeonApi._();
  static final NeonApi instance = NeonApi._();

  /// null = all branches; otherwise a branch id.
  static String? branchFilter;

  Connection? _conn;

  Future<Connection> _open() async {
    final existing = _conn;
    if (existing != null && existing.isOpen) return existing;
    final uri = Uri.parse(AppBranding.neonUrl.trim());
    final ui = uri.userInfo.split(':');
    final conn = await Connection.open(
      Endpoint(
        host: uri.host,
        port: uri.hasPort ? uri.port : 5432,
        database: uri.pathSegments.isNotEmpty ? uri.pathSegments.first : 'neondb',
        username: ui.isNotEmpty ? Uri.decodeComponent(ui[0]) : null,
        password: ui.length > 1 ? Uri.decodeComponent(ui[1]) : null,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.require),
    );
    _conn = conn;
    return conn;
  }

  Future<void> close() async {
    await _conn?.close();
    _conn = null;
  }

  Future<String?> test() async {
    if (AppBranding.neonUrl.trim().isEmpty) return 'Paste your Neon database URL';
    try {
      final c = await _open();
      await c.execute('SELECT 1');
      return null;
    } catch (e) {
      return e.toString().replaceAll('Exception: ', '');
    }
  }

  /// The branches that have synced, most recently named first.
  Future<List<({String id, String name})>> branches() async {
    final c = await _open();
    try {
      final r = await c.execute('SELECT branch_id, name FROM branches ORDER BY name');
      return [
        for (final row in r)
          (id: row[0] as String, name: (row[1] as String?) ?? row[0] as String)
      ];
    } catch (_) {
      // No branches table yet (nothing synced) — treat as no branches.
      return const [];
    }
  }

  // A branch condition appended to a query, plus its parameter.
  String _and() => branchFilter == null ? '' : ' AND branch = @b';
  String _where() => branchFilter == null ? '' : ' WHERE branch = @b';
  Map<String, dynamic> _p([Map<String, dynamic> base = const {}]) =>
      {...base, if (branchFilter != null) 'b': branchFilter};

  Future<double> _num(Connection c, String sql,
      [Map<String, dynamic> p = const {}]) async {
    final r = p.isEmpty
        ? await c.execute(sql)
        : await c.execute(Sql.named(sql), parameters: p);
    final v = r.first.first;
    return v == null ? 0 : (v as num).toDouble();
  }

  /// The live Home overview — scoped to the selected branch or all branches.
  Future<Map<String, dynamic>> overview() async {
    final c = await _open();
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day).toIso8601String();
    final week = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1))
        .toIso8601String();
    final month = DateTime(now.year, now.month).toIso8601String();

    return {
      'salesToday': await _num(
          c,
          'SELECT COALESCE(SUM(total),0) FROM sales WHERE at >= @d${_and()}',
          _p({'d': day})),
      'salesWeek': await _num(
          c,
          'SELECT COALESCE(SUM(total),0) FROM sales WHERE at >= @d${_and()}',
          _p({'d': week})),
      'loansOutstanding': await _num(
          c,
          "SELECT COALESCE(SUM(balance),0) FROM loans WHERE status = 'open'${_and()}",
          _p()),
      'lowStock': await _num(
          c,
          'SELECT COUNT(*) FROM products WHERE active = 1 AND stock_count <= low_stock_threshold${_and()}',
          _p()),
      'expensesMonth': await _num(
          c,
          'SELECT COALESCE(SUM(amount),0) FROM expenses WHERE at >= @d${_and()}',
          _p({'d': month})),
      'onShift': await _num(
          c,
          'SELECT COUNT(*) FROM shifts WHERE logout_at IS NULL${_and()}',
          _p()),
    };
  }

  /// One records table, scoped to the selected branch (or all). The branch is
  /// shown as the first column so an "all branches" view stays legible.
  Future<List<Map<String, dynamic>>> list(String source) async {
    final c = await _open();
    final cols = switch (source.split('/').last) {
      'sales' =>
        'branch, receipt_no, at, operator, channel, pay_method, discount, total',
      'inventory' =>
        'branch, name, category, stock_count, retail_price, buying_cost, '
            'batch_no, expiry_date, supplier',
      'loans' =>
        'branch, customer_name, contact, cash_paid, balance, status, pledged_date',
      'expenses' => 'branch, description, category, amount, operator, at',
      'shifts' => 'branch, username, login_at, logout_at',
      'audit' => 'branch, at, operator, action, details',
      _ => null,
    };
    if (cols == null) return const [];
    final table = switch (source.split('/').last) {
      'inventory' => 'products',
      'audit' => 'audit_log',
      final s => s,
    };
    final order = switch (source.split('/').last) {
      'inventory' => 'name',
      'shifts' => 'login_at DESC',
      _ => 'at DESC',
    };
    final sql = 'SELECT $cols FROM $table${_where()} ORDER BY $order LIMIT 500';
    final r = branchFilter == null
        ? await c.execute(sql)
        : await c.execute(Sql.named(sql), parameters: _p());
    return [for (final row in r) row.toColumnMap()];
  }

  /// The books — computed from the mirrored journal, scoped to one branch or
  /// summed across all branches.
  Future<BooksSummary> books() async {
    final c = await _open();
    final join = branchFilter == null
        ? 'LEFT JOIN journal_lines l ON l.account_code = a.code'
        : 'LEFT JOIN journal_lines l ON l.account_code = a.code AND l.branch = @b';
    final sql = '''
      SELECT a.code, a.name, a.kind,
             COALESCE(SUM(l.debit),0)  AS debit,
             COALESCE(SUM(l.credit),0) AS credit
      FROM (SELECT DISTINCT code, name, kind FROM accounts) a
      $join
      GROUP BY a.code, a.name, a.kind
      ORDER BY a.code''';
    final rows = branchFilter == null
        ? await c.execute(sql)
        : await c.execute(Sql.named(sql), parameters: _p());

    const debitNormal = {'asset', 'expense'};
    final trial = <BooksAccount>[];
    final balByCode = <String, double>{};
    for (final row in rows) {
      final m = row.toColumnMap();
      final kind = m['kind'] as String;
      final debit = (m['debit'] as num).toDouble();
      final credit = (m['credit'] as num).toDouble();
      final balance =
          debitNormal.contains(kind) ? debit - credit : credit - debit;
      balByCode[m['code'] as String] = balance;
      trial.add(BooksAccount(
        code: m['code'] as String,
        name: m['name'] as String,
        kind: kind,
        debit: debit,
        credit: credit,
        balance: balance,
      ));
    }
    double bal(String code) => balByCode[code] ?? 0;

    return BooksSummary(
      revenue: bal('4000'),
      costOfSales: bal('5000'),
      expenses: bal('6000'),
      vatCollected: bal('2000'),
      receivables: bal('1100'),
      // Cash on hand plus mobile money, matching the portal. These two readers
      // disagreed - this one counted 1000 alone - so the same company saw a
      // different cash figure depending which app they opened.
      cash: bal('1000') + bal('1010'),
      trialBalance: trial,
    );
  }
}
