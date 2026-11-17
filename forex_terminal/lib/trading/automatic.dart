import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common/sqlite_api.dart';
import '../brokers/broker.dart';
import '../brokers/deriv_broker.dart';
import 'desk.dart';
import 'scalping.dart';

/// Explicitly started, one-position, account-bound executor. Never auto-resumes.
class AutomaticTrader extends ChangeNotifier {
  AutomaticTrader({required this.desk, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final TradingDesk desk;
  final DateTime Function() clock;
  static AutomaticTrader? _instance;
  static AutomaticTrader get instance =>
      _instance ??= AutomaticTrader(desk: TradingDesk.instance);
  static void stopCurrent() {
    _instance?.stop();
  }

  bool running = false, busy = false;
  bool _starting = false;
  String status = 'Stopped. No automatic orders will be sent.';
  String symbol = 'frxEURUSD';
  ScalpStrategy strategy = ScalpStrategy.trendCross;
  double stake = 1;
  String? _accountKey;
  Timer? _timer;
  int _generation = 0;
  Map<String, dynamic> _state = {};
  String get key =>
      '${desk.broker.name}:${desk.account?.accountId}:${desk.account?.isDemo}';
  Future<void> _save() async {
    final d = await desk.db.db;
    await d.insert('auto_runs', {
      'account_key': _accountKey,
      'body': jsonEncode(_state),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  void stop([
    String reason = 'Stopped. Open contracts still settle at Deriv.',
  ]) {
    running = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    status = reason;
    notifyListeners();
  }

  Future<String?> start({
    required String instrument,
    required ScalpStrategy setup,
    required double amount,
    bool liveConfirmed = false,
    bool schedule = true,
  }) async {
    if (_starting || busy) {
      return 'Wait for the current broker request to finish.';
    }
    _starting = true;
    try {
      return await _start(
        instrument: instrument,
        setup: setup,
        amount: amount,
        liveConfirmed: liveConfirmed,
        schedule: schedule,
      );
    } finally {
      _starting = false;
    }
  }

  Future<String?> _start({
    required String instrument,
    required ScalpStrategy setup,
    required double amount,
    bool liveConfirmed = false,
    bool schedule = true,
  }) async {
    if (busy) return 'Wait for the current broker request to finish.';
    stop();
    final generation = _generation;
    final a = desk.account;
    if (a == null || !desk.broker.isConnected || desk.broker is! DerivBroker) {
      return 'Connect a Deriv trading account first.';
    }
    if (!amount.isFinite || amount <= 0) return 'Enter a positive stake.';
    if (!['frxEURUSD', 'frxGBPUSD'].contains(instrument)) {
      return 'Only EUR/USD and GBP/USD are enabled in this research version.';
    }
    if (!a.isDemo) {
      if (!liveConfirmed) return 'Explicit LIVE confirmation is required.';
      if (!await desk.isLiveArmed) {
        return 'Live trading must first be armed under Risk.';
      }
      final record = await desk.db.trackRecord(
        demo: true,
        last: 200,
        verifiedOnly: true,
        currency: a.currency,
      );
      if (record.trades < 200 || record.net <= 0) {
        return 'Live automation requires 200 broker-verified demo trades profitable overall. This is a software gate, not proof of future returns.';
      }
    }
    _accountKey = key;
    symbol = instrument;
    strategy = setup;
    stake = amount;
    final rows = await (await desk.db.db).query(
      'auto_runs',
      where: 'account_key = ?',
      whereArgs: [_accountKey],
    );
    _state = rows.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(rows.first['body'] as String) as Map<String, dynamic>;
    if (_state['uncertain'] == true) {
      return 'A previous order has an uncertain result. Reconcile it with Deriv before restarting.';
    }
    try {
      await desk.synchronize();
      final priced = await desk.quote(
        OrderRequest(symbol: symbol, side: Side.buy, size: stake),
      );
      if (priced.quote == null) {
        return priced.refusal ?? 'Broker quote unavailable.';
      }
    } catch (e) {
      return 'Preflight failed: $e';
    }
    if (generation != _generation) return 'Start cancelled.';
    if (key != _accountKey) return 'Account changed during preflight.';
    running = true;
    status =
        'Monitoring completed 1-minute candles. Five-minute contracts; maximum one open position.';
    notifyListeners();
    if (schedule) {
      _timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(step()),
      );
    }
    return null;
  }

  Future<void> step() async {
    if (!running || busy) return;
    busy = true;
    final generation = _generation;
    try {
      if (key != _accountKey || !desk.broker.isConnected) {
        stop('Account changed or disconnected. Start again explicitly.');
        return;
      }
      await desk.synchronize();
      if (!running || generation != _generation) return;
      final prior = _state['contract'] as String?;
      if (prior != null) {
        if (!await desk.db.hasTrade(prior)) {
          status = 'Waiting for contract $prior to settle and reconcile.';
          return;
        }
        _state.remove('contract');
        await _save();
      }
      if (await desk.db.openPositionCount() > 0) {
        status = 'Waiting: an account position is already open.';
        return;
      }
      final now = clock().toUtc(),
          day = clock().toIso8601String().substring(0, 10);
      if (_state['day'] != day) {
        _state.addAll({
          'day': day,
          'dayBalance':
              desk.account!.balance -
              await desk.db.realisedToday(
                demo: desk.account!.isDemo,
                accountKey: desk.accountKey,
              ),
          'orders': 0,
        });
        await _save();
      }
      if ((_state['orders'] as num? ?? 0) >= 20) {
        stop('Daily automatic order limit (20) reached.');
        return;
      }
      final pnl = await desk.db.realisedToday(
        demo: desk.account!.isDemo,
        accountKey: desk.accountKey,
      );
      final budget = (_state['dayBalance'] as num).toDouble() * .02 + pnl;
      if (stake > budget) {
        stop('The remaining 2% daily loss budget cannot cover another stake.');
        return;
      }
      if (now.second > 10) return;
      final broker = desk.broker as DerivBroker;
      final bars = (await broker.candles(symbol, Granularity.m1, count: 300))
          .where(
            (b) => !b.at.toUtc().add(const Duration(minutes: 1)).isAfter(now),
          )
          .toList();
      if (bars.length < 204) {
        status = 'Waiting for at least 204 completed candles.';
        return;
      }
      final last = bars.last.at.toUtc();
      if (now.difference(last).inSeconds < 60 ||
          now.difference(last).inSeconds > 70) {
        status = 'Waiting for fresh market data.';
        return;
      }
      for (var i = 1; i < bars.length; i++) {
        if (bars[i].at.difference(bars[i - 1].at).inSeconds != 60) {
          status = 'History has gaps; waiting for contiguous candles.';
          return;
        }
      }
      final barId = last.millisecondsSinceEpoch;
      if (_state['lastBar'] == barId) return;
      _state['lastBar'] = barId;
      await _save();
      final signal = scalpSignal(bars.map((b) => b.close).toList(), strategy);
      if (signal == 0) {
        status = 'No entry condition on the latest closed candle.';
        return;
      }
      final tick = await broker.lastPrice(symbol);
      final current = clock().toUtc();
      if (tick == null ||
          current.difference(tick.at.toUtc()).inSeconds < 0 ||
          current.difference(tick.at.toUtc()).inSeconds > 10) {
        status = 'Signal skipped: stale tick.';
        return;
      }
      var request = OrderRequest(
        symbol: symbol,
        side: signal > 0 ? Side.buy : Side.sell,
        size: stake,
      );
      final priced = await desk.quote(request);
      final q = priced.quote;
      if (q == null) {
        stop(priced.refusal ?? 'Quote refused.');
        return;
      }
      if (!q.stake.isFinite ||
          q.stake > stake + 1e-9 ||
          q.payout == null ||
          !q.payout!.isFinite ||
          q.payout! <= q.stake) {
        stop('No valid fixed-payout quote.');
        return;
      }
      if (!running || generation != _generation || key != _accountKey) return;
      if (clock()
              .toUtc()
              .difference(last.add(const Duration(minutes: 1)))
              .inSeconds >
          10) {
        status = 'Signal expired while obtaining a quote.';
        return;
      }
      // Persist BEFORE sending. A crash or lost buy reply never auto-retries.
      _state['uncertain'] = true;
      await _save();
      request = request.withMinPayout(q.payout);
      final ack = await desk.place(request);
      if (!ack.accepted) {
        if (!ack.uncertain) {
          _state['uncertain'] = false;
          await _save();
        }
        stop('Order stopped: ${ack.error}');
        return;
      }
      _state['contract'] = ack.positionId;
      _state['uncertain'] = false;
      _state['orders'] = (_state['orders'] as num? ?? 0) + 1;
      await _save();
      status =
          'Automatic ${request.side.label} accepted: ${ack.positionId}. Waiting for settlement.';
    } catch (e) {
      stop('Automation paused: $e');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
