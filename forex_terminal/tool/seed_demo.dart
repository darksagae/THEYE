// Demo data for Forex Terminal. Run with: flutter test tool/seed_demo.dart
//
// A developer seed script, not shipped code: printing is how it reports.
//
// Why this exists: a screenshot of an empty screen teaches nobody anything,
// and there is no way to walk this product by hand without a broker account.
// This fills the company profile, a month of closed trades, a few open
// positions and an order history that includes a refusal, so every screen has
// something real on it.
//
// Everything here is practice money, and it is practice money on purpose.
// Seeding live trades would put figures in the owner's profit and loss that
// no bank statement will ever agree with, and `recordTrade` deliberately
// keeps demo rows out of the books.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  TheyeStorage.configure('ForexTerminal');
  Ledger.configure(
    database: () => ForexDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  test('seed a working desk', () async {
    final p = PosConfig.instance.profile;
    p.companyName = 'Nakasero Capital';
    p.tagline = 'Currency desk';
    p.address = 'Plot 12, Nakasero Road, Kampala';
    p.phonePrimary = '+256 772 908 114';
    p.email = 'desk@nakaserocapital.ug';
    p.currency = 'USD';
    p.vatRate = 0;
    p.setupComplete = true;
    await PosConfig.instance.save();
    await PosConfig.instance.importLoginImage(
      '../docs/demo_photos/forex_terminal/login.jpg',
    );

    final db = ForexDatabase.instance;
    final d = await db.db;
    final broker = ReplayBroker();

    // The pairs the desk watches.
    final instruments = await broker.instruments();
    await db.saveInstruments(instruments);
    for (final i in instruments) {
      await db.watch(i.symbol);
    }

    // Bars for every pair and every timeframe the chart offers, so switching
    // granularity in a screenshot does not land on an empty panel.
    var bars = 0;
    for (final i in instruments) {
      for (final g in Granularity.values) {
        final candles = await broker.candles(i.symbol, g, count: 120);
        await db.cacheCandles(i.symbol, g, candles);
        bars += candles.length;
      }
    }

    // A month of closed trades. Deliberately a losing week inside a winning
    // month: a journal where every row is green is a journal nobody believes,
    // and the screen's job is to show a real shape.
    final rng = Random(11);
    final now = DateTime.now();
    var trades = 0;
    var net = 0.0;
    for (var day = 27; day >= 0; day--) {
      if (rng.nextInt(3) == 0) continue; // not every day is a trading day
      final when = now.subtract(Duration(days: day, hours: rng.nextInt(8)));
      final count = 1 + rng.nextInt(3);
      for (var k = 0; k < count; k++) {
        final i = instruments[rng.nextInt(instruments.length)];
        final side = rng.nextBool() ? Side.buy : Side.sell;
        final size = [1.0, 2.0, 2.5, 5.0][rng.nextInt(4)];
        // Losing week in the middle of the month.
        final losing = day >= 12 && day <= 18;
        final win = losing ? rng.nextInt(3) == 0 : rng.nextInt(3) != 0;
        final result = (win ? 1 : -1) * size * (4 + rng.nextInt(22)) / 2;
        final entry = i.symbol.contains('JPY') ? 156.2 : 1.1615;
        await db.recordTrade(
          brokerId: 'D-${1000 + trades}',
          symbol: i.symbol,
          side: side,
          size: size,
          entry: entry,
          exit: entry + (win ? 0.0021 : -0.0018),
          net: double.parse(result.toStringAsFixed(2)),
          isDemo: true,
          openedAt: when.subtract(Duration(minutes: 12 + rng.nextInt(90))),
          operator: 'trader',
          commission: 0.35,
        );
        // recordTrade stamps closed_at with now, which would pile the whole
        // month onto today. The journal is read by date, so it is corrected
        // here rather than by giving shipped code a parameter that exists
        // only for seeding.
        await d.update(
          'trades',
          {'closed_at': when.toIso8601String()},
          where: 'broker_id = ?',
          whereArgs: ['D-${1000 + trades}'],
        );
        trades++;
        net += result;
      }
    }

    // Two open positions, so the Positions screen and the Terminal's account
    // panel both have something in them.
    await db.replacePositions([
      Position(
        brokerId: 'D-2001',
        symbol: 'frxEURUSD',
        side: Side.buy,
        size: 2,
        entry: 1.16021,
        current: 1.16153,
        profit: 26.40,
        openedAt: now.subtract(const Duration(hours: 3, minutes: 12)),
      ),
      Position(
        brokerId: 'D-2002',
        symbol: 'frxGBPUSD',
        side: Side.sell,
        size: 1,
        entry: 1.35402,
        current: 1.35197,
        profit: 20.50,
        openedAt: now.subtract(const Duration(hours: 1, minutes: 40)),
      ),
    ]);

    // An order history that includes a refusal, because that row is the whole
    // point of keeping one and the screen should be photographed showing it.
    await db.recordAttempt(
      ref: 'FX-SEED-1',
      request: const OrderRequest(symbol: 'frxEURUSD', side: Side.buy, size: 2),
      isDemo: true,
      operator: 'trader',
    );
    await db.settleAttempt(
      'FX-SEED-1',
      const OrderAck.filled(
        brokerOrderId: 'D-2001',
        positionId: 'D-2001',
        price: 1.16021,
      ),
    );
    await db.recordAttempt(
      ref: 'FX-SEED-2',
      request: const OrderRequest(
        symbol: 'frxUSDJPY',
        side: Side.buy,
        size: 40,
      ),
      isDemo: true,
      operator: 'trader',
    );
    await db.settleAttempt(
      'FX-SEED-2',
      const OrderAck.refused('Size 40.0 is over the limit of 10.0.'),
    );

    await db.rememberAccount(
      'Deriv',
      const AccountSnapshot(
        accountId: 'VRTC1084492',
        currency: 'USD',
        balance: 10284.55,
        equity: 10331.45,
        margin: 412.0,
        freeMargin: 9919.45,
        isDemo: true,
      ),
    );

    await PosCoreSchema.audit(
      d,
      operator: 'manager',
      action: 'seeded',
      details: 'demo desk',
    );

    print(
      'seeded Nakasero Capital: manager/manager, '
      '$trades trades (${net.toStringAsFixed(2)} net, practice), '
      '2 open, $bars bars cached',
    );
  });
}
