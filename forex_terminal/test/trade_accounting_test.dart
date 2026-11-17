import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  final db = ForexDatabase.instance;
  setUp(() async {
    ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
    await db.close();
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });
  Future<int> trade({
    String id = 'T1',
    bool demo = false,
    String account = 'Deriv:CR1',
    double net = 10,
    bool verified = false,
    String currency = 'USD',
  }) => db.recordTrade(
    brokerId: id,
    symbol: 'frxEURUSD',
    side: Side.buy,
    size: 10,
    entry: 10,
    exit: 22,
    net: net,
    commission: 2,
    isDemo: demo,
    openedAt: DateTime.now(),
    operator: 'tester',
    accountKey: account,
    brokerVerified: verified,
    currency: currency,
  );
  test('cash reflects net once; fees are separately expensed', () async {
    await trade();
    final rows = await (await db.db).rawQuery(
      "SELECT SUM(debit-credit) AS net FROM journal_lines WHERE account_code = '1000'",
    );
    expect(rows.single['net'], 10);
    expect((await (await db.db).query('trades')).single['gross'], 12);
  });
  test(
    'a failed ledger posting rolls back the trade and partial journal',
    () async {
      final d = await db.db;
      await d.execute(
        "CREATE TRIGGER fail_post BEFORE INSERT ON journal_lines BEGIN SELECT RAISE(ABORT, 'forced posting failure'); END",
      );
      await expectLater(trade(), throwsA(isA<DatabaseException>()));
      expect(await d.query('trades'), isEmpty);
      expect(await d.query('journal_entries'), isEmpty);
    },
  );
  test('account loss caps and demo/live results stay separate', () async {
    await trade(id: 'a', net: -10, account: 'Deriv:CR1');
    await trade(id: 'b', net: 30, account: 'Deriv:CR2');
    await trade(id: 'c', net: 100, demo: true, account: 'Deriv:V1');
    expect(await db.realisedToday(accountKey: 'Deriv:CR1'), -10);
    expect(await db.realisedToday(accountKey: 'Deriv:CR2'), 30);
    expect(await db.realisedToday(demo: true, accountKey: 'Deriv:V1'), 100);
  });
  test(
    'seeded/replay and different-currency trades cannot unlock verified gate',
    () async {
      await trade(id: 'seed', demo: true);
      await trade(id: 'eur', demo: true, verified: true, currency: 'EUR');
      expect(
        (await db.trackRecord(
          demo: true,
          verifiedOnly: true,
          currency: 'USD',
        )).trades,
        0,
      );
      await trade(id: 'broker', demo: true, verified: true);
      expect(
        (await db.trackRecord(
          demo: true,
          verifiedOnly: true,
          currency: 'USD',
        )).trades,
        1,
      );
    },
  );
}
