import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// What happens to the money after a position is closed.
///
/// These exist because the product shipped a `close()` whose own doc comment
/// said it put the trade in the books and which in fact wrote one audit row
/// and nothing else -- no journal row, no ledger lines, and the closed
/// position left sitting in the table the open-position limit is counted
/// from. Nothing caught it: the seeded journal is written by the seeder, so
/// every screen looked right.
void main() {
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
  });

  late TradingDesk desk;

  Future<void> startOn(Broker broker) async {
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await ForexDatabase.instance.close();

    Session.instance
      ..staffId = 1
      ..username = 'trader'
      ..role = 'manager';

    desk = TradingDesk(broker: broker);
    TradingDesk.use(desk);
    await desk.connect(const BrokerCredentials(appId: 'test', token: 'test'));
  }

  setUp(() => startOn(ReplayBroker()));

  Future<List<Map<String, Object?>>> rows(String table) async =>
      (await ForexDatabase.instance.db).query(table);

  test('a closed position becomes a trade, and leaves the mirror', () async {
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 2),
    );
    expect(ack.accepted, isTrue, reason: ack.error);

    final open = await ForexDatabase.instance.openPositions();
    expect(open, hasLength(1));
    final entry = open.single.entry;

    final closed = await desk.close(ack.positionId!);
    expect(closed.accepted, isTrue, reason: closed.error);

    final trades = await rows('trades');
    expect(trades, hasLength(1));
    final t = trades.single;
    expect(t['broker_id'], ack.positionId);
    expect(t['symbol'], 'frxEURUSD');
    expect(t['side'], 'BUY');
    expect((t['size'] as num).toDouble(), 2);
    expect((t['entry'] as num).toDouble(), closeTo(entry, 1e-9));
    expect((t['exit'] as num).toDouble(), closeTo(closed.price!, 1e-9));

    // The arithmetic, done here rather than trusted: a long of two units
    // makes the price difference twice over.
    expect(
      (t['net'] as num).toDouble(),
      closeTo((closed.price! - entry) * 2, 1e-9),
    );
    // Nothing was charged, so gross and net agree.
    expect(
      (t['gross'] as num).toDouble(),
      closeTo((t['net'] as num).toDouble(), 1e-9),
    );

    // And the limit counts what is actually open.
    expect(await ForexDatabase.instance.openPositionCount(), 0);
  });

  test('a sell that fell is a loss, not a gain', () async {
    // The same walk, faced the other way. If the sign were dropped anywhere
    // between the broker and the books, one of these two tests would still
    // pass, which is why both are here.
    final buy = await desk.place(
      const OrderRequest(symbol: 'frxGBPUSD', side: Side.buy, size: 1),
    );
    final buyClose = await desk.close(buy.positionId!);

    final sell = await desk.place(
      const OrderRequest(symbol: 'frxGBPUSD', side: Side.sell, size: 1),
    );
    final sellClose = await desk.close(sell.positionId!);
    expect(sellClose.accepted, isTrue);

    final trades = await rows('trades');
    final byId = {for (final t in trades) t['broker_id']: t};
    final long = (byId[buy.positionId]!['net'] as num).toDouble();
    final short = (byId[sell.positionId]!['net'] as num).toDouble();

    expect(buyClose.accepted, isTrue);
    expect(long, closeTo(-short, 1e-9));
    expect(long == 0, isFalse, reason: 'the replay walk should move');
  });

  test('a practice close reaches the journal but never the books', () async {
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    await desk.close(ack.positionId!);

    expect(await rows('trades'), hasLength(1));
    // Practice money is not money. Posting it would put a figure in the
    // owner's profit and loss that no bank statement will ever agree with.
    expect(await rows('journal_entries'), isEmpty);
    expect(await rows('journal_lines'), isEmpty);
  });

  test('a live close posts a matching pair of ledger lines', () async {
    await startOn(_LiveReplayBroker());
    await ForexDatabase.instance.saveLimits(
      // The practice gate is tested on its own in risk_test. Here it would
      // only stand between this test and the ledger branch it is about.
      const RiskLimits(liveArmed: true, minDemoTrades: 0),
      operator: 'manager',
    );

    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    expect(ack.accepted, isTrue, reason: ack.error);
    final closed = await desk.close(ack.positionId!);
    expect(closed.accepted, isTrue, reason: closed.error);

    final trade = (await rows('trades')).single;
    final net = (trade['net'] as num).toDouble();
    expect(trade['is_demo'], 0);

    final entries = await rows('journal_entries');
    expect(entries, hasLength(1));
    expect(entries.single['type'], 'trade');
    expect(entries.single['ref'], ack.positionId);

    final lines = await rows('journal_lines');
    expect(lines, hasLength(2));
    final debits = lines.fold<double>(
      0,
      (a, l) => a + (l['debit'] as num).toDouble(),
    );
    final credits = lines.fold<double>(
      0,
      (a, l) => a + (l['credit'] as num).toDouble(),
    );
    // Double entry, so the two sides agree, and they agree at the size of
    // the result rather than at some other number.
    expect(debits, closeTo(credits, 1e-9));
    expect(debits, closeTo(net.abs(), 1e-9));

    // A win is cash arriving; a loss is money spent. Whichever this walk
    // produced, cash must be on the side the sign says.
    final cash = lines.firstWhere((l) => l['account_code'] == Ledger.cash);
    if (net >= 0) {
      expect((cash['debit'] as num).toDouble(), closeTo(net, 1e-9));
    } else {
      expect((cash['credit'] as num).toDouble(), closeTo(-net, 1e-9));
    }
  });

  test('a close the broker refuses files nothing', () async {
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    expect(ack.accepted, isTrue);

    final refused = await desk.close('REPLAY-does-not-exist');
    expect(refused.accepted, isFalse);
    expect(refused.error, isNotNull);

    expect(await rows('trades'), isEmpty);
    // And the position that really is open is still open.
    expect(await ForexDatabase.instance.openPositionCount(), 1);
  });

  test('a close of something this desk never held writes no trade', () async {
    // Sold at the broker, but never in this desk's mirror -- an expiry, or
    // another terminal. There is no entry price to file, and inventing one
    // would put a number in the books that never happened.
    final ack = await desk.place(
      const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 1),
    );
    await ForexDatabase.instance.replacePositions(const []);

    final closed = await desk.close(ack.positionId!);
    expect(closed.accepted, isTrue, reason: closed.error);
    expect(await rows('trades'), isEmpty);

    final audit = await (await ForexDatabase.instance.db).query(
      'audit_log',
      where: 'action = ?',
      whereArgs: ['position-closed'],
    );
    expect(audit, hasLength(1));
    expect('${audit.single['details']}', contains('no journal row'));
  });

  test('the panic key empties the book of positions and files them', () async {
    for (final s in ['frxEURUSD', 'frxGBPUSD', 'frxUSDJPY']) {
      final ack = await desk.place(
        OrderRequest(symbol: s, side: Side.buy, size: 1),
      );
      expect(ack.accepted, isTrue, reason: ack.error);
    }
    expect(await ForexDatabase.instance.openPositionCount(), 3);

    expect(await desk.closeEverything(), 3);

    expect(await ForexDatabase.instance.openPositionCount(), 0);
    expect(await rows('trades'), hasLength(3));
  });
}

/// A replay broker that reports a real account.
///
/// It exists for one branch: `recordTrade` posts to the ledger only when the
/// account is not a practice one, and [ReplayBroker] deliberately can never
/// say that -- it must not be possible to arm live trading against a fake
/// broker. Overriding only the snapshot the desk is handed keeps that
/// property while still exercising the books.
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
