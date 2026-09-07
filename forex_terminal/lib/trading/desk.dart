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

  Future<void> disconnect() async {
    await _mirror?.cancel();
    _mirror = null;
    await broker.disconnect();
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
  Future<OrderAck> place(OrderRequest request) async {
    final operator = _operator;
    final ref = 'FX-${DateTime.now().microsecondsSinceEpoch}';
    final account = _account;

    if (account == null) {
      return _refuse(ref, request, 'No broker account is attached.', operator);
    }

    final refusal = await _wouldBreach(request, account);
    if (refusal != null) {
      return _refuse(ref, request, refusal, operator);
    }

    await db.recordAttempt(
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

  /// The rules, in one place. Null means the order may go.
  Future<String?> _wouldBreach(
    OrderRequest request,
    AccountSnapshot account,
  ) async {
    final limits = await db.limits();

    if (!account.isDemo && !limits.liveArmed) {
      return 'This is a live account and live trading is not armed. '
          'Arm it under Risk before trading real money.';
    }
    if (request.size <= 0) {
      return 'A position size must be greater than zero.';
    }
    if (request.size > limits.maxPositionSize) {
      return 'Size ${request.size} is over the limit of '
          '${limits.maxPositionSize}.';
    }

    final open = await db.openPositionCount();
    if (open >= limits.maxOpenPositions) {
      return '$open positions are already open, and the limit is '
          '${limits.maxOpenPositions}.';
    }

    // Realised losses only, and only on accounts of the same kind. A demo
    // loss must not stop a live order and a demo win must not permit one.
    final realised = await db.realisedToday(demo: account.isDemo);
    if (realised <= -limits.dailyLossCap) {
      return 'The day\'s loss cap of ${limits.dailyLossCap} has been reached '
          '(${realised.toStringAsFixed(2)} realised). Trading is stopped '
          'until tomorrow.';
    }
    return null;
  }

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
      openedAt: before.openedAt,
      operator: operator,
      currency: account?.currency ?? 'USD',
    );
    await db.forgetPosition(positionId);

    await _audit(
      operator,
      'position-closed',
      '$positionId ${before.side.label} ${before.size} ${before.symbol} '
          'at $exit, net ${net.toStringAsFixed(2)}${isDemo ? '' : ' [LIVE]'}',
    );
    return ack;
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
