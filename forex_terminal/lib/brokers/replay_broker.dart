import 'dart:async';
import 'dart:math';

import '../instruments.dart';
import 'broker.dart';

/// A broker that trades nothing and invents its prices from a fixed seed.
///
/// This is not a lesser product hiding behind an interface -- it is how the
/// rest of the terminal is provable. The risk rules, the P&L arithmetic, the
/// chart painter and every screen can be tested and photographed against it
/// with no credential, no network and no money, and it produces the same
/// prices on every run, so a test that passes today passes in CI tomorrow.
///
/// Two rules keep it honest:
///
///  * It never claims to be live. [isDemo] is always true, so nothing built
///    on it can arm the live band by accident.
///  * Its fills are immediate and its spread is zero. That flatters a
///    strategy, so nothing here should ever be read as a backtest. It exists
///    to exercise the plumbing, not to say whether an idea makes money.
class ReplayBroker implements Broker {
  ReplayBroker({
    this.seed = 20260904,
    this.tickInterval = const Duration(milliseconds: 700),
    Map<String, double>? startingPrices,
  }) : _start = startingPrices ?? _offering;

  /// A desk's worth of instruments, not a sample of five.
  ///
  /// The five it used to carry were the reason the product looked like a
  /// five-pair terminal in every screenshot: the demo, the tests and the
  /// screenshot sweep all run on this broker, so this list *is* what the
  /// product appears to offer. Seven majors, six crosses and gold — which is
  /// the most-traded instrument in retail FX and was missing entirely.
  static const _offering = {
    'frxEURUSD': 1.16153,
    'frxGBPUSD': 1.35197,
    'frxUSDJPY': 156.239,
    'frxUSDCHF': 0.79412,
    'frxUSDCAD': 1.38104,
    'frxAUDUSD': 0.63985,
    'frxNZDUSD': 0.58712,
    'frxEURGBP': 0.85913,
    'frxEURJPY': 181.523,
    'frxGBPJPY': 211.294,
    'frxAUDJPY': 99.961,
    'frxEURAUD': 1.81531,
    'frxCADJPY': 113.132,
    'frxXAUUSD': 3184.50,
  };

  final int seed;
  final Duration tickInterval;
  final Map<String, double> _start;

  final _accounts = StreamController<AccountSnapshot>.broadcast();
  final _positions = StreamController<List<Position>>.broadcast();
  final List<Position> _open = [];

  AccountSnapshot? _account;
  int _nextId = 1;

  @override
  String get name => 'Replay';

  @override
  bool get isConnected => _account != null;

  @override
  bool? get isDemo => _account == null ? null : true;

  /// A random walk that is the same walk every time, so a chart drawn in a
  /// test looks like the chart drawn in the screenshot.
  double _priceAt(String symbol, int step) {
    final base = _start[symbol] ?? 1.0;
    final rng = Random(seed ^ symbol.hashCode);
    var price = base;
    // The scale follows the quote: a 156-yen pair must not wander in the
    // same absolute steps as a 1.16 euro one.
    final scale = base * 0.00012;
    for (var i = 0; i <= step; i++) {
      price += (rng.nextDouble() - 0.5) * scale;
    }
    return price;
  }

  @override
  Future<AccountSnapshot> connect(BrokerCredentials credentials) async {
    _account = const AccountSnapshot(
      accountId: 'REPLAY-0001',
      currency: 'USD',
      balance: 10000,
      equity: 10000,
      isDemo: true,
    );
    _accounts.add(_account!);
    return _account!;
  }

  @override
  Future<void> disconnect() async {
    _account = null;
    _open.clear();
  }

  @override
  Future<List<Candle>> candles(
    String symbol,
    Granularity granularity, {
    int count = 200,
  }) async {
    final now = DateTime.now();
    final out = <Candle>[];
    for (var i = count - 1; i >= 0; i--) {
      final at = now.subtract(Duration(seconds: granularity.seconds * i));
      final step = count - i;
      final o = _priceAt(symbol, step * 4);
      final c = _priceAt(symbol, step * 4 + 3);
      final a = _priceAt(symbol, step * 4 + 1);
      final b = _priceAt(symbol, step * 4 + 2);
      out.add(
        Candle(
          at: at,
          open: o,
          close: c,
          high: [o, c, a, b].reduce(max),
          low: [o, c, a, b].reduce(min),
        ),
      );
    }
    return out;
  }

  @override
  Stream<Tick> ticks(String symbol) {
    var step = 100000;
    return Stream.periodic(tickInterval, (_) {
      step++;
      final q = _priceAt(symbol, step);
      return Tick(symbol: symbol, quote: q, at: DateTime.now());
    });
  }

  @override
  Future<List<InstrumentInfo>> instruments() async => [
    for (final s in _start.keys)
      InstrumentInfo(
        symbol: s,
        // Named by the one helper every screen uses, rather than by a
        // substring here. Two spellings of one instrument in one window is
        // exactly the bug this replaced.
        displayName: symbolLabel(s),
        market: s.contains('XAU') ? 'commodities' : 'forex',
        pipSize: s.contains('XAU')
            ? 0.01
            : s.contains('JPY')
            ? 0.001
            : 0.00001,
        digits: digitsFor(s),
      ),
  ];

  @override
  Stream<AccountSnapshot> account() => _accounts.stream;

  @override
  Stream<List<Position>> positions() => _positions.stream;

  /// Replay positions never expire; they end only when closed.
  final _settlements = StreamController<Settlement>.broadcast();

  @override
  Stream<Settlement> settlements() => _settlements.stream;

  @override
  bool get sizeIsStake => false;

  @override
  Future<Quote> quote(OrderRequest request) async => Quote(
    stake: request.size,
    currency: _account?.currency ?? 'USD',
    // No fixed payout: the result is the price difference times the size.
    // Saying so is better than inventing a break-even rate.
    description:
        '${request.side == Side.buy ? 'Long' : 'Short'}, '
        'result follows the price',
  );

  @override
  Future<OrderAck> place(OrderRequest request) async {
    final price = _priceAt(request.symbol, 100000);
    final id = 'REPLAY-${_nextId++}';
    _open.add(
      Position(
        brokerId: id,
        symbol: request.symbol,
        side: request.side,
        size: request.size,
        entry: price,
        current: price,
        profit: 0,
        openedAt: DateTime.now(),
      ),
    );
    _positions.add(List.unmodifiable(_open));
    return OrderAck.filled(brokerOrderId: id, positionId: id, price: price);
  }

  @override
  Future<OrderAck> close(String positionId) async {
    final i = _open.indexWhere((p) => p.brokerId == positionId);
    if (i < 0) return const OrderAck.refused('No such position.');
    final p = _open.removeAt(i);
    _positions.add(List.unmodifiable(_open));
    final out = _priceAt(p.symbol, 100050);
    // A price difference, sized and signed by the side. This is the spot-FX
    // shape of the arithmetic; Deriv's is a subtraction of a stake, which is
    // exactly why the number is computed by the adapter and not by the desk.
    final realised = (out - p.entry) * p.size * (p.side == Side.buy ? 1 : -1);
    return OrderAck.filled(
      brokerOrderId: positionId,
      positionId: positionId,
      price: out,
      realised: realised,
    );
  }
}
