// Prove the terminal against a real Deriv account.
//
//   cd forex_terminal
//   flutter test tool/broker_check.dart
//
// Credentials come from forex_terminal/.env (see .env.example), or from
// environment variables of the same names, which win. The token is read and
// never printed, never logged, and never written to the database.
//
// A developer tool, not shipped code: printing is how it reports, and it is
// run under `flutter test` for the same reason tool/seed_demo.dart is — it
// needs Flutter's bindings for sqflite and the shared ledger.
//
// **It goes through TradingDesk, not straight at the socket.** A script that
// placed its own order would prove Deriv works and prove nothing about the
// product. This one connects, arms, places and closes exactly as the terminal
// does, so what it exercises is the shipping path: the risk limits, the
// orders table, the trades table, the ledger postings and the audit trail.
//
// With DERIV_TRADE unset it is entirely read-only.
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/deriv_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Deriv will not sell a contract back the instant it is bought, so the check
/// waits before trying and then tries again a few times rather than reporting
/// a refusal that only meant "not yet".
const _settleWait = Duration(seconds: 20);
const _closeAttempts = 6;
const _betweenCloseAttempts = Duration(seconds: 15);

/// Deriv's usual floor in USD, used only when `contracts_for` does not state
/// one. If it is wrong the broker says so, and its own words are printed.
const _fallbackStake = 0.35;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  TheyeStorage.configure('ForexTerminal');
  Ledger.configure(
    database: () => ForexDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  test('broker check', () async {
    final env = _Env.load();
    final appId = env['DERIV_APP_ID'];
    final token = env['DERIV_TOKEN'];

    if (appId == null || token == null) {
      _noCredentials(env);
      return;
    }

    final symbol = env['DERIV_SYMBOL'] ?? 'frxEURUSD';
    print('THEYE Forex Terminal — broker check');
    print('symbol      : $symbol');
    print('app id      : $appId');
    // The one line about the token, and the only one there will ever be.
    print('token       : set, ${token.length} characters, not printed');
    print('database    : ${(await ForexDatabase.instance.db).path}');
    print('');

    Session.instance
      ..staffId = 0
      ..username = 'broker-check'
      ..role = 'manager';

    final broker = DerivBroker();
    final desk = TradingDesk(broker: broker);
    TradingDesk.use(desk);

    try {
      final snapshot = await _stageA(desk, broker, symbol, appId, token);
      if (snapshot == null) return;
      await _stageB(desk, broker, env, snapshot, symbol);
    } finally {
      await desk.disconnect();
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}

// --------------------------------------------------------------- stage A

/// Everything that can be learned without spending anything.
Future<AccountSnapshot?> _stageA(
  TradingDesk desk,
  DerivBroker broker,
  String symbol,
  String appId,
  String token,
) async {
  _heading('STAGE A — read only');

  final AccountSnapshot snapshot;
  try {
    snapshot = await desk.connect(
      BrokerCredentials(appId: appId, token: token, label: 'broker-check'),
    );
  } on BrokerException catch (e) {
    print('authorize   : REFUSED — $e');
    print('');
    print('Nothing else can be checked without an authorised account.');
    print('A token is scoped to one account and expires; check that it is');
    print('a Read + Trade token and that the app id belongs to you.');
    return null;
  }

  print('account     : ${snapshot.accountId}');
  print(
    'kind        : ${snapshot.isDemo ? 'PRACTICE (virtual money)' : 'REAL MONEY'}',
  );
  print(
    'balance     : ${snapshot.balance.toStringAsFixed(2)} ${snapshot.currency}',
  );
  print('');

  // 1. The offering. The anonymous app id answers with an empty list, so this
  //    is what says whether the app id is really registered.
  var forex = 0;
  try {
    final all = await broker.instruments();
    final fx = all.where((i) => i.market == 'forex').toList();
    forex = fx.length;
    print('symbols     : ${all.length} tradeable, $forex of them forex');
    for (final i in fx.take(8)) {
      print('              ${i.symbol}  ${i.displayName}');
    }
    if (all.isEmpty) {
      print('              (empty — the app id exposes no offering)');
    }
  } on BrokerException catch (e) {
    print('symbols     : REFUSED — $e');
  }
  print('');

  // 2. The question the whole product hangs on: is what Deriv sells here a
  //    position with a size, or a contract with a duration?
  var minStake = _fallbackStake;
  var minStakeKnown = false;
  try {
    final contracts = await broker.contractsFor(symbol);
    print('contracts   : ${contracts.length} on $symbol');
    final seen = <String>{};
    for (final c in contracts) {
      final type = '${c['contract_type']}';
      if (!seen.add('$type${c['contract_category']}')) continue;
      // Deriv sends some of this field's neighbours as strings, so it is
      // read defensively rather than cast -- a check that crashed on the
      // shape of an answer would be the least useful failure possible.
      final stake = _asDouble(c['min_stake']);
      if (stake != null && (!minStakeKnown || stake < minStake)) {
        minStake = stake;
        minStakeKnown = true;
      }
      print(
        '              $type  '
        '${c['contract_category_display'] ?? c['contract_category']}  '
        'duration ${c['min_contract_duration']}–${c['max_contract_duration']}'
        '${stake == null ? '' : '  min stake $stake'}',
      );
    }
    print('');
    print(
      'What this list is made of is the answer: these are CONTRACTS with a',
    );
    print(
      'duration, not spot-FX lots. Buying CALL is not being long EUR/USD in',
    );
    print('the sense an MT5 trader means, and the size above is a stake.');
  } on BrokerException catch (e) {
    print('contracts   : REFUSED — $e');
  }
  print('');

  // 3. History, which works with no token at all, and streaming, which does
  //    not. The product falls back from one to the other silently, so this is
  //    the only place the difference is visible.
  try {
    final bars = await broker.candles(symbol, Granularity.m5, count: 20);
    final last = bars.isEmpty ? null : bars.last;
    print(
      'candles     : ${bars.length} five-minute bars'
      '${last == null ? '' : ', last ${last.at.toIso8601String()} '
                'o ${last.open} h ${last.high} l ${last.low} c ${last.close}'}',
    );
  } on BrokerException catch (e) {
    print('candles     : REFUSED — $e');
  }

  try {
    final ticks = await broker
        .ticks(symbol)
        .take(3)
        .toList()
        .timeout(const Duration(seconds: 30));
    print('ticks       : ${ticks.length} received');
    for (final t in ticks) {
      print('              ${t.at.toIso8601String()}  ${t.quote}');
    }
  } on TimeoutException {
    print('ticks       : none in 30 seconds');
  } catch (e) {
    print('ticks       : REFUSED — $e');
    print('              (the product falls back to polling history)');
  }
  print('');

  try {
    final open = await broker.refreshPositions();
    print('portfolio   : ${open.length} open');
    for (final p in open) {
      print(
        '              ${p.brokerId}  ${p.side.label} ${p.size} ${p.symbol}'
        '  opened ${p.openedAt.toIso8601String()}',
      );
    }
  } on BrokerException catch (e) {
    print('portfolio   : REFUSED — $e');
  }

  print('');
  print(
    'verdict     : reachable, ${forex > 0 ? '$forex forex symbols' : 'no forex offering'}, '
    'min stake ${minStakeKnown ? minStake : '$_fallbackStake (assumed)'}',
  );
  return snapshot;
}

// --------------------------------------------------------------- stage B

/// One real order, gated three ways.
Future<void> _stageB(
  TradingDesk desk,
  DerivBroker broker,
  _Env env,
  AccountSnapshot snapshot,
  String symbol,
) async {
  _heading('STAGE B — one order');

  if (!_isYes(env['DERIV_TRADE'])) {
    print('skipped: DERIV_TRADE is not set. Nothing was placed.');
    return;
  }
  if (env['DERIV_CONFIRM_ACCOUNT'] != snapshot.accountId) {
    print('refused: DERIV_CONFIRM_ACCOUNT does not match the account this');
    print('token authorised. Set it to exactly: ${snapshot.accountId}');
    return;
  }
  if (!snapshot.isDemo && !_isYes(env['DERIV_REAL_MONEY'])) {
    print('refused: ${snapshot.accountId} is a REAL MONEY account and');
    print('DERIV_REAL_MONEY is not set to yes.');
    return;
  }

  final db = ForexDatabase.instance;
  final stake = double.tryParse(env['DERIV_STAKE'] ?? '') ?? _fallbackStake;
  final limitsBefore = await db.limits();
  print('stake       : $stake ${snapshot.currency}');
  print(
    'limits      : max size ${limitsBefore.maxPositionSize}, '
    'max open ${limitsBefore.maxOpenPositions}, '
    'daily loss cap ${limitsBefore.dailyLossCap}, '
    'live armed ${limitsBefore.liveArmed}, '
    'stake ${limitsBefore.maxStakePct}% of balance, '
    'practice trades before live ${limitsBefore.minDemoTrades}',
  );

  // Arm live exactly as the Risk screen does, and put it back afterwards.
  // A check that left a real account armed would be a check that changed the
  // thing it was measuring.
  if (!snapshot.isDemo && !limitsBefore.liveArmed) {
    await db.saveLimits(
      limitsBefore.copyWith(liveArmed: true),
      operator: 'broker-check',
    );
    print('live        : ARMED for this run');
  }

  final cashBefore = await _cash();
  print('cash a/c    : ${cashBefore.toStringAsFixed(2)} before');
  print('');

  try {
    final ack = await desk.place(
      OrderRequest(symbol: symbol, side: Side.buy, size: stake),
    );
    if (!ack.accepted) {
      print('place       : REFUSED — ${ack.error}');
      print('');
      print('That refusal is itself the product working if it came from the');
      print('desk; if it came from Deriv the message above is Deriv\'s own.');
      return;
    }
    print('place       : filled, contract ${ack.positionId} at ${ack.price}');

    final open = await broker.refreshPositions();
    print('portfolio   : ${open.length} open after the buy');
    for (final p in open) {
      print('              ${p.brokerId} ${p.symbol} cost ${p.entry}');
    }

    print('waiting     : ${_settleWait.inSeconds}s before selling it back');
    await Future<void>.delayed(_settleWait);

    OrderAck? closed;
    for (var attempt = 1; attempt <= _closeAttempts; attempt++) {
      final result = await desk.close(ack.positionId!);
      if (result.accepted) {
        closed = result;
        break;
      }
      print('close $attempt/$_closeAttempts : refused — ${result.error}');
      if (attempt < _closeAttempts) {
        await Future<void>.delayed(_betweenCloseAttempts);
      }
    }

    if (closed == null) {
      print('');
      print('The contract could not be sold back and is still open. It will');
      print('settle at expiry. Nothing is in the journal for it, because the');
      print('desk only files a trade when it closes one — run the check again');
      print('after expiry, or close it in the terminal.');
      return;
    }

    print(
      'close       : sold for ${closed.price}, '
      'realised ${closed.realised ?? '(broker did not say)'}',
    );
    print('');
    await _showBooks(ack.positionId!, cashBefore);
  } finally {
    final now = await db.limits();
    if (now.liveArmed && !limitsBefore.liveArmed) {
      await db.saveLimits(
        now.copyWith(liveArmed: false),
        operator: 'broker-check',
      );
      print('');
      print('live        : disarmed again');
    }
  }
}

/// What the run left behind, read back out of the database rather than
/// asserted from what was sent. This is the actual proof.
Future<void> _showBooks(String contractId, double cashBefore) async {
  final d = await ForexDatabase.instance.db;
  _heading('WHAT IS IN THE BOOKS');

  final orders = await d.query('orders', orderBy: 'id DESC', limit: 1);
  for (final o in orders) {
    print(
      'order       : ${o['side']} ${o['size']} ${o['symbol']}  '
      '${o['status']}  at ${o['fill_price'] ?? '—'}  '
      '${o['is_demo'] == 1 ? 'practice' : 'LIVE'}',
    );
  }

  final trades = await d.query(
    'trades',
    where: 'broker_id = ?',
    whereArgs: [contractId],
  );
  if (trades.isEmpty) {
    print('trade       : NONE — the close did not reach the journal');
  }
  for (final t in trades) {
    print(
      'trade       : ${t['side']} ${t['size']} ${t['symbol']}  '
      'in ${t['entry']} out ${t['exit']}  '
      'gross ${t['gross']} net ${t['net']} ${t['currency']}  '
      '${t['is_demo'] == 1 ? 'practice, not posted' : 'LIVE, posted'}',
    );
  }

  final entries = await d.query(
    'journal_entries',
    where: 'ref = ?',
    whereArgs: [contractId],
  );
  if (entries.isEmpty) {
    print('journal     : no entry (practice money is deliberately not posted)');
  }
  for (final e in entries) {
    print('journal     : entry ${e['id']} ${e['type']} — ${e['memo']}');
    final lines = await d.query(
      'journal_lines',
      where: 'entry_id = ?',
      whereArgs: [e['id']],
    );
    for (final l in lines) {
      print(
        '              ${l['account_code']}  '
        'dr ${l['debit']}  cr ${l['credit']}',
      );
    }
  }

  final cashAfter = await _cash();
  print(
    'cash a/c    : ${cashBefore.toStringAsFixed(2)} → '
    '${cashAfter.toStringAsFixed(2)}  '
    '(${(cashAfter - cashBefore).toStringAsFixed(2)})',
  );

  final audit = await d.query('audit_log', orderBy: 'id DESC', limit: 6);
  print('audit       :');
  for (final a in audit.reversed) {
    print('              ${a['action']}  ${a['details']}');
  }
}

/// The cash line of the trial balance, which is what a trade moves.
Future<double> _cash() async {
  final tb = await Ledger.trialBalance();
  for (final b in tb) {
    if (b.code == Ledger.cash) return b.balance;
  }
  return 0;
}

// ----------------------------------------------------------------- helpers

void _heading(String what) {
  print('');
  print('=' * 66);
  print(what);
  print('=' * 66);
}

/// Numbers off the wire, which arrive as numbers, as strings, or not at all.
double? _asDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

bool _isYes(String? v) {
  final s = v?.trim().toLowerCase();
  return s == '1' || s == 'y' || s == 'yes' || s == 'true';
}

void _noCredentials(_Env env) {
  print('No Deriv credentials, so nothing was checked.');
  print('');
  print('  cp forex_terminal/.env.example forex_terminal/.env');
  print('  # fill in DERIV_APP_ID and DERIV_TOKEN');
  print('  cd forex_terminal && flutter test tool/broker_check.dart');
  print('');
  print('Looked in: ${env.source ?? 'no .env file found'}');
  print('An app id comes free from developers.deriv.com; a token from');
  print('app.deriv.com → Settings → API token, with Read and Trade scope.');
  print('');
  print('.env is git-ignored. Do not paste the token anywhere else.');
}

/// A `.env` file, with real environment variables winning over it.
class _Env {
  _Env(this._values, this.source);

  final Map<String, String> _values;

  /// Which file this came from, so a run that found nothing can say where it
  /// looked instead of just failing.
  final String? source;

  static _Env load() {
    // Run from the package or from the repository root; both are normal.
    for (final candidate in ['.env', 'forex_terminal/.env']) {
      final file = File(candidate);
      if (!file.existsSync()) continue;
      final values = <String, String>{};
      for (final raw in file.readAsLinesSync()) {
        final line = raw.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        final split = line.indexOf('=');
        if (split <= 0) continue;
        var value = line.substring(split + 1).trim();
        if (value.length > 1 &&
            ((value.startsWith('"') && value.endsWith('"')) ||
                (value.startsWith("'") && value.endsWith("'")))) {
          value = value.substring(1, value.length - 1);
        }
        values[line.substring(0, split).trim()] = value;
      }
      return _Env(values, file.absolute.path);
    }
    return _Env(const {}, null);
  }

  String? operator [](String key) {
    final fromShell = Platform.environment[key]?.trim();
    if (fromShell != null && fromShell.isNotEmpty) return fromShell;
    final fromFile = _values[key]?.trim();
    return (fromFile == null || fromFile.isEmpty) ? null : fromFile;
  }
}
