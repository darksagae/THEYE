import 'dart:async';

import 'package:theye_pos/theye_pos.dart';

import '../brokers/broker.dart';
import '../db/forex_terminal_database.dart';

/// Everything between a screen and a broker.
///
/// **Why this exists rather than putting the rules in the widget.** A limit
/// checked in an order ticket is a limit that applies to that ticket. The
/// next screen, the keyboard shortcut, a future one-click close-and-reverse
/// button — none of them would go through it. Every order in this product
/// goes through [place], the rules are here, and a screen cannot get past
/// them by not asking.
///
/// It is equally deliberate that the rules are not in the [Broker]. An
/// adapter that enforced its own would be an adapter whose rules the next one
/// silently dropped, and the point of that interface is that the terminal
/// behaves the same whichever broker is behind it.
class TradingDesk {
  TradingDesk({required this.broker, ForexDatabase? database})
    : db = database ?? ForexDatabase.instance;

  final Broker broker;
  final ForexDatabase db;

  /// The desk this installation is using.
  ///
  /// A singleton in the estate's own idiom -- `PosConfig.instance`,
  /// `Session.instance`, `Ledger.configure` -- rather than threaded through
  /// nine screens' constructors. It is settable because which broker is
  /// behind it is a choice: tests and the screenshot sweep run the whole
  /// terminal on [ReplayBroker] by calling [use].
  static TradingDesk? _current;

  static TradingDesk get instance {
    final d = _current;
    if (d == null) {
      throw StateError(
        'TradingDesk.use() was never called. main() must choose a broker '
        'before any screen asks the desk for anything.',
      );
    }
    return d;
  }

  static void use(TradingDesk desk) => _current = desk;

  /// Whether a desk has been chosen, for the screens that must draw something
  /// sensible before one has.
  static bool get isConfigured => _current != null;

  AccountSnapshot? _account;
  AccountSnapshot? get account => _account;

  /// True only when a live account is attached *and* the desk has been armed.
  /// Both halves are required: attaching a live account is not the same as
  /// deciding to trade it.
  Future<bool> get isLiveArmed async {
    final a = _account;
    if (a == null || a.isDemo) return false;
    return (await db.limits()).liveArmed;
  }

  StreamSubscription<List<Position>>? _mirror;
  StreamSubscription<Settlement>? _settled;
  StreamSubscription<AccountSnapshot>? _balance;

  /// Filing a trade is done one at a time. A contract sold by hand is also
  /// seen leaving the portfolio a few seconds later, and the two paths must
  /// not both check for a journal row, both find none, and both write one.
  Future<void> _filing = Future.value();

  Future<T> _serially<T>(Future<T> Function() body) {
    final next = _filing.then((_) => body());
    _filing = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _orders = Future.value();
  String get accountKey => _accountKey;
  String get _accountKey => '${broker.name}:${_account?.accountId ?? ''}';

  Future<T> _orderSerial<T>(Future<T> Function() action) {
    final next = _orders.then((_) => action());
    _orders = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> synchronize() async {
    final transport = broker;
    if (transport is! RecoverableBroker || _account == null) return;
    final tracked = await db.trackedContracts(_accountKey);
    await (transport as RecoverableBroker).recoverPositions(tracked);
    final open = await (transport as RecoverableBroker).synchronize();
    await db.replacePositions(open);
    for (final p in open) {
      await db.trackContract(_accountKey, p);
    }
    // Delivery of settlement events precedes this queue barrier.
    await Future<void>.delayed(Duration.zero);
    await _filing;
  }

  Future<AccountSnapshot> connect(BrokerCredentials credentials) async {
    final snapshot = await broker.connect(credentials);
    _account = snapshot;
    await db.rememberAccount(broker.name, snapshot);

    // The desk mirrors positions itself rather than leaving it to whichever
    // screen happens to be open.
    //
    // This is not tidiness. The open-position limit is counted from that
    // table, so if only the Positions screen wrote to it, the limit would
    // hold while a trader was looking at that tab and quietly stop holding
    // when they were on any other -- a rule enforced below the UI whose only
    // input came from the UI. A test caught exactly that.
    await _mirror?.cancel();
    _mirror = broker.positions().listen(
      (open) => db.replacePositions(open),
      onError: (Object _) {},
    );

    // Contracts that ended on their own. On Deriv that is nearly all of them
    // -- they expire in minutes -- and a desk that filed only the ones it
    // closed by hand would count none of them against the day's loss cap.
    await _settled?.cancel();
    _settled = broker.settlements().listen(
      (s) => unawaited(
        _file(s).catchError((Object _) {
          // Keep durable tracking intact; the next sweep retries filing.
        }),
      ),
      onError: (Object _) {},
    );

    // The balance moves with every stake and every payout, and the limits
    // written as a share of it are only as good as the last figure heard.
    await _balance?.cancel();
    _balance = broker.account().listen((a) {
      _account = a;
      unawaited(db.rememberAccount(broker.name, a));
    }, onError: (Object _) {});

    await synchronize();
    final d = await db.db;
    await PosCoreSchema.audit(
      d,
      operator: _operator,
      action: 'broker-connected',
      details:
          '${broker.name} ${snapshot.accountId} '
          '(${snapshot.isDemo ? 'practice' : 'LIVE'})',
    );

    try {
      final list = await broker.instruments();
      if (list.isNotEmpty) await db.saveInstruments(list);
    } on BrokerException {
      // An empty or refused offering is not a failed connection. Without a
      // registered app id Deriv answers with an empty list, and the terminal
      // still reads history perfectly well.
    }
    return snapshot;
  }

  Future<void> disconnect() => _orderSerial(_disconnect);

  Future<void> _disconnect() async {
    await _mirror?.cancel();
    _mirror = null;
    await _settled?.cancel();
    _settled = null;
    await _balance?.cancel();
    _balance = null;
    await broker.disconnect();
    await _filing;
    _account = null;
  }

  /// Bars, from the broker if it answers and from the cache if it does not.
  ///
  /// The cache is not a nicety. This is the one product in the estate that
  /// needs a live connection, and a chart that goes blank the moment a
  /// Kampala line drops is a chart nobody can work with.
  Future<List<Candle>> candles(
    String symbol,
    Granularity granularity, {
    int count = 200,
  }) async {
    try {
      final fresh = await broker.candles(symbol, granularity, count: count);
      if (fresh.isNotEmpty) {
        await db.cacheCandles(symbol, granularity, fresh);
        return fresh;
      }
    } on BrokerException {
      // Fall through to what was last seen.
    }
    return db.cachedCandles(symbol, granularity, limit: count);
  }

  Stream<Tick> ticks(String symbol) => broker.ticks(symbol);

  /// Send an order, or refuse it and say why.
  ///
  /// Returns an [OrderAck] either way. A refusal is recorded exactly as
  /// carefully as a fill — the row that explains why money did not move is
  /// the one somebody will come looking for.
  Future<OrderAck> place(OrderRequest request) =>
      _orderSerial(() => _place(request));

  Future<OrderAck> _place(OrderRequest request) async {
    final operator = _operator;
    final ref = 'FX-${DateTime.now().microsecondsSinceEpoch}';
    final account = _account;

    if (account == null) {
      return _refuse(ref, request, 'No broker account is attached.', operator);
    }

    try {
      await synchronize();
    } on BrokerException catch (e) {
      return _refuse(ref, request, 'Cannot reconcile the broker: $e', operator);
    }
    final refusal = await _wouldBreach(request, account);
    if (refusal != null) {
      return _refuse(ref, request, refusal, operator);
    }

    await db.recordAttempt(
      accountKey: _accountKey,
      ref: ref,
      request: request,
      isDemo: account.isDemo,
      operator: operator,
    );

    final OrderAck ack;
    try {
      ack = await broker.place(
        OrderRequest(
          symbol: request.symbol,
          side: request.side,
          size: request.size,
          stopLoss: request.stopLoss,
          takeProfit: request.takeProfit,
          reference: ref,
          // What the trader agreed to. Dropping it here would let the
          // adapter fill at a worse payout than the one on the screen.
          minPayout: request.minPayout,
        ),
      );
    } on BrokerException catch (e) {
      final failed = OrderAck.refused(e.toString());
      await db.settleAttempt(ref, failed);
      await _audit(
        operator,
        'order-failed',
        '$ref ${request.side.label} ${request.size} ${request.symbol}: $e',
      );
      return failed;
    }

    if (ack.accepted && ack.positionId != null) {
      await db.trackContract(
        _accountKey,
        Position(
          brokerId: ack.positionId!,
          symbol: request.symbol,
          side: request.side,
          size: request.size,
          entry: ack.price ?? request.size,
          openedAt: DateTime.now(),
        ),
      );
    }
    await db.settleAttempt(ref, ack);
    await _audit(
      operator,
      ack.accepted ? 'order-filled' : 'order-refused',
      '$ref ${request.side.label} ${request.size} ${request.symbol}'
      '${ack.accepted ? ' at ${ack.price}' : ': ${ack.error}'}'
      '${account.isDemo ? '' : ' [LIVE]'}',
    );
    return ack;
  }

  /// What [request] would cost and pay, asked before it is sent.
  ///
  /// The rules run first, so a trader is never shown a price for an order
  /// the desk would refuse, and a refusal here is recorded exactly as one at
  /// [place] would be -- it is the same attempt, stopped a step earlier.
  Future<QuoteResult> quote(OrderRequest request) async {
    final operator = _operator;
    final ref = 'FX-${DateTime.now().microsecondsSinceEpoch}';
    final account = _account;
    if (account == null) {
      final ack = await _refuse(
        ref,
        request,
        'No broker account is attached.',
        operator,
      );
      return QuoteResult.refused(ack.error!);
    }
    final refusal = await _wouldBreach(request, account);
    if (refusal != null) {
      await _refuse(ref, request, refusal, operator);
      return QuoteResult.refused(refusal);
    }
    try {
      return QuoteResult.priced(await broker.quote(request));
    } on BrokerException catch (e) {
      return QuoteResult.refused(e.toString());
    }
  }

  /// The rules, in one place. Null means the order may go.
  Future<String?> _wouldBreach(
    OrderRequest request,
    AccountSnapshot account,
  ) async {
    final limits = await db.limits();
    final uncertain = await (await db.db).query(
      'orders',
      columns: ['id'],
      where:
          "status IN ('sent', 'uncertain') AND (account_key = ? OR account_key = '')",
      whereArgs: [_accountKey],
      limit: 1,
    );
    if (uncertain.isNotEmpty) {
      return 'An order has an uncertain result. Reconcile it with Deriv before sending another.';
    }
    if (broker is RecoverableBroker) {
      final tracked = await db.trackedContracts(_accountKey);
      final openIds = (await db.openPositions()).map((p) => p.brokerId).toSet();
      if (tracked.any((p) => !openIds.contains(p.brokerId))) {
        return 'A contract is awaiting settlement reconciliation. New entries are paused.';
      }
    }

    if (!account.isDemo && !limits.liveArmed) {
      return 'This is a live account and live trading is not armed. '
          'Arm it under Risk before trading real money.';
    }

    // Real money waits until practice has shown an edge. Not a formality:
    // a strategy that loses on the practice account loses faster on a real
    // one, and this is the only point at which that is free to find out.
    if (!account.isDemo && limits.minDemoTrades > 0) {
      final record = await db.trackRecord(
        demo: true,
        verifiedOnly: true,
        currency: account.currency,
        last: limits.minDemoTrades,
      );
      if (record.trades < limits.minDemoTrades) {
        return 'Live trading opens after ${limits.minDemoTrades} practice '
            'trades that are profitable overall. ${record.trades} are on '
            'record so far.';
      }
      if (record.net <= 0) {
        return 'The last ${record.trades} practice trades netted '
            '${record.net.toStringAsFixed(2)}. Live trading opens once they '
            'are profitable overall -- a method that loses on practice money '
            'loses faster on real money.';
      }
    }

    if (!request.size.isFinite || request.size <= 0) {
      return 'A position size must be greater than zero and finite.';
    }
    if (request.size > limits.maxPositionSize) {
      return 'Size ${request.size} is over the limit of '
          '${limits.maxPositionSize}.';
    }

    // Only where the size is a stake: a share of the balance means nothing
    // when the size is a count of units whose result follows the price.
    if (broker.sizeIsStake && limits.maxStakePct > 0) {
      final most = account.balance * limits.maxStakePct / 100;
      if (request.size > most) {
        return 'A stake of ${request.size} is over ${_pct(limits.maxStakePct)} '
            'of the ${account.balance.toStringAsFixed(2)} balance '
            '(${most.toStringAsFixed(2)}).';
      }
    }

    final open = await db.openPositionCount();
    if (open >= limits.maxOpenPositions) {
      return '$open positions are already open, and the limit is '
          '${limits.maxOpenPositions}.';
    }

    // Realised losses only, and only on accounts of the same kind. A demo
    // loss must not stop a live order and a demo win must not permit one.
    final realised = await db.realisedToday(
      demo: account.isDemo,
      accountKey: _accountKey,
    );
    var cap = limits.dailyLossCap;
    if (limits.dailyLossPct > 0) {
      // The balance the day opened on, near enough: today's results taken
      // back out of the one the broker last reported.
      final opening = account.balance - realised;
      final share = opening * limits.dailyLossPct / 100;
      if (share < cap) cap = share;
    }
    if (realised <= -cap) {
      return 'The day\'s loss cap of ${cap.toStringAsFixed(2)} has been '
          'reached (${realised.toStringAsFixed(2)} realised). Trading is '
          'stopped until tomorrow.';
    }

    if (limits.lossStreak > 0 && limits.cooldownMinutes > 0) {
      final streak = await db.lossStreak(
        demo: account.isDemo,
        accountKey: _accountKey,
      );
      final last = streak.lastLossAt;
      if (streak.count >= limits.lossStreak && last != null) {
        final until = last.add(Duration(minutes: limits.cooldownMinutes));
        if (DateTime.now().isBefore(until)) {
          return '${streak.count} losing trades in a row. Trading is paused '
              'until ${_clock(until)} -- the trade taken to win it back is '
              'the one that turns a bad hour into a bad month.';
        }
      }
    }
    return null;
  }

  static String _pct(double v) =>
      '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString()}%';

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';

  Future<OrderAck> _refuse(
    String ref,
    OrderRequest request,
    String why,
    String operator,
  ) async {
    // Written down even though nothing was sent. An order the desk itself
    // stopped is the most interesting kind, and leaving no trace of it would
    // make the limits unauditable.
    await db.recordAttempt(
      accountKey: _accountKey,
      ref: ref,
      request: request,
      isDemo: _account?.isDemo ?? true,
      operator: operator,
    );
    final ack = OrderAck.refused(why);
    await db.settleAttempt(ref, ack);
    await _audit(
      operator,
      'order-refused',
      '$ref ${request.side.label} ${request.size} ${request.symbol}: $why',
    );
    return ack;
  }

  /// Close one position and, if it made or lost money, put it in the books.
  ///
  /// The journal row and its ledger postings are filed here rather than in
  /// the Positions screen, for the same reason the risk rules are: a close is
  /// a close whichever thing caused it, and the panic key has to reach the
  /// books exactly as carefully as the button does.
  Future<OrderAck> close(String positionId) async {
    final operator = _operator;
    final account = _account;

    // Read the position *before* closing it. The broker's next publication
    // empties the mirror, and the entry price, the size and the opening time
    // that a journal row is made of exist nowhere else once it has.
    Position? before;
    for (final p in await db.openPositions()) {
      if (p.brokerId == positionId) before = p;
    }

    final ack = await broker.close(positionId);

    if (!ack.accepted) {
      await _audit(
        operator,
        'position-close-refused',
        '$positionId: ${ack.error}',
      );
      return ack;
    }

    if (before == null) {
      // Sold at the broker, but this desk never held it: another terminal, an
      // expiry, or a close that raced the mirror. Say so and file no trade.
      // An invented entry price is a number in the owner's books that never
      // happened, which is worse than a gap somebody can ask about.
      await _audit(
        operator,
        'position-closed',
        '$positionId at ${ack.price} — not in this desk\'s positions, '
            'so no journal row was written',
      );
      return ack;
    }

    final held = before;
    return _serially(() async {
      if (await db.hasTrade(positionId)) {
        // Already filed: the contract was seen settling while the sale was
        // on its way. One row per contract, whichever path got there first.
        await db.forgetPosition(positionId);
        return ack;
      }
      await _fileClose(positionId, held, ack, operator, account);
      return ack;
    });
  }

  Future<void> _fileClose(
    String positionId,
    Position before,
    OrderAck ack,
    String operator,
    AccountSnapshot? account,
  ) async {
    final exit = ack.price ?? before.entry;
    // The broker's own figure where there is one. The fallback is the
    // spot-FX arithmetic, which is right for an adapter that quotes prices
    // and would be wrong for one that quotes a stake -- hence the preference.
    final net =
        ack.realised ??
        (exit - before.entry) *
            before.size *
            (before.side == Side.buy ? 1 : -1);
    final isDemo = account?.isDemo ?? true;

    await db.recordTrade(
      brokerId: positionId,
      symbol: before.symbol,
      side: before.side,
      size: before.size,
      entry: before.entry,
      exit: exit,
      net: net,
      // Straight from the broker, never from anything typed. This one flag
      // decides whether real money reaches the owner's profit and loss.
      isDemo: isDemo,
      brokerVerified: broker is RecoverableBroker,
      accountKey: '${broker.name}:${account?.accountId ?? ''}',
      openedAt: before.openedAt,
      operator: operator,
      currency: account?.currency ?? 'USD',
    );
    await db.forgetPosition(positionId);
    await db.untrackContract(
      '${broker.name}:${account?.accountId ?? ''}',
      positionId,
    );

    await _audit(
      operator,
      'position-closed',
      '$positionId ${before.side.label} ${before.size} ${before.symbol} '
          'at $exit, net ${net.toStringAsFixed(2)}${isDemo ? '' : ' [LIVE]'}',
    );
  }

  /// File a contract that ended without this desk closing it.
  Future<void> _file(Settlement s) {
    final accountAtSettlement = _account;
    final scope = _accountKey;
    return _serially(() async {
      if (await db.hasTrade(s.brokerId)) {
        await db.forgetPosition(s.brokerId);
        await db.untrackContract(scope, s.brokerId);
        return;
      }
      final operator = _operator;
      final account = accountAtSettlement;
      final isDemo = account?.isDemo ?? true;
      await db.recordTrade(
        brokerId: s.brokerId,
        symbol: s.symbol,
        side: s.side,
        size: s.size,
        entry: s.entry,
        exit: s.exit,
        net: s.realised,
        isDemo: isDemo,
        brokerVerified: broker is RecoverableBroker,
        accountKey: scope,
        openedAt: s.openedAt,
        closedAt: s.closedAt,
        operator: operator,
        currency: account?.currency ?? 'USD',
        note: 'settled at expiry',
      );
      await db.forgetPosition(s.brokerId);
      await db.untrackContract(scope, s.brokerId);
      await _audit(
        operator,
        'position-settled',
        '${s.brokerId} ${s.side.label} ${s.size} ${s.symbol} '
            'net ${s.realised.toStringAsFixed(2)}${isDemo ? '' : ' [LIVE]'}',
      );
    });
  }

  /// Close everything and put the connection down. Bound to Ctrl+Shift+K.
  ///
  /// Every close is attempted even if one fails: a panic that stopped at the
  /// first error would leave the rest open, which is the opposite of what the
  /// person pressing it wants.
  Future<int> closeEverything() async {
    final d = await db.db;
    final rows = await d.query('positions', columns: ['broker_id']);
    var closed = 0;
    for (final r in rows) {
      final ack = await close(r['broker_id'] as String);
      if (ack.accepted) closed++;
    }
    await _audit(_operator, 'panic-close', 'closed $closed of ${rows.length}');
    return closed;
  }

  /// Who to file this against. `Session.username` is a plain String that is
  /// empty before anybody signs in, not a null, so an empty one is the case
  /// to name rather than a null to coalesce.
  String get _operator {
    final who = Session.instance.username;
    return who.isEmpty ? 'unknown' : who;
  }

  Future<void> _audit(String operator, String action, String details) async {
    final d = await db.db;
    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: action,
      details: details,
    );
  }
}

/// A price for an order, or the reason there is none.
class QuoteResult {
  const QuoteResult.priced(Quote this.quote) : refusal = null;
  const QuoteResult.refused(String this.refusal) : quote = null;

  final Quote? quote;

  /// Why not, in words a trader can act on.
  final String? refusal;
}
