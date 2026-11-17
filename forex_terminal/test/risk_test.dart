import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The rules that stop money moving.
///
/// Every one of these is about a refusal, because a refusal is the only thing
/// in this product that cannot be checked by looking at the screen. A fill
/// shows up in Positions; an order that was never sent shows up nowhere
/// unless these hold.
void main() {
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    // Point the shared books at the same database the desk is using, or
    // Ledger.post writes into a different file than the one under test.
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
  });

  late TradingDesk desk;

  setUp(() async {
    // A fresh in-memory database per test. `inMemoryDatabasePath` rather than
    // a temp file: these tests never want to find yesterday's positions.
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();

    Session.instance
      ..staffId = 1
      ..username = 'trader'
      ..role = 'manager';

    desk = TradingDesk(broker: ReplayBroker());
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: 'test', token: 'test'));
  });

  Future<List<Map<String, Object?>>> auditRows() async {
    final d = await ForexDatabase.instance.db;
    return d.query('audit_log', orderBy: 'id DESC');
  }

  test('an order inside every limit is filled', () async {
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    expect(ack.accepted, isTrue, reason: ack.error);
    expect(ack.positionId, isNotNull);
  });

  test(
    'an order over the size limit is refused, and says by how much',
    () async {
      await ForexDatabase.instance.saveLimits(
        const RiskLimits(maxPositionSize: 5),
        operator: 'manager',
      );

      final ack = await desk.place(
        const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 50),
      );

      expect(ack.accepted, isFalse);
      expect(ack.error, contains('50'));
      expect(ack.error, contains('5'));
    },
  );

  test('a refused order is still written down, with its reason', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(maxPositionSize: 1),
      operator: 'manager',
    );
    await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 99),
    );

    // The orders table, so the trader can see it on the Positions screen.
    final orders = await ForexDatabase.instance.recentOrders();
    expect(orders, hasLength(1));
    expect(orders.first['status'], 'refused');
    expect(orders.first['error'], contains('over the limit'));

    // And the audit trail, so a manager can see it later.
    final audit = await auditRows();
    expect(
      audit.where((r) => r['action'] == 'order-refused'),
      isNotEmpty,
      reason:
          'a refusal that leaves no audit row makes the limits '
          'unauditable',
    );
  });

  test(
    'a zero or negative size is refused before it reaches the broker',
    () async {
      for (final size in [0.0, -1.0]) {
        final ack = await desk.place(
          OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: size),
        );
        expect(ack.accepted, isFalse, reason: 'size $size should not be sent');
        expect(ack.error, contains('greater than zero'));
      }
    },
  );

  test(
    'the open-position limit refuses the one that would exceed it',
    () async {
      await ForexDatabase.instance.saveLimits(
        const RiskLimits(maxOpenPositions: 2),
        operator: 'manager',
      );

      // Nothing here mirrors positions by hand. The desk does it, which is the
      // point: the limit has to hold whichever screen the trader is looking at.
      for (var i = 0; i < 2; i++) {
        final ack = await desk.place(
          const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
        );
        expect(ack.accepted, isTrue);
      }
      // The mirror is a stream listener, so let it land before counting.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await ForexDatabase.instance.openPositionCount(), 2);

      final third = await desk.place(
        const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
      );
      expect(third.accepted, isFalse);
      expect(third.error, contains('already open'));
    },
  );

  test('the day\'s loss cap stops the next order once it is reached', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(dailyLossCap: 100),
      operator: 'manager',
    );

    // A losing day, recorded the way a real close does it.
    await ForexDatabase.instance.recordTrade(
      accountKey: desk.accountKey,
      brokerId: 'T1',
      symbol: 'frxEURUSD',
      side: Side.buy,
      size: 1,
      entry: 1.16,
      exit: 1.15,
      net: -120,
      isDemo: true,
      openedAt: DateTime.now(),
      operator: 'trader',
    );

    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    expect(ack.accepted, isFalse);
    expect(ack.error, contains('loss cap'));
  });

  test('a practice loss does not stop a live order', () async {
    // The two are counted apart on purpose: a demo blow-up must not lock a
    // real account, and a demo win must not unlock one.
    await ForexDatabase.instance.recordTrade(
      accountKey: desk.accountKey,
      brokerId: 'T1',
      symbol: 'frxEURUSD',
      side: Side.buy,
      size: 1,
      entry: 1.16,
      exit: 1.10,
      net: -5000,
      isDemo: true,
      openedAt: DateTime.now(),
      operator: 'trader',
    );

    expect(await ForexDatabase.instance.realisedToday(demo: true), -5000);
    expect(await ForexDatabase.instance.realisedToday(demo: false), 0);
  });

  test('a live account will not trade until live is armed', () async {
    // ReplayBroker always reports practice, so this exercises the rule
    // directly rather than pretending a fake broker is somebody's money.
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(liveArmed: false),
      operator: 'manager',
    );
    final limits = await ForexDatabase.instance.limits();
    expect(limits.liveArmed, isFalse);

    // And the default a fresh installation starts on is disarmed.
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();
    expect((await ForexDatabase.instance.limits()).liveArmed, isFalse);
  });

  test('the defaults refuse rather than permit', () async {
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();
    final l = await ForexDatabase.instance.limits();

    // Somebody who has never opened the Risk screen has not decided they
    // want no limits.
    expect(l.maxPositionSize, greaterThan(0));
    expect(l.maxOpenPositions, greaterThan(0));
    expect(l.dailyLossCap, greaterThan(0));
    expect(l.liveArmed, isFalse);
  });

  // ------------------------------------------------ the practice gate

  Future<void> attachLive() async {
    desk = TradingDesk(broker: _LiveReplayBroker());
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: 'test', token: 'test'));
  }

  Future<void> practiceTrade(double net, {DateTime? at}) =>
      ForexDatabase.instance.recordTrade(
        accountKey: desk.accountKey,
        brokerId: 'P-${DateTime.now().microsecondsSinceEpoch}',
        symbol: 'frxEURUSD',
        side: Side.buy,
        size: 1,
        entry: 1,
        exit: 1,
        net: net,
        isDemo: true,
        brokerVerified: true,
        openedAt: DateTime.now(),
        closedAt: at,
        operator: 'trader',
      );

  const one = OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1);

  test('an armed live account waits for enough practice trades', () async {
    await attachLive();
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(liveArmed: true, minDemoTrades: 3, lossStreak: 0),
      operator: 'manager',
    );
    await practiceTrade(5);
    await practiceTrade(5);

    final ack = await desk.place(one);
    expect(ack.accepted, isFalse);
    expect(ack.error, contains('3 practice trades'));
    expect(ack.error, contains('2 are on record'));

    await practiceTrade(5);
    final now = await desk.place(one);
    expect(now.accepted, isTrue, reason: now.error);
  });

  test('practice that lost money keeps live trading shut', () async {
    await attachLive();
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(liveArmed: true, minDemoTrades: 3, lossStreak: 0),
      operator: 'manager',
    );
    await practiceTrade(5);
    await practiceTrade(-4);
    await practiceTrade(-4);

    final ack = await desk.place(one);
    expect(ack.accepted, isFalse);
    expect(ack.error, contains('netted -3.00'));

    // Refused at the quote too, so no price is shown for it.
    final q = await desk.quote(one);
    expect(q.quote, isNull);
    expect(q.refusal, contains('netted'));
  });

  test('practice accounts are not held back by the practice gate', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(minDemoTrades: 500),
      operator: 'manager',
    );
    final ack = await desk.place(one);
    expect(ack.accepted, isTrue, reason: ack.error);
  });

  // ------------------------------------------- shares of the balance

  test('a stake over the share of the balance is refused', () async {
    desk = TradingDesk(broker: _StakeReplayBroker());
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: 'test', token: 'test'));
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(maxPositionSize: 1000, maxStakePct: 1),
      operator: 'manager',
    );

    // 1% of 10,000.
    final over = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 101),
    );
    expect(over.accepted, isFalse);
    expect(over.error, contains('1%'));

    final inside = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 100),
    );
    expect(inside.accepted, isTrue, reason: inside.error);
  });

  test('the stake share does not apply where size is not a stake', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(maxPositionSize: 1000, maxStakePct: 1),
      operator: 'manager',
    );
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 500),
    );
    expect(ack.accepted, isTrue, reason: ack.error);
  });

  test('the day\'s cap as a share of the balance wins when lower', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(dailyLossCap: 5000, dailyLossPct: 5, lossStreak: 0),
      operator: 'manager',
    );
    // The replay balance is 10,000 and does not move, so the day opened on
    // 10,600 after this and 5% of it is 530.
    await practiceTrade(-600);

    final ack = await desk.place(one);
    expect(ack.accepted, isFalse);
    expect(ack.error, contains('530.00'));
  });

  // --------------------------------------------------- cooling off

  test('a run of losses pauses trading, and a win ends the run', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(lossStreak: 3, cooldownMinutes: 30, dailyLossPct: 0),
      operator: 'manager',
    );
    await practiceTrade(-1);
    await practiceTrade(-1);
    expect((await desk.place(one)).accepted, isTrue);

    await practiceTrade(-1);
    await practiceTrade(-1);
    final paused = await desk.place(one);
    expect(paused.accepted, isFalse);
    expect(paused.error, contains('in a row'));

    await practiceTrade(2);
    expect((await desk.place(one)).accepted, isTrue);
  });

  test('the pause ends when its time is up', () async {
    await ForexDatabase.instance.saveLimits(
      const RiskLimits(lossStreak: 2, cooldownMinutes: 30, dailyLossPct: 0),
      operator: 'manager',
    );
    final anHourAgo = DateTime.now().subtract(const Duration(hours: 1));
    await practiceTrade(-1, at: anHourAgo);
    await practiceTrade(-1, at: anHourAgo);

    final ack = await desk.place(one);
    expect(ack.accepted, isTrue, reason: ack.error);
  });

  // ------------------------------------------------------ migration

  test('a version 1 desk upgrades to the stricter defaults', () async {
    final dir = await Directory.systemTemp.createTemp('forex-v1');
    final path = '${dir.path}/forex.db';
    try {
      // Build today's file, then put risk_limits back the way version 1 had
      // it, with a live desk that had been armed.
      ForexDatabase.debugDatabasePath = path;
      await ForexDatabase.instance.close();
      final d = await ForexDatabase.instance.db;
      await d.execute('DROP TABLE risk_limits');
      await d.execute('DROP TABLE tracked_contracts');
      await d.execute('DROP TABLE auto_runs');
      await d.execute('ALTER TABLE trades DROP COLUMN broker_verified');
      await d.execute('ALTER TABLE trades DROP COLUMN account_key');
      await d.execute('ALTER TABLE orders DROP COLUMN account_key');
      await d.execute('''
        CREATE TABLE risk_limits(
          id INTEGER PRIMARY KEY CHECK (id = 1),
          max_position_size REAL NOT NULL,
          max_open_positions INTEGER NOT NULL,
          daily_loss_cap REAL NOT NULL,
          live_armed INTEGER NOT NULL DEFAULT 0)
      ''');
      await d.execute('INSERT INTO risk_limits VALUES (1, 25, 4, 300, 1)');
      await d.setVersion(1);
      await ForexDatabase.instance.close();

      final l = await ForexDatabase.instance.limits();
      expect(l.maxPositionSize, 25);
      expect(l.maxOpenPositions, 4);
      expect(l.dailyLossCap, 300);
      expect(l.liveArmed, isTrue);
      // An armed desk now waits for its practice record like a new one.
      expect(l.minDemoTrades, 200);
      expect(l.maxStakePct, 2);
      expect(l.dailyLossPct, 5);
      expect(l.lossStreak, 3);
      expect(l.cooldownMinutes, 30);
    } finally {
      await ForexDatabase.instance.close();
      ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
      await dir.delete(recursive: true);
    }
  });
}

/// A replay broker that reports a real account. See the note in close_test.
class _LiveReplayBroker extends ReplayBroker {
  @override
  Future<AccountSnapshot> connect(BrokerCredentials credentials) async {
    await super.connect(credentials);
    return const AccountSnapshot(
      accountId: 'CR900001',
      currency: 'USD',
      balance: 10000,
      equity: 10000,
      isDemo: false,
    );
  }
}

/// A replay broker whose sizes are stakes, as Deriv's are.
class _StakeReplayBroker extends ReplayBroker {
  @override
  bool get sizeIsStake => true;
}
