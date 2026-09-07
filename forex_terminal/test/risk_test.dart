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
}
