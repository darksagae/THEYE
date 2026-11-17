import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/deriv_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/trading/automatic.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:forex_terminal/trading/scalping.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';
import 'support/fake_deriv.dart';

void main() {
  late FakeDeriv api;
  late DerivBroker broker;
  late TradingDesk desk;
  late AutomaticTrader auto;
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
  });
  setUp(() async {
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();
    Session.instance
      ..username = 'tester'
      ..role = 'manager'
      ..staffId = 1;
    api = FakeDeriv()..now = DateTime.utc(2026, 11, 17, 12, 0, 3);
    // A real RSI recovery, not a stubbed signal.
    api.closes = [
      for (var i = 0; i < 240; i++) 1 + i * .001,
      for (var i = 0; i < 15; i++) 1.239 - i * .002,
    ];
    api.closes.add(api.closes.last + .006);
    broker = DerivBroker(
      connectTo: (_) => api.socket(),
      sweepInterval: const Duration(hours: 1),
    );
    desk = TradingDesk(broker: broker);
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: '1', token: 'test'));
    auto = AutomaticTrader(desk: desk, clock: () => api.now);
  });
  tearDown(() async {
    auto.dispose();
    await desk.disconnect();
  });
  Future<String?> start({bool live = false}) => auto.start(
    instrument: 'frxEURUSD',
    setup: ScalpStrategy.rsiRecovery,
    amount: 1,
    liveConfirmed: live,
    schedule: false,
  );

  test(
    'no automatic order until explicitly started; stop prevents new entries',
    () async {
      await auto.step();
      expect(api.bought, 0);
      expect(await start(), isNull);
      expect(api.bought, 0);
      auto.stop();
      await auto.step();
      expect(api.bought, 0);
    },
  );
  test(
    'a completed-candle recovery buys once and waits for settlement',
    () async {
      expect(await start(), isNull);
      await auto.step();
      expect(api.bought, 1, reason: auto.status);
      await Future.wait([auto.step(), auto.step()]);
      expect(api.bought, 1);
      api.expire(5000, won: true);
      await auto.step();
      expect(await desk.db.hasTrade('5000'), isTrue);
      await auto.step();
      expect(api.bought, 1, reason: 'same candle cannot buy twice');
      auto.stop();
      expect(await start(), isNull);
      await auto.step();
      expect(api.bought, 1);
    },
  );
  test('stale candles and candles without a signal never buy', () async {
    await start();
    api.stale = true;
    await auto.step();
    expect(api.bought, 0);
    api.stale = false;
    api.closes = List.filled(256, 1.1);
    await auto.step();
    expect(api.bought, 0);
  });
  test('insufficient daily loss budget pauses before sending', () async {
    api.balance = 10;
    await desk.disconnect();
    await desk.connect(const BrokerCredentials(appId: '1', token: 'x'));
    await desk.db.saveLimits(
      const RiskLimits(maxStakePct: 0),
      operator: 'manager',
    );
    expect(await start(), isNull);
    await auto.step();
    expect(api.bought, 0);
    expect(auto.running, isFalse);
    expect(auto.status, contains('2%'));
  });
  test('stop during preflight cannot restart automation', () async {
    api.onRequest = (m) {
      if (m.containsKey('proposal')) auto.stop();
    };
    expect(await start(), contains('cancelled'));
    expect(auto.running, isFalse);
    expect(api.bought, 0);
  });
  test(
    'lost buy reply is uncertain and cannot be retried after reconnect',
    () async {
      await start();
      api.loseBuyReply = true;
      await auto.step();
      expect(api.bought, 1);
      expect(auto.running, isFalse);
      await desk.disconnect();
      api.loseBuyReply = false;
      await desk.connect(const BrokerCredentials(appId: '1', token: 'x'));
      expect(await start(), contains('uncertain'));
      expect(api.bought, 1);
      final manual = await desk.place(
        const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
      );
      expect(manual.accepted, isFalse);
      expect(manual.error, contains('uncertain'));
    },
  );
  test(
    'process restart recovers an accepted contract that expired offline',
    () async {
      final ack = await desk.place(
        const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
      );
      await desk.disconnect();
      api.expire(int.parse(ack.positionId!), won: false);
      final replacement = DerivBroker(
        connectTo: (_) => api.socket(),
        sweepInterval: const Duration(hours: 1),
      );
      final restarted = TradingDesk(broker: replacement);
      await restarted.connect(const BrokerCredentials(appId: '1', token: 'x'));
      expect(await restarted.db.hasTrade(ack.positionId!), isTrue);
      expect(
        await restarted.db.trackedContracts(restarted.accountKey),
        isEmpty,
      );
      await restarted.disconnect();
    },
  );
  test(
    'real account connects, but automation needs confirmation and verified practice',
    () async {
      await desk.disconnect();
      api
        ..virtualFlag = 0
        ..loginId = 'CR123';
      await desk.connect(const BrokerCredentials(appId: '1', token: 'x'));
      expect(desk.account!.isDemo, isFalse);
      expect(await start(), contains('confirmation'));
      expect(await start(live: true), contains('armed'));
      await desk.db.saveLimits(
        const RiskLimits(liveArmed: true, minDemoTrades: 0),
        operator: 'manager',
      );
      expect(await start(live: true), contains('200 broker-verified'));
      expect(api.bought, 0);
    },
  );
  test(
    'eligible real account uses the same execution and reconciliation path',
    () async {
      for (var i = 0; i < 200; i++) {
        await desk.db.recordTrade(
          brokerId: 'practice-$i',
          symbol: 'frxEURUSD',
          side: Side.buy,
          size: 1,
          entry: 1,
          exit: 2,
          net: .9,
          isDemo: true,
          brokerVerified: true,
          accountKey: desk.accountKey,
          openedAt: DateTime.now(),
          operator: 'test',
        );
      }
      await desk.disconnect();
      api
        ..virtualFlag = 0
        ..loginId = 'CR123';
      await desk.connect(const BrokerCredentials(appId: '1', token: 'x'));
      await desk.db.saveLimits(
        const RiskLimits(liveArmed: true),
        operator: 'manager',
      );
      expect(await start(live: true), isNull);
      await auto.step();
      expect(api.bought, 1, reason: auto.status);
      api.expire(5000, won: true);
      await auto.step();
      final rows = await (await desk.db.db).query(
        'trades',
        where: 'broker_id = ?',
        whereArgs: ['5000'],
      );
      expect(rows.single['is_demo'], 0);
      expect(rows.single['account_key'], 'Deriv:CR123');
      expect(await (await desk.db.db).query('journal_entries'), hasLength(1));
    },
  );
  test('simultaneous manual requests cannot bypass the position cap', () async {
    await desk.db.saveLimits(
      const RiskLimits(maxOpenPositions: 1),
      operator: 'manager',
    );
    final acks = await Future.wait(
      List.generate(
        4,
        (_) => desk.place(
          const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
        ),
      ),
    );
    expect(acks.where((a) => a.accepted), hasLength(1));
    expect(api.bought, 1);
  });
}
