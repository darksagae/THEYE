import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'broker.dart';
import 'deriv_pat.dart';

/// Deriv, over its public WebSocket API.
///
/// **What was measured, not assumed.** Probing the endpoint before writing
/// this settled three things:
///
///  * `ticks_history` answers for real spot FX -- frxEURUSD, frxGBPUSD,
///    frxUSDJPY -- and for candles at a granularity, with no token at all.
///  * `active_symbols` comes back *empty* on the anonymous app id: an empty
///    list, not an error. The offering is what a registered app id and an
///    authorised account unlock.
///  * `ticks` and `ticks_history subscribe` are refused with `InvalidSymbol`
///    for those same symbols, because streaming is validated against that
///    empty offering.
///
/// So history is open and streaming is not, which is why [ticks] subscribes
/// and quietly falls back to polling history when the subscription is
/// refused. A trader with no app id still gets a moving chart; one with an
/// app id gets a real stream, and neither is told which they are looking at,
/// because it does not change what they should do.
class DerivBroker implements Broker, RecoverableBroker {
  DerivBroker({
    this.endpoint = 'wss://ws.derivws.com/websockets/v3',
    this.demoOnly = false,
    this.pollInterval = const Duration(seconds: 5),
    this.sweepInterval = const Duration(seconds: 4),
    WebSocketChannel Function(Uri)? connectTo,
    this.restCall,
  }) : _connect = connectTo ?? WebSocketChannel.connect;

  final String endpoint;
  final DerivRestCall? restCall;
  bool _pat = false;

  /// Distribution guard: a demo build never attaches or sends orders to a
  /// broker account unless Deriv explicitly reports is_virtual = 1.
  final bool demoOnly;

  /// How often to re-read history when the broker will not stream. Five
  /// seconds is a compromise: Deriv's published limit is generous, and a
  /// chart that redraws more often than a trader can act on is only heat.
  final Duration pollInterval;

  /// How often [sweep] reads the portfolio and the balance while an account
  /// is attached. Two requests every four seconds is thirty a minute, well
  /// inside Deriv's general limit, and a contract that settles is seen within
  /// four seconds of it happening.
  final Duration sweepInterval;

  /// How long every contract this adapter buys runs for. Fixed rather than
  /// chosen per order, because the ticket has nowhere to choose it -- and a
  /// duration the trader cannot see is one they cannot have agreed to, so
  /// [quote] names it.
  static const contractMinutes = 5;

  final WebSocketChannel Function(Uri) _connect;

  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _reader;

  /// Replies waiting on their `req_id`.
  final Map<int, Completer<Map<String, Object?>>> _pending = {};

  /// Live subscriptions, by the `subscription.id` Deriv hands back, so they
  /// can be forgotten when nobody is listening any more.
  final Map<String, StreamController<Tick>> _streams = {};

  int _nextId = 0;
  AccountSnapshot? _account;
  final _accounts = StreamController<AccountSnapshot>.broadcast();
  final _positions = StreamController<List<Position>>.broadcast();
  final _settlements = StreamController<Settlement>.broadcast();

  Timer? _sweeper;
  bool _sweeping = false;
  Future<void>? _activeSweep;

  /// Everything seen open on the last sweep, by contract id. Kept so that a
  /// contract which has gone from the portfolio still has a symbol and an
  /// opening time to settle against if Deriv's own reply leaves one out.
  final Map<String, Position> _lastOpen = {};

  /// Contracts that have left the portfolio but have not yet been reported
  /// sold, with how many sweeps have asked. Deriv takes a moment to settle an
  /// expiry; the answer is asked for again rather than guessed.
  final Map<String, int> _awaitingSettlement = {};

  /// After this many sweeps without a sale, stop asking. A minute of asking
  /// is far longer than Deriv takes; something that has not settled by then
  /// is not going to be settled by asking again.
  static const _settleAttempts = 15;

  @override
  String get name => 'Deriv';

  @override
  bool get sizeIsStake => true;

  @override
  bool get isConnected => _socket != null;

  @override
  bool? get isDemo => _account?.isDemo;

  // ---------------------------------------------------------------- plumbing

  Future<void> _open(String appId) async {
    if (_socket != null) return;
    await _openUrl(Uri.parse('$endpoint?app_id=$appId'));
  }

  Future<void> _openUrl(Uri uri) async {
    final socket = _connect(uri);
    _socket = socket;
    _reader = socket.stream.listen(
      _onMessage,
      onError: _onGone,
      onDone: () => _onGone('the connection closed'),
      cancelOnError: false,
    );
    try {
      await socket.ready.timeout(const Duration(seconds: 12));
      if (_socket != socket) {
        throw const BrokerException('Deriv connection closed during setup.');
      }
    } catch (_) {
      await disconnect();
      throw const BrokerException(
        'Could not open a secure Deriv connection. Check network access and the selected authentication method.',
      );
    }
  }

  void _onGone(Object error) {
    // Fail every caller that is still waiting rather than leaving futures
    // that never complete -- a trader looking at a spinner that will never
    // stop is worse informed than one looking at an error.
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(BrokerException('Deriv: $error'));
      }
    }
    _pending.clear();
    for (final s in _streams.values) {
      s.close();
    }
    _streams.clear();
    _socket = null;
    // The sweep keeps its timer. It no-ops with no socket, and stopping it
    // here would leave a desk that reconnected without anything watching its
    // contracts.
  }

  void _onMessage(dynamic raw) {
    final Map<String, Object?> m;
    try {
      m = jsonDecode(raw as String) as Map<String, Object?>;
    } catch (_) {
      return; // Not ours to interpret.
    }

    // A streamed tick carries the subscription id rather than a req_id.
    final sub = (m['subscription'] as Map?)?['id'] as String?;
    if (m['msg_type'] == 'tick' && sub != null && _streams.containsKey(sub)) {
      final t = m['tick'] as Map<String, Object?>?;
      if (t != null) _streams[sub]!.add(_tick(t));
      return;
    }

    final id = m['req_id'];
    if (id is int) {
      final waiting = _pending.remove(id);
      if (waiting != null && !waiting.isCompleted) waiting.complete(m);
    }
  }

  Tick _tick(Map<String, Object?> t) => Tick(
    symbol: (t['underlying_symbol'] ?? t['symbol']) as String? ?? '',
    quote: _number(t['quote'])!,
    bid: _number(t['bid']),
    ask: _number(t['ask']),
    at: DateTime.fromMillisecondsSinceEpoch((t['epoch'] as int) * 1000),
  );

  /// One request, one reply. Throws [BrokerException] carrying Deriv's own
  /// error code, which is what a support conversation will be about.
  Future<Map<String, Object?>> _ask(
    Map<String, Object?> request, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (demoOnly &&
        (request.containsKey('buy') || request.containsKey('sell')) &&
        _account?.isDemo != true) {
      throw const BrokerException(
        'Demo-only build: real-money orders are disabled.',
      );
    }
    final socket = _socket;
    if (socket == null) {
      throw const BrokerException('Not connected to Deriv.');
    }
    final id = ++_nextId;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    socket.sink.add(jsonEncode({...request, 'req_id': id}));

    final reply = await completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw BrokerException(
          'Deriv did not answer ${request.keys.first}. ${_pat ? 'Reconnect to request a fresh authenticated session.' : 'For a Personal Access Token, select Current API (PAT) under Account; legacy authorization does not accept PATs.'}',
        );
      },
    );
    final error = reply['error'] as Map<String, Object?>?;
    if (error != null) {
      throw BrokerException(
        error['message'] as String? ?? 'Deriv refused the request.',
        code: error['code'] as String?,
      );
    }
    return reply;
  }

  // --------------------------------------------------------------- the calls

  @override
  Future<AccountSnapshot> connect(BrokerCredentials credentials) async {
    // Clear the previous authorization before switching accounts.
    await disconnect();
    _pat = credentials.usePat;
    if (_pat) {
      if (demoOnly && !credentials.demo) {
        throw const BrokerException(
          'This build accepts Deriv demo accounts only.',
        );
      }
      final session = await DerivPatSession.open(
        credentials,
        request: restCall,
      );
      try {
        await _openUrl(session.url);
        _account = session.account;
        await _refreshBalance();
        _startWatching();
        return _account!;
      } catch (_) {
        await disconnect();
        rethrow;
      }
    }
    await _open(credentials.appId);
    final reply = await _ask({'authorize': credentials.token});
    final a = reply['authorize'] as Map<String, Object?>;
    if ((a['is_virtual'] != 0 && a['is_virtual'] != 1) ||
        a['loginid'] is! String ||
        (a['loginid'] as String).isEmpty ||
        a['currency'] is! String ||
        (a['currency'] as String).isEmpty ||
        a['balance'] is! num ||
        !(a['balance'] as num).isFinite) {
      await disconnect();
      throw const BrokerException(
        'Deriv did not identify a valid demo or real trading account. Demo-only builds require a virtual-account token.',
      );
    }

    // `is_virtual` is Deriv's word for a practice account, and it is taken
    // from the broker rather than from anything the trader typed. This one
    // flag decides whether the shell wears its red band.
    final snapshot = AccountSnapshot(
      accountId: a['loginid'] as String? ?? 'unknown',
      currency: a['currency'] as String? ?? 'USD',
      balance: _number(a['balance']) ?? 0,
      isDemo: (a['is_virtual'] as num?) == 1,
    );
    if (demoOnly && !snapshot.isDemo) {
      await disconnect();
      throw const BrokerException(
        'This build accepts Deriv demo accounts only. Use a virtual-account token; real money is disabled.',
      );
    }
    _account = snapshot;
    _startWatching();
    return snapshot;
  }

  void _startWatching() {
    _accounts.add(_account!);

    // Watch the account from here on, whichever screen is open. Before this,
    // nothing ever asked Deriv what was open: the Positions screen stayed
    // empty, the panic key closed nothing, the open-position limit counted
    // zero, and a contract that expired was never filed -- so the day's loss
    // cap read nothing while the account lost.
    _sweeper?.cancel();
    _sweeper = Timer.periodic(sweepInterval, (_) => sweep());
    unawaited(sweep());
  }

  @override
  Future<void> disconnect() async {
    _sweeper?.cancel();
    _sweeper = null;
    final oldSocket = _socket;
    _onGone('disconnected');
    await _reader?.cancel();
    await oldSocket?.sink.close();
    await _activeSweep;
    _reader = null;
    _socket = null;
    _account = null;
    _lastOpen.clear();
    _awaitingSettlement.clear();
    for (final s in _streams.values) {
      s.close();
    }
    _streams.clear();
  }

  /// One look at the account: what is open, what has settled since the last
  /// look, and the balance.
  ///
  /// Runs on a timer while connected. Public so a test can drive it one step
  /// at a time instead of waiting on the clock.
  Future<void> sweep() =>
      _activeSweep ??= _runSweep().whenComplete(() => _activeSweep = null);

  @override
  Future<void> recoverPositions(List<Position> known) async {
    for (final p in known) {
      _lastOpen.putIfAbsent(p.brokerId, () => p);
    }
  }

  @override
  Future<List<Position>> synchronize() async {
    await sweep();
    return refreshPositions();
  }

  Future<void> _runSweep() async {
    if (_socket == null || _account == null || _sweeping) return;
    _sweeping = true;
    try {
      final open = await refreshPositions();
      final nowOpen = {for (final p in open) p.brokerId};
      for (final id in _lastOpen.keys) {
        if (!nowOpen.contains(id)) _awaitingSettlement.putIfAbsent(id, () => 0);
      }
      for (final p in open) {
        _lastOpen[p.brokerId] = p;
      }
      for (final id in _awaitingSettlement.keys.toList()) {
        await _settle(id);
      }
      await _refreshBalance();
    } on BrokerException {
      // A dropped line or a slow reply. The next sweep asks again; nothing
      // here is lost by missing one.
    } finally {
      _sweeping = false;
    }
  }

  /// Ask how a contract that has left the portfolio ended, and publish it.
  Future<void> _settle(String id) async {
    final contractId = int.tryParse(id);
    if (contractId == null) {
      _awaitingSettlement.remove(id);
      return;
    }
    final reply = await _ask({
      'proposal_open_contract': 1,
      'contract_id': contractId,
    });
    final c = reply['proposal_open_contract'] as Map<String, Object?>?;
    final sold = c != null && (c['is_sold'] == 1 || c['is_sold'] == true);
    if (!sold) {
      final tries = (_awaitingSettlement[id] ?? 0) + 1;
      if (tries >= _settleAttempts) {
        // Keep unresolved contracts for later reconciliation. Never silently
        // discard a loss merely because the broker was slow.
        _awaitingSettlement[id] = _settleAttempts;
      } else {
        _awaitingSettlement[id] = tries;
      }
      return;
    }

    final known = _lastOpen[id];
    final paid = _number(c['buy_price']) ?? known?.entry ?? 0;
    final got = _number(c['sell_price']) ?? 0;
    final type = c['contract_type'] as String?;
    _settlements.add(
      Settlement(
        brokerId: id,
        symbol:
            (c['underlying_symbol'] ?? c['underlying']) as String? ??
            known?.symbol ??
            '',
        side: type == null
            ? (known?.side ?? Side.buy)
            : type.startsWith('PUT')
            ? Side.sell
            : Side.buy,
        size: paid,
        entry: paid,
        exit: got,
        // Deriv's own profit where it gives one. It is sell minus buy, but
        // the broker's figure is the one a statement will show.
        realised: _number(c['profit']) ?? got - paid,
        openedAt: _epoch(c['date_start']) ?? known?.openedAt ?? DateTime.now(),
        closedAt: _epoch(c['sell_time']) ?? DateTime.now(),
      ),
    );
    _awaitingSettlement.remove(id);
    _lastOpen.remove(id);
  }

  Future<void> _refreshBalance() async {
    final current = _account;
    if (current == null) return;
    final reply = await _ask({'balance': 1});
    final b = _number((reply['balance'] as Map?)?['balance']);
    if (b == null || b.toDouble() == current.balance) return;
    _account = current.withBalance(b.toDouble());
    _accounts.add(_account!);
  }

  static double? _number(Object? value) {
    final parsed = value is num ? value.toDouble() : double.tryParse('$value');
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  static DateTime? _epoch(Object? seconds) => seconds is num && seconds > 0
      ? DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000)
      : null;

  @override
  Future<List<Candle>> candles(
    String symbol,
    Granularity granularity, {
    int count = 200,
  }) async {
    final reply = await _ask({
      'ticks_history': symbol,
      'end': 'latest',
      'count': count,
      'style': 'candles',
      'granularity': granularity.seconds,
    });
    final rows = (reply['candles'] as List?) ?? const [];
    return [
      for (final r in rows.cast<Map<String, Object?>>())
        Candle(
          at: DateTime.fromMillisecondsSinceEpoch((r['epoch'] as int) * 1000),
          open: _number(r['open'])!,
          high: _number(r['high'])!,
          low: _number(r['low'])!,
          close: _number(r['close'])!,
        ),
    ];
  }

  /// The latest price, from history. This is the fallback path, and also the
  /// only path that works without a registered app id.
  Future<Tick?> lastPrice(String symbol) async {
    final reply = await _ask({
      'ticks_history': symbol,
      'end': 'latest',
      'count': 1,
      'style': 'ticks',
    });
    final h = reply['history'] as Map<String, Object?>?;
    final prices = (h?['prices'] as List?)?.cast<num>();
    final times = (h?['times'] as List?)?.cast<num>();
    if (prices == null || prices.isEmpty || times == null || times.isEmpty) {
      return null;
    }
    return Tick(
      symbol: symbol,
      quote: prices.last.toDouble(),
      at: DateTime.fromMillisecondsSinceEpoch(times.last.toInt() * 1000),
    );
  }

  @override
  Stream<Tick> ticks(String symbol) {
    late final StreamController<Tick> out;
    Timer? poller;
    String? subscriptionId;

    Future<void> pollOnce() async {
      try {
        final t = await lastPrice(symbol);
        if (t != null && !out.isClosed) out.add(t);
      } on BrokerException catch (e) {
        if (!out.isClosed) out.addError(e);
      }
    }

    Future<void> start() async {
      try {
        final reply = await _ask({'ticks': symbol, 'subscribe': 1});
        subscriptionId = (reply['subscription'] as Map?)?['id'] as String?;
        if (subscriptionId != null) {
          _streams[subscriptionId!] = out;
          final first = reply['tick'] as Map<String, Object?>?;
          if (first != null && !out.isClosed) out.add(_tick(first));
          return;
        }
      } on BrokerException {
        // Expected without a registered app id: the offering is empty, so
        // streaming is refused for symbols whose history reads perfectly
        // well. Fall through and poll rather than show an empty chart.
      }
      await pollOnce();
      poller = Timer.periodic(pollInterval, (_) => pollOnce());
    }

    out = StreamController<Tick>(
      onListen: start,
      onCancel: () async {
        poller?.cancel();
        final id = subscriptionId;
        if (id != null) {
          _streams.remove(id);
          try {
            await _ask({'forget': id});
          } on BrokerException {
            // Forgetting a subscription on a socket that has already gone is
            // not a failure worth surfacing.
          }
        }
      },
    );
    return out.stream;
  }

  @override
  Future<List<InstrumentInfo>> instruments() async {
    final reply = await _ask({
      'active_symbols': 'brief',
      if (!_pat) 'product_type': 'basic',
    });
    final rows = (reply['active_symbols'] as List?) ?? const [];
    return [
      for (final r in rows.cast<Map<String, Object?>>())
        InstrumentInfo(
          symbol: (r['underlying_symbol'] ?? r['symbol']) as String,
          displayName:
              (r['underlying_symbol_name'] ??
                      r['display_name'] ??
                      r['underlying_symbol'] ??
                      r['symbol'])
                  as String,
          market: r['market'] as String? ?? 'unknown',
          pipSize: _number(r['pip_size'] ?? r['pip']),
        ),
    ];
  }

  /// What Deriv will actually trade on this symbol, in its own words.
  ///
  /// Deriv-specific and deliberately not on [Broker]: it answers a question
  /// only this broker is asked, which is whether the thing being bought is a
  /// contract with a duration or a position with a size. Each entry carries a
  /// `contract_type`, a `contract_category`, the durations allowed and, where
  /// Deriv states it, the minimum stake.
  Future<List<Map<String, Object?>>> contractsFor(String symbol) async {
    final reply = await _ask({
      'contracts_for': symbol,
      'currency': _account?.currency ?? 'USD',
      if (!_pat) 'product_type': 'basic',
    });
    final available =
        (reply['contracts_for'] as Map?)?['available'] as List? ?? const [];
    return available.cast<Map<String, Object?>>();
  }

  @override
  Stream<AccountSnapshot> account() => _accounts.stream;

  @override
  Stream<List<Position>> positions() => _positions.stream;

  @override
  Stream<Settlement> settlements() => _settlements.stream;

  /// The terms every order is priced on. One place, so the quote the trader
  /// agreed to and the order that is bought cannot drift apart.
  Map<String, Object?> _proposalFor(OrderRequest request) => {
    'proposal': 1,
    'amount': request.size,
    'basis': 'stake',
    'contract_type': request.side == Side.buy ? 'CALL' : 'PUT',
    'currency': _account?.currency ?? 'USD',
    'duration': contractMinutes,
    'duration_unit': 'm',
    (_pat ? 'underlying_symbol' : 'symbol'): request.symbol,
  };

  static String _describe(Side side) =>
      '${side == Side.buy ? 'Rise' : 'Fall'}, $contractMinutes minutes';

  @override
  Future<Quote> quote(OrderRequest request) async {
    final reply = await _ask(_proposalFor(request));
    final p = reply['proposal'] as Map<String, Object?>;
    return Quote(
      stake: _number(p['ask_price']) ?? request.size,
      payout: _number(p['payout']),
      currency: _account?.currency ?? 'USD',
      description: _describe(request.side),
    );
  }

  /// Ask the broker what is open, and publish it.
  Future<List<Position>> refreshPositions() async {
    final reply = await _ask({'portfolio': 1});
    final rows =
        ((reply['portfolio'] as Map?)?['contracts'] as List?) ?? const [];
    final open = [
      for (final r in rows.cast<Map<String, Object?>>())
        Position(
          brokerId: '${r['contract_id']}',
          symbol: (r['underlying_symbol'] ?? r['symbol']) as String? ?? '',
          side: (r['contract_type'] as String? ?? '').startsWith('PUT')
              ? Side.sell
              : Side.buy,
          size: _number(r['buy_price']) ?? 0,
          entry: _number(r['buy_price']) ?? 0,
          openedAt: DateTime.fromMillisecondsSinceEpoch(
            ((r['date_start'] as num?)?.toInt() ?? 0) * 1000,
          ),
        ),
    ];
    _positions.add(open);
    return open;
  }

  @override
  Future<OrderAck> place(OrderRequest request) async {
    // Deriv prices first and buys second: `proposal` returns an id and a
    // price, and `buy` accepts that id at a stated maximum. The two-step is
    // not ceremony -- it is what stops a fill at a price nobody agreed to.
    var buySent = false;
    try {
      final proposal = await _ask(_proposalFor(request));
      final p = proposal['proposal'] as Map<String, Object?>;
      final id = p['id'] as String;
      final ask = _number(p['ask_price'])!;
      if (!ask.isFinite || ask <= 0 || ask > request.size + 1e-9) {
        return const OrderAck.refused(
          'Quoted cost exceeds the requested stake or is invalid.',
        );
      }

      // Priced again at the moment of buying, so the price may have moved
      // since the trader saw it. Buying anyway at a worse payout would make
      // the confirmation a formality.
      final agreed = request.minPayout;
      final payout = _number(p['payout']);
      if (agreed != null && (payout == null || payout < agreed - 1e-9)) {
        return OrderAck.refused(
          'The payout fell from ${agreed.toStringAsFixed(2)} to '
          '${payout?.toStringAsFixed(2) ?? 'nothing'} since it was quoted. '
          'Nothing was bought; ask for a new quote.',
        );
      }

      buySent = true;
      final bought = await _ask({'buy': id, 'price': ask});
      final b = bought['buy'] as Map<String, Object?>;
      final contractId = '${b['contract_id']}';
      _lastOpen[contractId] = Position(
        brokerId: contractId,
        symbol: request.symbol,
        side: request.side,
        size: ask,
        entry: _number(b['buy_price']) ?? ask,
        openedAt: DateTime.now(),
      );
      return OrderAck.filled(
        brokerOrderId: '${b['transaction_id']}',
        positionId: '${b['contract_id']}',
        price: _number(b['buy_price']) ?? ask,
      );
    } on BrokerException catch (e) {
      return OrderAck.refused(
        e.toString(),
        uncertain: buySent && e.code == null,
      );
    }
  }

  @override
  Future<OrderAck> close(String positionId) async {
    try {
      final contractId = int.parse(positionId);

      // What the contract cost, asked before it is sold. Deriv's `sell` reply
      // says what it sold for and not what it was bought for, so without this
      // the realised figure could only be inferred from a balance delta --
      // which is a race against every other fill on the account.
      double? paid;
      try {
        final open = await _ask({
          'proposal_open_contract': 1,
          'contract_id': contractId,
        });
        paid = _number((open['proposal_open_contract'] as Map?)?['buy_price']);
      } on BrokerException {
        // Not a reason to refuse to sell. The desk falls back to the entry
        // price it already mirrored, and a position that cannot be closed is
        // far worse than one closed with a figure to reconcile.
      }

      final reply = await _ask({'sell': contractId, 'price': 0});
      final s = reply['sell'] as Map<String, Object?>;
      final soldFor = _number(s['sold_for']);
      return OrderAck.filled(
        brokerOrderId: '${s['transaction_id']}',
        positionId: positionId,
        price: soldFor,
        realised: (soldFor != null && paid != null) ? soldFor - paid : null,
      );
    } on BrokerException catch (e) {
      return OrderAck.refused(e.toString());
    } on FormatException {
      return const OrderAck.refused('That position id is not one of Deriv\'s.');
    }
  }
}
