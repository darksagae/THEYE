import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/deriv_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// The Deriv adapter against a fake Deriv, through the desk.
///
/// These exist because the live path shipped with none of this working:
/// nothing ever asked Deriv what was open, so the Positions screen was empty,
/// the panic key closed nothing and the open-position limit counted zero; a
/// contract that expired was never filed, so the day's loss cap read nothing
/// while the account lost; and the balance was the one seen at sign-in. The
/// replay broker could not have caught any of it -- it never expires and
/// publishes on every fill.
void main() {
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
  });

  late _FakeDeriv deriv;
  late DerivBroker broker;
  late TradingDesk desk;

  setUp(() async {
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();
    Session.instance
      ..staffId = 1
      ..username = 'trader'
      ..role = 'manager';

    deriv = _FakeDeriv();
    broker = DerivBroker(
      connectTo: (_) => deriv.socket(),
      // The tests drive every sweep by hand; the clock never does.
      sweepInterval: const Duration(hours: 1),
      // A contract's own watch, though, runs as it would: quickly.
      watchInterval: const Duration(milliseconds: 20),
    );
    desk = TradingDesk(broker: broker);
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: '1', token: 'x'));
    // Let the sweep that connect() starts on its own finish first.
    await _settle();
  });

  tearDown(() => desk.disconnect());

  const ten = OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 10);

  Future<int> tradeCount() async =>
      (await (await ForexDatabase.instance.db).query('trades')).length;

  test(
    'what is open at Deriv reaches the desk without a screen asking',
    () async {
      final ack = await desk.place(ten);
      expect(ack.accepted, isTrue, reason: ack.error);

      await broker.sweep();
      await _until(
        () async => await ForexDatabase.instance.openPositionCount() == 1,
      );

      final open = await ForexDatabase.instance.openPositions();
      expect(open.single.brokerId, ack.positionId);
      expect(open.single.entry, 10);
    },
  );

  test(
    'a contract that expires is filed, and counts against the cap',
    () async {
      await ForexDatabase.instance.saveLimits(
        const RiskLimits(dailyLossCap: 10),
        operator: 'manager',
      );
      final ack = await desk.place(ten);
      expect(ack.accepted, isTrue, reason: ack.error);
      await broker.sweep();

      deriv.expire(int.parse(ack.positionId!), won: false);
      await broker.sweep();
      await _until(() async => await tradeCount() == 1);

      final trade = (await (await ForexDatabase.instance.db).query(
        'trades',
      )).single;
      expect(trade['broker_id'], ack.positionId);
      expect(trade['net'], -10);
      expect(trade['note'], 'settled at expiry');
      expect(await ForexDatabase.instance.openPositionCount(), 0);

      // The balance the limits are measured against moved with it.
      await _until(() async => desk.account!.balance == 990);

      // And the cap now holds, which it could not while expiries went unfiled.
      final next = await desk.place(ten);
      expect(next.accepted, isFalse);
      expect(next.error, contains('loss cap'));
    },
  );

  test('a winning expiry is filed with Deriv\'s own profit', () async {
    final ack = await desk.place(ten);
    await broker.sweep();
    deriv.expire(int.parse(ack.positionId!), won: true);
    await broker.sweep();
    await _until(() async => await tradeCount() == 1);

    final trade = (await (await ForexDatabase.instance.db).query(
      'trades',
    )).single;
    expect(trade['net'], closeTo(9, 1e-9));
    expect(trade['exit'], closeTo(19, 1e-9));
  });

  test(
    'the quote says what winning pays and how often it must happen',
    () async {
      final result = await desk.quote(ten);
      final q = result.quote;
      expect(q, isNotNull, reason: result.refusal);
      expect(q!.stake, 10);
      expect(q.payout, 19);
      expect(q.profitIfRight, 9);
      // 10 / 19: right more than half the time just to stand still.
      expect(q.breakEvenWinRate, closeTo(0.526, 0.001));
      expect(deriv.bought, 0);
    },
  );

  test('a payout that fell after the quote is not bought', () async {
    final q = (await desk.quote(ten)).quote!;
    deriv.payoutFactor = 1.7;

    final ack = await desk.place(ten.withMinPayout(q.payout));

    expect(ack.accepted, isFalse);
    expect(ack.error, contains('payout fell'));
    expect(deriv.bought, 0);
  });

  test('a stake over the share of the balance is refused', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(maxPositionSize: 1000),
      operator: 'manager',
    );
    // 2% of 1,000 is 20.
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 25),
    );
    expect(ack.accepted, isFalse);
    expect(ack.error, contains('2%'));
    expect(deriv.bought, 0);
  });

  const fiveTicks = OrderRequest(
    symbol: '1HZ25V',
    side: Side.buy,
    size: 1,
    duration: ContractDuration.ticks(5),
  );

  test('a contract is priced and bought for the length asked', () async {
    final ack = await desk.place(fiveTicks);
    expect(ack.accepted, isTrue, reason: ack.error);

    expect(deriv.lastProposal!['contract_type'], 'CALL');
    expect(deriv.lastProposal!['symbol'], '1HZ25V');
    expect(deriv.lastProposal!['duration'], 5);
    expect(deriv.lastProposal!['duration_unit'], 't');
  });

  test('an order that names no length is bought for five minutes', () async {
    // What the order ticket has always bought, so it still does.
    await desk.place(ten);
    expect(deriv.lastProposal!['duration'], 5);
    expect(deriv.lastProposal!['duration_unit'], 'm');
  });

  test(
    'a tick contract is filed as it ends, without waiting for a sweep',
    () async {
      final ack = await desk.place(fiveTicks);
      expect(ack.accepted, isTrue, reason: ack.error);
      deriv.expire(int.parse(ack.positionId!), won: true);

      // No sweep is run: the watch the purchase started asks after the
      // contract itself, so a strategy hears the result in about a second
      // rather than at the next four-second sweep.
      final filed = await desk.settled(
        ack.positionId!,
        timeout: const Duration(seconds: 2),
      );
      expect(filed, isNotNull);
      expect(filed!.won, isTrue);
      expect(filed.settlement.realised, closeTo(0.9, 1e-9));
      expect(await tradeCount(), 1);
    },
  );

  test(
    'a contract the watch and the sweep both see end is filed once',
    () async {
      var published = 0;
      final sub = broker.settlements().listen((_) => published++);
      addTearDown(sub.cancel);

      final ack = await desk.place(fiveTicks);
      await broker.sweep();
      deriv.expire(int.parse(ack.positionId!), won: false);
      // Both paths at once: the sweep sees it leave the portfolio while the
      // watch is asking after it.
      await broker.sweep();
      await _until(() async => await tradeCount() == 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(published, 1);
      expect(await tradeCount(), 1);
    },
  );

  test('a contract sold by hand and then seen leaving is filed once', () async {
    final ack = await desk.place(ten);
    await broker.sweep();
    await _until(
      () async => await ForexDatabase.instance.openPositionCount() == 1,
    );

    final closed = await desk.close(ack.positionId!);
    expect(closed.accepted, isTrue, reason: closed.error);

    // The next sweep sees it gone from the portfolio and asks how it ended.
    await broker.sweep();
    await _settle();

    expect(await tradeCount(), 1);
  });
}

/// Wait out whatever the desk is doing in the background.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

Future<void> _until(Future<bool> Function() done) async {
  for (var i = 0; i < 200; i++) {
    if (await done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out');
}

/// Epoch seconds, as Deriv sends them. Today's, so the day's cap counts them.
int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Just enough of Deriv's API to trade five-minute contracts against.
class _FakeDeriv {
  double balance = 1000;
  double payoutFactor = 1.9;
  int bought = 0;
  int _next = 5000;

  /// The last `proposal` asked for, as sent.
  Map<String, Object?>? lastProposal;

  final Map<int, Map<String, Object?>> _contracts = {};

  WebSocketChannel socket() => _FakeSocket(this);

  void expire(int id, {required bool won}) {
    final c = _contracts[id]!;
    final sell = won ? c['payout']! as double : 0.0;
    c
      ..['is_sold'] = 1
      ..['sell_price'] = sell
      ..['profit'] = sell - (c['buy_price']! as double)
      ..['sell_time'] = _now();
    balance += sell;
  }

  Map<String, Object?> answer(Map<String, Object?> m) {
    if (m.containsKey('authorize')) {
      return {
        'msg_type': 'authorize',
        'authorize': {
          'loginid': 'VRTC100',
          'currency': 'USD',
          'balance': balance,
          'is_virtual': 1,
        },
      };
    }
    if (m.containsKey('active_symbols')) {
      return {'msg_type': 'active_symbols', 'active_symbols': <Object>[]};
    }
    if (m.containsKey('balance')) {
      return {
        'msg_type': 'balance',
        'balance': {'balance': balance, 'currency': 'USD'},
      };
    }
    if (m.containsKey('portfolio')) {
      return {
        'msg_type': 'portfolio',
        'portfolio': {
          'contracts': [
            for (final c in _contracts.values)
              if (c['is_sold'] == 0) c,
          ],
        },
      };
    }
    if (m.containsKey('proposal_open_contract')) {
      return {
        'msg_type': 'proposal_open_contract',
        'proposal_open_contract': _contracts[m['contract_id']] ?? {},
      };
    }
    if (m.containsKey('proposal')) {
      lastProposal = m;
      final stake = (m['amount']! as num).toDouble();
      return {
        'msg_type': 'proposal',
        'proposal': {
          'id': 'P${m['contract_type']}',
          'ask_price': stake,
          'payout': stake * payoutFactor,
          'contract_type': m['contract_type'],
          'underlying': m['symbol'],
        },
      };
    }
    if (m.containsKey('buy')) {
      final price = (m['price']! as num).toDouble();
      final id = _next++;
      bought++;
      balance -= price;
      _contracts[id] = {
        'contract_id': id,
        'contract_type': (m['buy']! as String).substring(1),
        'symbol': 'frxEURUSD',
        'underlying': 'frxEURUSD',
        'buy_price': price,
        'payout': price * payoutFactor,
        'date_start': _now(),
        'is_sold': 0,
      };
      return {
        'msg_type': 'buy',
        'buy': {
          'contract_id': id,
          'transaction_id': id + 1,
          'buy_price': price,
        },
      };
    }
    if (m.containsKey('sell')) {
      final c = _contracts[m['sell']]!;
      const soldFor = 6.0;
      c
        ..['is_sold'] = 1
        ..['sell_price'] = soldFor
        ..['profit'] = soldFor - (c['buy_price']! as double)
        ..['sell_time'] = _now();
      balance += soldFor;
      return {
        'msg_type': 'sell',
        'sell': {'sold_for': soldFor, 'transaction_id': 99},
      };
    }
    return {
      'msg_type': 'error',
      'error': {'code': 'UnknownCall', 'message': 'not faked: ${m.keys}'},
    };
  }
}

class _FakeSocket with StreamChannelMixin<dynamic> implements WebSocketChannel {
  _FakeSocket(this._deriv);

  final _FakeDeriv _deriv;
  final _replies = StreamController<dynamic>();
  late final _sink = _FakeSink(this);

  @override
  Stream<dynamic> get stream => _replies.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();

  void _receive(String raw) {
    final m = jsonDecode(raw) as Map<String, Object?>;
    _replies.add(jsonEncode({..._deriv.answer(m), 'req_id': m['req_id']}));
  }
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._socket);
  final _FakeSocket _socket;

  @override
  void add(dynamic data) => _socket._receive(data as String);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    await _socket._replies.close();
  }

  @override
  Future<void> get done => _socket._replies.done;
}
