/// The vocabulary every broker is translated into.
///
/// Deliberately not a copy of any one broker's wire format. Deriv speaks of
/// contracts and payouts, cTrader of positions and volume in cents, MT5 of
/// lots -- and a screen written against any one of those cannot be shown the
/// others. These are the terms the product thinks in; each adapter is
/// responsible for the arithmetic that gets its broker into them.
library;

/// One price, at one moment.
class Tick {
  const Tick({
    required this.symbol,
    required this.quote,
    required this.at,
    this.bid,
    this.ask,
  });

  final String symbol;

  /// The mid price, and the one everything is drawn from. A broker that only
  /// publishes a single number puts it here and leaves [bid] and [ask] null,
  /// which is honest: inventing a spread would put a number on the screen
  /// that nobody would trade at.
  final double quote;

  final double? bid;
  final double? ask;
  final DateTime at;

  /// Null when the broker did not say. Callers must not treat a missing
  /// spread as zero.
  double? get spread => (bid == null || ask == null) ? null : ask! - bid!;

  @override
  String toString() => 'Tick($symbol $quote @ $at)';
}

/// One bar.
class Candle {
  const Candle({
    required this.at,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
  });

  final DateTime at;
  final double open;
  final double high;
  final double low;
  final double close;

  bool get isUp => close >= open;

  Map<String, Object?> toRow(String symbol, int granularitySeconds) => {
    'symbol': symbol,
    'granularity': granularitySeconds,
    'at': at.millisecondsSinceEpoch ~/ 1000,
    'open': open,
    'high': high,
    'low': low,
    'close': close,
  };

  static Candle fromRow(Map<String, Object?> r) => Candle(
    at: DateTime.fromMillisecondsSinceEpoch((r['at'] as int) * 1000),
    open: (r['open'] as num).toDouble(),
    high: (r['high'] as num).toDouble(),
    low: (r['low'] as num).toDouble(),
    close: (r['close'] as num).toDouble(),
  );
}

/// Bar width. The values are seconds, because that is what every broker's
/// history call actually wants.
enum Granularity {
  m1(60, '1m'),
  m5(300, '5m'),
  m15(900, '15m'),
  h1(3600, '1h'),
  h4(14400, '4h'),
  d1(86400, '1d');

  const Granularity(this.seconds, this.label);
  final int seconds;
  final String label;
}

/// Which way a position faces.
enum Side {
  buy('BUY'),
  sell('SELL');

  const Side(this.label);
  final String label;

  Side get opposite => this == buy ? sell : buy;
}

/// A position the trader holds, as the broker currently reports it.
class Position {
  const Position({
    required this.brokerId,
    required this.symbol,
    required this.side,
    required this.size,
    required this.entry,
    required this.openedAt,
    this.current,
    this.profit,
  });

  /// The broker's own id. This is what a close instruction names, so it is
  /// carried rather than a local row id -- closing the wrong position because
  /// two ids drifted apart is the worst bug this product could have.
  final String brokerId;
  final String symbol;
  final Side side;

  /// In the instrument's own units -- lots, stake, contracts. The adapter
  /// says what those are; the product only adds and compares them.
  final double size;
  final double entry;
  final double? current;

  /// Unrealised, in the account currency, as the broker computes it. Not
  /// recalculated locally: a locally-derived P&L that disagrees with the
  /// broker's is worse than no number at all.
  final double? profit;
  final DateTime openedAt;
}

/// How a fixed-payout contract is measured: in ticks (each price the
/// instrument publishes) or in minutes.
///
/// The unit is part of the strategy, not a detail of it. Five ticks on an
/// index that publishes every second is about five seconds; five minutes is
/// sixty times longer, and a rule tested on one is a different rule on the
/// other.
enum DurationUnit {
  ticks('t', 'tick', 'ticks'),
  minutes('m', 'minute', 'minutes');

  const DurationUnit(this.code, this.singular, this.plural);

  /// The broker's own letter for it: Deriv's `duration_unit`.
  final String code;
  final String singular;
  final String plural;
}

/// How long one contract runs.
class ContractDuration {
  const ContractDuration(this.amount, this.unit);
  const ContractDuration.ticks(this.amount) : unit = DurationUnit.ticks;
  const ContractDuration.minutes(this.amount) : unit = DurationUnit.minutes;

  final int amount;
  final DurationUnit unit;

  /// For a person: '5 ticks', '15 minutes'.
  String get label => '$amount ${amount == 1 ? unit.singular : unit.plural}';

  /// For a database row: '5t', '15m'.
  String get code => '$amount${unit.code}';

  /// The inverse of [code]. Null for anything else, including the empty
  /// string an order placed before durations existed carries.
  static ContractDuration? parse(String? code) {
    if (code == null || code.length < 2) return null;
    final amount = int.tryParse(code.substring(0, code.length - 1));
    if (amount == null || amount <= 0) return null;
    for (final u in DurationUnit.values) {
      if (code.endsWith(u.code)) return ContractDuration(amount, u);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ContractDuration && other.amount == amount && other.unit == unit;

  @override
  int get hashCode => Object.hash(amount, unit);

  @override
  String toString() => label;
}

/// What the trader is asking for.
class OrderRequest {
  const OrderRequest({
    required this.symbol,
    required this.side,
    required this.size,
    this.stopLoss,
    this.takeProfit,
    this.reference,
    this.minPayout,
    this.duration,
    this.strategy,
  });

  final String symbol;
  final Side side;
  final double size;
  final double? stopLoss;
  final double? takeProfit;

  /// The local `orders` row this belongs to, so an acknowledgement or a
  /// rejection can be filed against the attempt that caused it.
  final String? reference;

  /// The payout the trader was shown and agreed to. An adapter that prices
  /// again at the moment of buying must refuse if the new price pays less --
  /// otherwise the confirmation was of a number nobody traded at.
  final double? minPayout;

  /// How long a fixed-payout contract should run. Null means the adapter's
  /// own default, which is what the order ticket has always bought.
  final ContractDuration? duration;

  /// Which strategy sent this, by its id. Null for an order a person placed
  /// from the ticket. Carried through to the trade it becomes, so each
  /// strategy's record can be read on its own.
  final String? strategy;

  OrderRequest withMinPayout(double? payout) => OrderRequest(
    symbol: symbol,
    side: side,
    size: size,
    stopLoss: stopLoss,
    takeProfit: takeProfit,
    reference: reference,
    minPayout: payout,
    duration: duration,
    strategy: strategy,
  );

  /// The same order, filed under [ref]. Everything else is carried, because
  /// a field dropped between the desk and the broker is a term the trader
  /// agreed to and was not given.
  OrderRequest withReference(String ref) => OrderRequest(
    symbol: symbol,
    side: side,
    size: size,
    stopLoss: stopLoss,
    takeProfit: takeProfit,
    reference: ref,
    minPayout: minPayout,
    duration: duration,
    strategy: strategy,
  );
}

/// What an order would cost and pay, asked before it is sent.
///
/// For a fixed-payout contract every field is set, and [breakEvenWinRate] is
/// the number this whole object exists to put in front of the trader: how
/// often they must be right just to stand still. For a position whose result
/// follows the price there is no fixed payout, and the nullable fields say so
/// rather than inventing one.
class Quote {
  const Quote({
    required this.stake,
    required this.currency,
    required this.description,
    this.payout,
  });

  /// What is at risk. On a fixed-payout contract, all of it is lost if wrong.
  final double stake;
  final String currency;

  /// Returned in full if right, stake included. Null when the result is not
  /// fixed in advance.
  final double? payout;

  /// What is being bought, in words: 'Rise, 5 minutes'.
  final String description;

  double? get profitIfRight => payout == null ? null : payout! - stake;

  /// The fraction of trades that must win for the account to stand still:
  /// stake / payout. At a payout of 1.9x that is 52.6%, and a coin flip loses.
  double? get breakEvenWinRate =>
      (payout == null || payout! <= 0) ? null : stake / payout!;
}

/// A position that ended without this desk closing it -- a contract that ran
/// to expiry, most often.
///
/// Every figure is the broker's own. A desk that recorded only the trades it
/// closed by hand would miss every one that settled on its own, and on a
/// broker whose contracts expire in minutes that is almost all of them: the
/// day's loss cap would read nothing while the account emptied.
class Settlement {
  const Settlement({
    required this.brokerId,
    required this.symbol,
    required this.side,
    required this.size,
    required this.entry,
    required this.exit,
    required this.realised,
    required this.openedAt,
    required this.closedAt,
  });

  final String brokerId;
  final String symbol;
  final Side side;
  final double size;
  final double entry;
  final double exit;

  /// What the account gained or lost, in its own currency.
  final double realised;
  final DateTime openedAt;
  final DateTime closedAt;
}

/// What came back. An order that was refused is still an answer, and is
/// recorded exactly like one that was filled.
class OrderAck {
  const OrderAck.filled({
    required this.brokerOrderId,
    required this.price,
    this.positionId,
    this.realised,
  }) : accepted = true,
       error = null;

  const OrderAck.refused(this.error)
    : accepted = false,
      brokerOrderId = null,
      price = null,
      positionId = null,
      realised = null;

  final bool accepted;
  final String? brokerOrderId;
  final String? positionId;
  final double? price;

  /// What the account actually gained or lost, when this ack closed a
  /// position. Null on an opening order, and null when the broker did not
  /// say.
  ///
  /// The adapter fills this in because only the adapter can: Deriv sells a
  /// contract for a sum and the stake is what it cost, so realised is one
  /// subtraction, while a spot broker's is a price difference multiplied by
  /// a size and signed by the side. A desk that did that arithmetic itself
  /// would be doing it right for one broker and wrong for the next.
  final double? realised;

  /// Why not, in words a trader can act on. Never null when [accepted] is
  /// false; never non-null when it is true.
  final String? error;
}

/// The account, as of the last thing the broker said about it.
class AccountSnapshot {
  const AccountSnapshot({
    required this.accountId,
    required this.currency,
    required this.balance,
    required this.isDemo,
    this.equity,
    this.margin,
    this.freeMargin,
  });

  final String accountId;
  final String currency;
  final double balance;
  final double? equity;
  final double? margin;
  final double? freeMargin;

  /// The single most important flag in this product. It decides whether the
  /// shell wears its red band, and it comes from the broker rather than from
  /// anything the trader typed -- a demo account that says it is live is a
  /// nuisance; a live account that says it is demo is somebody's money.
  final bool isDemo;

  /// The same account with a new balance. The practice flag is carried over
  /// and never re-derived: a balance update must not be able to change it.
  AccountSnapshot withBalance(double next) => AccountSnapshot(
    accountId: accountId,
    currency: currency,
    balance: next,
    isDemo: isDemo,
    equity: equity,
    margin: margin,
    freeMargin: freeMargin,
  );
}

/// What an adapter needs to open a connection. Only the account id is ever
/// written down; see the note on `flutter_secure_storage` in the pubspec.
class BrokerCredentials {
  const BrokerCredentials({
    required this.appId,
    required this.token,
    this.label,
  });

  final String appId;
  final String token;
  final String? label;
}

/// Thrown when the broker refuses or the connection fails. Carries the
/// broker's own code where there was one, because that is what a support
/// conversation will be about.
class BrokerException implements Exception {
  const BrokerException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => code == null ? message : '$code: $message';
}
