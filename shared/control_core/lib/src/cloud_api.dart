import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_branding.dart';

/// Client for the per-company cloud portal. In online/both mode the main POS
/// syncs its tables to the client's own Neon database (never Supabase); this
/// app reads them through the portal's /api/control/* endpoints using the
/// client token stored at sign-in.
class CloudApi {
  CloudApi._();
  static final CloudApi instance = CloudApi._();

  /// Which branch every read is scoped to, or null for all of them — the
  /// owner's view.
  ///
  /// This used to live on `NeonApi`, which opened the client's Postgres
  /// straight from the phone with a connection string kept in
  /// SharedPreferences. That string embeds a password that can read **and
  /// write** the whole cloud database; the app only ever read, by convention.
  /// The filter moved here with the rest of it, and the phone no longer holds
  /// a database credential at all.
  static String? branchFilter;

  /// Appends the branch to a portal path, when one is selected.
  String _scoped(String path) => branchFilter == null
      ? path
      : '$path${path.contains('?') ? '&' : '?'}branch='
          '${Uri.encodeQueryComponent(branchFilter!)}';

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (AppBranding.clientToken.isNotEmpty)
          'Authorization': 'Bearer ${AppBranding.clientToken}',
      };

  Uri _u(String path) => Uri.parse('${AppBranding.serverUrl}$path');

  /// Sign in with the manager credentials created in the main app.
  Future<(bool, String)> login(String username, String password) async {
    try {
      final res = await http
          .post(_u('/api/control/login'),
              headers: _headers,
              body: jsonEncode({'username': username, 'password': password}))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        await AppBranding.save(
            token: j['token'] as String?, name: j['companyName'] as String?);
        return (true, 'ok');
      }
      return (false, 'Login rejected (${res.statusCode})');
    } catch (e) {
      return (
        false,
        'Could not reach the cloud portal. Check the server URL and your '
            'internet connection.'
      );
    }
  }

  /// Generic list fetch; every records tab reads its rows through this.
  Future<List<Map<String, dynamic>>> list(String path) async {
    final res = await http
        .get(_u(_scoped(path)), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_error(res.statusCode));
    }
    final body = jsonDecode(res.body);
    final rows = body is List ? body : (body['rows'] ?? body['data'] ?? []);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// The live figures the Home tab auto-refreshes.
  ///
  /// Which keys come back depends on the product: the portal omits a metric
  /// whose table the company has not got, so a school is not told how much
  /// stock is low and a produce yard is not told what it took today. Read
  /// defensively — `s['lowStock'] ?? 0` — and expect absence, not nought.
  Future<Map<String, dynamic>> summary() async {
    final res = await http
        .get(_u(_scoped('/api/control/summary')), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_error(res.statusCode));
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Which features this company's tills may use.
  ///
  /// An empty map is a complete answer -- nothing restricted -- and must not
  /// be shown as an error, or a company that has never set a switch looks
  /// broken.
  Future<Map<String, bool>> features() async {
    final res = await http
        .get(_u(_scoped('/api/control/features')), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_error(res.statusCode));
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final raw = (body['features'] as Map?) ?? const {};
    return {
      for (final e in raw.entries) '${e.key}': e.value == true,
    };
  }

  /// Saves them. The tills pick them up on their next sync, which is also why
  /// this cannot promise the change has taken effect yet.
  Future<void> setFeatures(Map<String, bool> switches) async {
    final res = await http
        .post(
          _u(_scoped('/api/control/features')),
          headers: {..._headers, 'content-type': 'application/json'},
          body: jsonEncode({'features': switches}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_error(res.statusCode));
    }
  }

  /// The books: profit & loss, VAT owed, debtors and the trial balance,
  /// computed by the portal from the journal the main POS syncs up.
  ///
  /// Contract — GET /api/control/books returns:
  /// ```json
  /// {
  ///   "revenue": 0, "costOfSales": 0, "expenses": 0,
  ///   "vatCollected": 0, "receivables": 0, "cash": 0,
  ///   "trialBalance": [
  ///     {"code":"1000","name":"Cash on Hand","kind":"asset",
  ///      "debit":0,"credit":0,"balance":0}, ...
  ///   ]
  /// }
  /// ```
  Future<BooksSummary> books() async {
    final res = await http
        .get(_u(_scoped('/api/control/books')), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_error(res.statusCode));
    }
    return BooksSummary.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// The branches that have synced, for the picker.
  ///
  /// Empty before the first push, and empty is a legitimate answer rather than
  /// an error: `branches` is created by CloudSync like every other table.
  Future<List<({String id, String name})>> branches() async {
    try {
      final res = await http
          .get(_u('/api/control/branches'), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return const [];
      final rows = jsonDecode(res.body);
      if (rows is! List) return const [];
      return [
        for (final r in rows.cast<Map<String, dynamic>>())
          (id: '${r['id']}', name: '${r['name'] ?? r['id']}'),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Proves the portal is reachable and the token still works.
  Future<String?> test() async {
    if (AppBranding.serverUrl.trim().isEmpty) {
      return 'Set the portal address first';
    }
    try {
      final res = await http
          .get(_u('/api/control/summary'), headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) return null;
      return _error(res.statusCode);
    } catch (e) {
      return 'Could not reach the cloud portal. Check the server URL and your '
          'internet connection.';
    }
  }

  String _error(int status) => status == 401
      ? 'Session expired — sign in again'
      : 'Server returned $status';
}

/// One account line of the trial balance.
class BooksAccount {
  final String code;
  final String name;
  final String kind;
  final double debit;
  final double credit;
  final double balance;

  const BooksAccount({
    required this.code,
    required this.name,
    required this.kind,
    required this.debit,
    required this.credit,
    required this.balance,
  });

  factory BooksAccount.fromJson(Map<String, dynamic> j) => BooksAccount(
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? ''}',
        debit: _d(j['debit']),
        credit: _d(j['credit']),
        balance: _d(j['balance']),
      );
}

/// The owner's financial picture for the period, mirroring the main app's
/// Ledger reports so the numbers match the till exactly.
class BooksSummary {
  final double revenue; // net of VAT
  final double costOfSales;
  final double expenses;
  final double vatCollected; // VAT owed to URA
  final double receivables; // debtors outstanding
  final double cash;
  final List<BooksAccount> trialBalance;

  const BooksSummary({
    required this.revenue,
    required this.costOfSales,
    required this.expenses,
    required this.vatCollected,
    required this.receivables,
    required this.cash,
    required this.trialBalance,
  });

  double get grossProfit => revenue - costOfSales;
  double get netProfit => grossProfit - expenses;

  factory BooksSummary.fromJson(Map<String, dynamic> j) => BooksSummary(
        revenue: _d(j['revenue']),
        costOfSales: _d(j['costOfSales']),
        expenses: _d(j['expenses']),
        vatCollected: _d(j['vatCollected']),
        receivables: _d(j['receivables']),
        cash: _d(j['cash']),
        trialBalance: ((j['trialBalance'] ?? []) as List)
            .map((e) => BooksAccount.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
