import 'models.dart';

export 'models.dart';

/// What the terminal needs from a broker, and nothing else.
///
/// This interface is the point of the whole product. Deriv is the first
/// adapter behind it, but Deriv's open API trades *contracts* rather than
/// spot-FX lots, and the brokers most Ugandan traders actually use sit behind
/// MT5, which publishes no cross-platform API a desktop app may use. Which
/// broker this ends up on is therefore not settled, and every screen, every
/// risk rule and every book entry is written against this and not against
/// whatever is behind it today.
///
/// **A broker is transport, not policy.** It does not read the database, does
/// not know about risk limits, and does not decide whether an order is
/// allowed -- `TradingDesk` does all of that before it ever gets here. An
/// adapter that enforced a rule of its own would be a rule the next adapter
/// silently dropped.
abstract class Broker {
  /// A name for the screens and the audit trail: 'Deriv', 'Replay'.
  String get name;

  /// Whether an account is currently attached.
  bool get isConnected;

  /// Whether the attached account is a practice one. Null until connected --
  /// the caller must not assume 'demo' from a null, which is exactly the
  /// mistake that would arm a live account by accident.
  bool? get isDemo;

  /// Attach an account. Throws [BrokerException] if the broker refuses.
  Future<AccountSnapshot> connect(BrokerCredentials credentials);

  Future<void> disconnect();

  /// Prices for one symbol, until the subscription is cancelled.
  ///
  /// Implementations should prefer a real subscription and fall back to
  /// polling history where the broker will not stream -- a chart that updates
  /// every few seconds is worth more than an empty one, and the caller cannot
  /// tell the difference.
  Stream<Tick> ticks(String symbol);

  /// Bars, newest last.
  Future<List<Candle>> candles(
    String symbol,
    Granularity granularity, {
    int count = 200,
  });

  /// The symbols this account may trade. Empty is a legitimate answer, and
  /// means the account has no offering rather than that the call failed.
  Future<List<InstrumentInfo>> instruments();

  /// The account, whenever the broker says it changed.
  Stream<AccountSnapshot> account();

  /// Open positions, whenever they change.
  ///
  /// An adapter must publish on its own, not only when asked. The desk counts
  /// the open-position limit and the panic close from this, so an adapter
  /// that stayed silent would switch both off without anything looking
  /// wrong.
  Stream<List<Position>> positions();

  /// Positions that ended without the desk closing them: expiries, mostly.
  /// The desk files each one as a trade, which is what the day's loss cap is
  /// counted from.
  Stream<Settlement> settlements();

  /// What [request] would cost and pay, without buying it.
  Future<Quote> quote(OrderRequest request);

  /// Whether an order's size is money at risk -- a stake, all of it lost if
  /// wrong -- rather than units whose result follows the price. It decides
  /// what the ticket calls the field, and whether a limit written as a share
  /// of the balance can be applied to it.
  bool get sizeIsStake;

  /// Send an order. Never throws for a refusal -- a refusal is an
  /// [OrderAck.refused], because it has to be recorded just as carefully as a
  /// fill. Throws only when the connection itself failed.
  ///
  /// If [OrderRequest.minPayout] is set and the price has moved so the order
  /// would now pay less, the adapter refuses rather than filling.
  Future<OrderAck> place(OrderRequest request);

  /// Close one position by its broker id.
  Future<OrderAck> close(String positionId);
}

/// One tradeable thing, as the broker describes it.
class InstrumentInfo {
  const InstrumentInfo({
    required this.symbol,
    required this.displayName,
    required this.market,
    this.pipSize,
    this.digits,
  });

  final String symbol;
  final String displayName;

  /// 'forex', 'synthetic_index', 'cryptocurrency'. Used to group the
  /// watchlist, never to decide behaviour.
  final String market;
  final double? pipSize;
  final int? digits;

  Map<String, Object?> toRow() => {
    'symbol': symbol,
    'display_name': displayName,
    'market': market,
    'pip_size': pipSize,
    'digits': digits,
  };

  static InstrumentInfo fromRow(Map<String, Object?> r) => InstrumentInfo(
    symbol: r['symbol'] as String,
    displayName: r['display_name'] as String,
    market: r['market'] as String? ?? 'unknown',
    pipSize: (r['pip_size'] as num?)?.toDouble(),
    digits: r['digits'] as int?,
  );
}

/// Brokers that can reconcile accepted contracts after a restart.
abstract class RecoverableBroker {
  Future<void> recoverPositions(List<Position> known);
  Future<List<Position>> synchronize();
}
