import 'dart:async';

import 'package:flutter/foundation.dart';

import '../brokers/broker.dart';
import '../trading/desk.dart';
import 'stake_rule.dart';
import 'strategy.dart';

/// Where the runner is.
enum RunState {
  idle,
  running,

  /// Buying nothing more, and waiting for the contracts already bought to
  /// end, so the session's figures include them.
  stopping,
}

enum RunEventKind { info, won, lost, stopped }

/// One line of what a strategy did, for the screen.
class RunEvent {
  const RunEvent(this.at, this.kind, this.text);

  final DateTime at;
  final RunEventKind kind;
  final String text;
}

/// One session's figures, from Start to the end.
class SessionStats {
  const SessionStats({
    required this.startedAt,
    required this.nextStake,
    this.trades = 0,
    this.wins = 0,
    this.net = 0,
    this.staked = 0,
    this.perStake = 0,
    this.streak = 0,
    this.longest = 0,
    this.peak = 0,
    this.deepest = 0,
  });

  final DateTime startedAt;
  final int trades;
  final int wins;
  int get losses => trades - wins;
  final double net;

  /// Everything put at risk this session.
  final double staked;

  /// The sum of net / stake: what the same calls would have made at one
  /// unit of stake each. Stake sizing cannot move it, so it says whether the
  /// calls beat the payout, whatever the net says.
  final double perStake;

  /// Losses in a row, now.
  final int streak;
  final int longest;

  /// The session's best net so far. It starts at nothing, which counts.
  final double peak;

  /// The furthest the net has fallen below [peak]: zero or negative.
  final double deepest;

  /// What the next contract will stake.
  final double nextStake;

  double? get winRate => trades == 0 ? null : wins / trades;
  double? get perStakeAverage => trades == 0 ? null : perStake / trades;

  SessionStats after(Settlement s, {required double nextStake}) {
    final won = s.realised > 0;
    final total = cents(net + s.realised);
    final top = total > peak ? total : peak;
    final fall = total - top;
    final run = won ? 0 : streak + 1;
    return SessionStats(
      startedAt: startedAt,
      nextStake: nextStake,
      trades: trades + 1,
      wins: wins + (won ? 1 : 0),
      net: total,
      staked: cents(staked + s.size),
      perStake: s.size > 0 ? perStake + s.realised / s.size : perStake,
      streak: run,
      longest: run > longest ? run : longest,
      peak: top,
      deepest: fall < deepest ? fall : deepest,
    );
  }
}

/// Runs one strategy at a time, and sends every order it makes through the
/// desk.
///
/// **Nothing here can buy what a person could not.** Each order goes to
/// [TradingDesk.place], where the size limit, the share-of-balance cap, the
/// day's loss cap, the pause after a run of losses and the live gate all
/// apply to it exactly as they do to the order ticket. The first time the
/// desk refuses one, the strategy stops and says why. It does not retry: a
/// rule that refused once refuses again, and a strategy hammering at a limit
/// would fill the audit trail with refusals while looking busy.
///
/// **One at a time.** Two strategies sharing one account would share one
/// loss cap and one run of losses, and each would stop the other for
/// reasons that were not its own; the results of neither would mean
/// anything. Switching stops the first before the second starts.
///
/// **It never starts on its own.** Opening the app never resumes a
/// strategy, whatever was running when it closed. Starting one is a person
/// pressing Start, every time.
class StrategyRunner extends ChangeNotifier {
  StrategyRunner({
    TradingDesk? desk,
    DateTime Function()? clock,
    this.barDelay = const Duration(seconds: 2),
  }) : _fixedDesk = desk,
       _now = clock ?? DateTime.now;

  static StrategyRunner? _instance;

  /// The runner this installation is using, on [TradingDesk.instance].
  static StrategyRunner get instance => _instance ??= StrategyRunner();

  final TradingDesk? _fixedDesk;
  final DateTime Function() _now;

  /// How long after a minute ends a bar-close strategy reads it: long enough
  /// for the broker to have closed the bar, short enough that the entry is
  /// the next tick, as in the forward test.
  final Duration barDelay;

  /// The closes a signal is given: as many as the forward test kept.
  static const history = 400;
  static const _bar = Duration(minutes: 1);

  /// A bar that closed longer ago than this is not acted on. It means the
  /// market is shut or the feed is behind, and a signal read late is a
  /// different trade from the one that was tested.
  static const fresh = Duration(seconds: 30);

  /// The most the agreed payout may fall before an order is refused: enough
  /// for the cent a small stake's payout is rounded to, not enough to trade
  /// at a materially worse price than the one confirmed.
  static const payoutSlack = 0.02;

  TradingDesk? _desk;
  RunState _state = RunState.idle;
  StrategySpec? _spec;
  StrategySettings? _settings;
  SessionStats? _stats;
  String? _endedBecause;
  String? _stopWhy;
  double? _payoutFloor;
  final List<RunEvent> _events = [];

  /// Contracts bought and not yet ended: position id to instrument.
  final Map<String, String> _open = {};
  final Map<String, DateTime> _lastBar = {};
  Timer? _timer;
  Completer<void>? _ended;
  bool _disposed = false;

  /// Bumped by every start. A loop that finds a different number has been
  /// replaced, and must not act on anything it was waiting for.
  int _session = 0;

  RunState get state => _state;
  bool get isRunning => _state == RunState.running;
  bool get isIdle => _state == RunState.idle;

  /// The strategy running, or the last one that ran.
  StrategySpec? get spec => _spec;
  StrategySettings? get settings => _settings;
  SessionStats? get stats => _stats;

  /// Why the last session ended. Null while one is running.
  String? get endedBecause => _endedBecause;

  /// Newest first; the last hundred.
  List<RunEvent> get events => List.unmodifiable(_events);

  /// How many contracts are bought and not yet ended.
  int get inFlight => _open.length;

  /// The lowest payout, per unit of stake, an order may be filled at.
  double? get payoutFloor => _payoutFloor;

  /// Completes when the current session has ended.
  Future<void> get ended => _ended?.future ?? Future.value();

  /// Start [spec] with [settings]. Null if it started; otherwise why not.
  ///
  /// [payoutRatio] is the payout per unit of stake the person was shown and
  /// agreed to. When it is given, every order carries it as a minimum, less
  /// [payoutSlack], so a payout that falls stops the strategy rather than
  /// trading at a price nobody confirmed.
  Future<String?> start(
    StrategySpec spec,
    StrategySettings settings, {
    double? payoutRatio,
  }) async {
    if (_state == RunState.running) {
      return '${_spec!.name} is running. Stop it first.';
    }
    final desk =
        _fixedDesk ?? (TradingDesk.isConfigured ? TradingDesk.instance : null);
    final account = desk?.account;
    if (desk == null || account == null) {
      return 'Connect a broker account first.';
    }
    if (settings.symbols.isEmpty) return 'Choose at least one instrument.';
    if (settings.stake.base <= 0) {
      return 'The first stake must be more than nothing.';
    }
    if (_state == RunState.stopping) {
      // Still waiting on the last strategy's contracts. They are not lost:
      // the desk files each one under the strategy that bought it.
      _end(_session, 'Switched to ${spec.name}.');
    }

    final mine = ++_session;
    _desk = desk;
    _spec = spec;
    _settings = settings;
    _payoutFloor = payoutRatio == null ? null : payoutRatio * (1 - payoutSlack);
    _stats = SessionStats(startedAt: _now(), nextStake: settings.stake.base);
    _endedBecause = null;
    _stopWhy = null;
    _open.clear();
    _lastBar.clear();
    _ended = Completer<void>();
    _state = RunState.running;
    desk.addHaltListener(_onHalt);

    final where = settings.symbols.join(', ');
    _log(
      RunEventKind.info,
      'Started ${spec.name}: ${settings.duration.label}, '
      '${settings.stake.raisesAfterLoss ? 'first stake' : 'stake'} '
      '${_money(settings.stake.base)} on $where'
      '${account.isDemo ? ' (practice account).' : ' -- LIVE ACCOUNT.'}',
    );
    try {
      await desk.note(
        'strategy-started',
        '${spec.id} ${settings.encode()}${account.isDemo ? '' : ' [LIVE]'}',
      );
    } on Object catch (e) {
      // A strategy whose start is not on record would be orders with no
      // reason beside them in the audit trail. Better not to start.
      _end(mine, 'Not started: the audit trail could not be written ($e).');
      return _endedBecause;
    }
    if (!_live(mine)) return null;

    switch (spec.cadence) {
      case Cadence.backToBack:
        unawaited(_backToBack(mine));
      case Cadence.onBarClose:
        _schedule(mine);
    }
    return null;
  }

  /// Buy nothing more. The contracts already bought are waited for, so the
  /// session's figures include them; pressing Stop again stops waiting.
  void stop([String why = 'Stopped by hand.']) {
    switch (_state) {
      case RunState.idle:
        return;
      case RunState.running:
        _stopWhy = why;
        _state = RunState.stopping;
        _timer?.cancel();
        _timer = null;
        if (_open.isEmpty && _spec?.cadence == Cadence.onBarClose) {
          _end(_session, why);
          return;
        }
        _log(
          RunEventKind.info,
          _open.isEmpty
              ? 'Stopping.'
              : 'Stopping: waiting for ${_contracts(_open.length)} to end.',
        );
        _changed();
      case RunState.stopping:
        _end(_session, why);
    }
  }

  /// The desk stopped trading for everybody: a disconnect, or the panic
  /// key. Nothing is waited for -- the panic key is closing the contracts.
  void _onHalt(String why) => _end(_session, why);

  /// The Deriv Bot loop: the next contract as soon as the last has ended,
  /// its stake decided by how the last one did.
  Future<void> _backToBack(int mine) async {
    final spec = _spec!, settings = _settings!, desk = _desk!;
    final rule = settings.stake;
    final symbol = settings.symbols.first;
    final side = spec.alwaysSide!;
    var stake = rule.base;
    try {
      while (true) {
        if (!_current(mine)) return;
        if (_state == RunState.stopping) {
          _end(mine, _stopWhy ?? 'Stopped.');
          return;
        }
        final ack = await desk.place(_order(symbol, side, stake));
        if (!_current(mine)) return;
        if (!ack.accepted) {
          _end(mine, 'The next order was refused: ${ack.error}');
          return;
        }
        final id = ack.positionId;
        if (id == null) {
          _end(
            mine,
            'The broker took an order without naming the contract, so its '
            'result cannot be followed.',
          );
          return;
        }
        _open[id] = symbol;
        _changed();

        final filed = await desk.settled(
          id,
          timeout: _patience(settings.duration),
        );
        if (!_current(mine)) return;
        _open.remove(id);
        if (filed == null) {
          _end(
            mine,
            'No result was heard for contract $id. Stopped rather than guess '
            'the next stake; the Journal will show the contract once the '
            'desk files it.',
          );
          return;
        }
        stake = rule.next(stake, filed.settlement.realised);
        _record(filed, nextStake: stake);
        if (_reachedTarget(mine)) return;
      }
    } on Object catch (e) {
      if (_current(mine)) _end(mine, 'Stopped by an error: $e');
    }
  }

  void _schedule(int mine) {
    if (!_live(mine)) return;
    final now = _now();
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    final next = DateTime.fromMillisecondsSinceEpoch(
      (minute + 1) * 60000,
    ).add(barDelay);
    _timer = Timer(next.difference(now), () async {
      await _scan(mine);
      _schedule(mine);
    });
  }

  /// Read the bar that has just closed on each instrument, as the timer does
  /// a moment after every minute.
  @visibleForTesting
  Future<void> scanNow() => _scan(_session);

  Future<void> _scan(int mine) async {
    final spec = _spec, settings = _settings, desk = _desk;
    if (spec == null || settings == null || desk == null) return;
    final signal = spec.signal;
    if (signal == null) return;
    try {
      for (final symbol in settings.symbols) {
        if (!_live(mine)) return;
        // One contract per instrument at a time, as it was tested.
        if (_open.containsValue(symbol)) continue;

        final List<Candle> bars;
        try {
          bars = await desk.candles(symbol, Granularity.m1, count: history + 2);
        } on BrokerException {
          continue;
        }
        if (!_live(mine)) return;

        final now = _now();
        final closed = [
          for (final b in bars)
            if (!b.at.add(_bar).isAfter(now)) b,
        ];
        if (closed.isEmpty) continue;
        final last = closed.last;
        if (now.difference(last.at.add(_bar)) > fresh) continue;
        if (_lastBar[symbol] == last.at) continue;
        _lastBar[symbol] = last.at;

        final from = closed.length > history ? closed.length - history : 0;
        final closes = [for (final b in closed.skip(from)) b.close];
        final call = signal(closes, last.at);
        if (call == 0) continue;

        final side = call > 0 ? Side.buy : Side.sell;
        final ack = await desk.place(_order(symbol, side, settings.stake.base));
        if (!_current(mine)) return;
        if (!ack.accepted) {
          _end(mine, 'An order on $symbol was refused: ${ack.error}');
          return;
        }
        final id = ack.positionId;
        if (id == null) {
          _end(
            mine,
            'The broker took an order on $symbol without naming the '
            'contract, so its result cannot be followed.',
          );
          return;
        }
        _open[id] = symbol;
        _log(
          RunEventKind.info,
          'Bought ${side.label} on $symbol, ${settings.duration.label}, '
          '${_money(settings.stake.base)}.',
        );
        unawaited(_follow(mine, id, symbol));
      }
    } on Object catch (e) {
      if (_current(mine)) _end(mine, 'Stopped by an error: $e');
    }
  }

  /// Wait for one bar-close contract to end, and count it.
  Future<void> _follow(int mine, String id, String symbol) async {
    final settings = _settings!;
    final filed = await _desk!.settled(
      id,
      timeout: _patience(settings.duration),
    );
    if (!_current(mine)) return;
    _open.remove(id);
    if (filed == null) {
      _log(
        RunEventKind.info,
        'No result was heard for contract $id on $symbol. It is not counted '
        'here; the Journal will show it once the desk files it.',
      );
    } else {
      _record(filed, nextStake: settings.stake.base);
      if (_reachedTarget(mine)) return;
    }
    if (_state == RunState.stopping && _open.isEmpty) {
      _end(mine, _stopWhy ?? 'Stopped.');
    }
    _changed();
  }

  bool _reachedTarget(int mine) {
    final rule = _settings!.stake;
    final stats = _stats!;
    if (!rule.hasTarget || stats.net < rule.target!) return false;
    final why = 'Reached the target: ${_money(stats.net)} made.';
    if (_open.isEmpty) {
      _end(mine, why);
    } else {
      _stopWhy = why;
      _state = RunState.stopping;
      _timer?.cancel();
      _timer = null;
      _log(
        RunEventKind.info,
        '$why Waiting for ${_contracts(_open.length)} to end.',
      );
      _changed();
    }
    return true;
  }

  OrderRequest _order(String symbol, Side side, double stake) {
    final floor = _payoutFloor;
    return OrderRequest(
      symbol: symbol,
      side: side,
      size: stake,
      duration: _settings!.duration,
      strategy: _spec!.id,
      minPayout: floor == null
          ? null
          : (stake * floor * 100).floorToDouble() / 100,
    );
  }

  void _record(FiledTrade filed, {required double nextStake}) {
    final s = filed.settlement;
    final stats = _stats!.after(s, nextStake: nextStake);
    _stats = stats;
    final won = s.realised > 0;
    final next = _settings!.stake.raisesAfterLoss
        ? ' Next stake ${_money(nextStake)}.'
        : '';
    final run = !won && stats.streak > 1
        ? ' ${stats.streak} losses in a row.'
        : '';
    _log(
      won ? RunEventKind.won : RunEventKind.lost,
      '${won ? 'Won' : 'Lost'} ${_signed(s.realised)} on ${s.symbol} '
      '(stake ${_money(s.size)})${filed.sold ? ', sold early' : ''}.'
      '$run$next',
    );
  }

  /// How long to wait for a contract's result before giving up on it.
  static Duration _patience(ContractDuration d) => switch (d.unit) {
    // Two seconds a tick covers the slower indices; the minute after is for
    // the broker to say so.
    DurationUnit.ticks => Duration(seconds: d.amount * 2 + 60),
    DurationUnit.minutes => Duration(minutes: d.amount + 2),
  };

  bool _current(int mine) => _session == mine && _state != RunState.idle;
  bool _live(int mine) => _session == mine && _state == RunState.running;

  void _end(int mine, String why) {
    if (_session != mine || _state == RunState.idle) return;
    final spec = _spec!;
    final stats = _stats!;
    final left = _open.length;
    final text = left == 0
        ? why
        : '$why ${_contracts(left)} still open; the desk files '
              '${left == 1 ? 'it' : 'them'} under ${spec.name} when '
              '${left == 1 ? 'it ends' : 'they end'}.';
    _state = RunState.idle;
    _endedBecause = text;
    _timer?.cancel();
    _timer = null;
    _open.clear();
    final desk = _desk;
    desk?.removeHaltListener(_onHalt);
    _log(RunEventKind.stopped, text);
    if (desk != null) {
      unawaited(
        desk
            .note(
              'strategy-stopped',
              '${spec.id}: $text ${stats.trades} contracts, '
                  'net ${stats.net.toStringAsFixed(2)}.',
            )
            .catchError((Object _) {}),
      );
    }
    final ended = _ended;
    if (ended != null && !ended.isCompleted) ended.complete();
    _changed();
  }

  void _log(RunEventKind kind, String text) {
    _events.insert(0, RunEvent(_now(), kind, text));
    if (_events.length > 100) _events.removeLast();
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _end(_session, 'The app closed.');
    _disposed = true;
    super.dispose();
  }

  static String _contracts(int n) => n == 1 ? '1 contract' : '$n contracts';
  static String _money(double v) => v.toStringAsFixed(2);
  static String _signed(double v) =>
      v >= 0 ? '+${v.toStringAsFixed(2)}' : v.toStringAsFixed(2);
}
