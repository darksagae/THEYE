import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/strategies/catalog.dart';
import 'package:forex_terminal/strategies/indicators.dart';
import 'package:forex_terminal/strategies/ladder_limits.dart';
import 'package:forex_terminal/strategies/runner.dart';
import 'package:forex_terminal/strategies/stake_rule.dart';
import 'package:forex_terminal/strategies/strategy.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The strategies, the runner that trades them, and the gate in front of
/// real money.
///
/// The indicator figures below were produced by the forward test's own
/// Python (`tool/forward_test/engine.py`) on the same closes. A strategy in
/// this app is only the strategy that was tested if these hold.
void main() {
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
  });

  group('indicators match the forward test', () {
    test('RSI, Wilder smoothed, on 80 closes', () {
      expect(rsi(_closes, 14), closeTo(31.56365958619466, 1e-9));
      expect(rsi(_closes, 7), closeTo(20.193081203528592, 1e-9));
    });

    test('RSI on shorter runs of the same closes', () {
      final cases = {
        56: (72.586991, 85.769708),
        60: (64.163458, 66.142758),
        70: (61.942869, 67.3799),
        71: (37.685438, 27.577303),
      };
      cases.forEach((k, v) {
        final c = _closes.sublist(0, k);
        expect(rsi(c, 14), closeTo(v.$1, 1e-6), reason: 'RSI14 on $k');
        expect(rsi(c, 7), closeTo(v.$2, 1e-4), reason: 'RSI7 on $k');
      });
    });

    test('Bollinger bands use the population deviation', () {
      final three = bands(_closes, 20, 3.0)!;
      expect(three.lower, closeTo(1.093431974398013, 1e-12));
      expect(three.upper, closeTo(1.1082158256019874, 1e-12));
      final twoHalf = bands(_closes, 20, 2.5)!;
      expect(twoHalf.lower, closeTo(1.0946639619983443, 1e-12));
      expect(twoHalf.upper, closeTo(1.1069838380016561, 1e-12));
    });

    test('too few closes is no value, and no signal', () {
      expect(rsi(_closes.sublist(0, 14), 14), isNull);
      expect(bands(_closes.sublist(0, 19), 20, 3), isNull);
      expect(outsideBands(_closes.sublist(0, 19), 20, 3), 0);
    });

    test('each catalogued rule calls what the forward test called', () {
      int call(String id, int k) =>
          strategyById(id)!.signal!(_closes.sublist(0, k), _afternoon);
      // On the first 56 closes RSI7 is 85.8 and RSI14 72.6.
      expect(call('rsi14-20-80', 56), 0);
      expect(call('bb20-3', 56), 0);
      expect(call('rsi7-bb25', 56), -1);
      expect(call('rsi7-15-85', 56), -1);
      expect(call('rsi14-30-70', 56), -1);
      for (final k in [60, 70, 71, 80]) {
        for (final id in [
          'rsi14-20-80',
          'bb20-3',
          'rsi7-bb25',
          'rsi7-15-85',
          'rsi14-30-70',
        ]) {
          expect(call(id, k), 0, reason: '$id on $k closes');
        }
      }
    });

    test('the rollover rule trades only 17:00-18:00 in New York', () {
      final rule = strategyById('bb20-3-ny17')!.signal!;
      // Nineteen quiet closes and one far above the 3-sigma band.
      final high = [for (var i = 0; i < 19; i++) i.isEven ? 1.10 : 1.11, 1.20];
      final low = [for (var i = 0; i < 19; i++) i.isEven ? 1.10 : 1.11, 1.00];
      // October is daylight time: 17:00 in New York is 21:00 UTC.
      expect(rule(high, DateTime.utc(2026, 10, 8, 21, 10)), -1);
      expect(rule(low, DateTime.utc(2026, 10, 8, 21, 10)), 1);
      expect(rule(high, DateTime.utc(2026, 10, 8, 20, 10)), 0);
      // After 1 November it is 22:00 UTC.
      expect(rule(high, DateTime.utc(2026, 11, 9, 22, 10)), -1);
      expect(rule(high, DateTime.utc(2026, 11, 9, 21, 10)), 0);
    });
  });

  group('the New York clock', () {
    test('daylight time starts at 07:00 UTC on the second Sunday of March', () {
      expect(newYorkHour(DateTime.utc(2026, 3, 8, 6, 59)), 1);
      expect(newYorkHour(DateTime.utc(2026, 3, 8, 7)), 3);
    });

    test('and ends at 06:00 UTC on the first Sunday of November', () {
      // 01:59 daylight time, then 01:00 standard: the hour that repeats.
      expect(newYorkHour(DateTime.utc(2026, 11, 1, 5, 59)), 1);
      expect(newYorkHour(DateTime.utc(2026, 11, 1, 6)), 1);
      expect(newYorkHour(DateTime.utc(2026, 11, 1, 7)), 2);
    });

    test('the rollover is 21:00 UTC in summer and 22:00 in winter', () {
      expect(newYorkHour(DateTime.utc(2026, 9, 28, 21)), 17);
      expect(newYorkHour(DateTime.utc(2026, 1, 15, 21)), 16);
      expect(newYorkHour(DateTime.utc(2026, 1, 15, 22)), 17);
    });

    test('a local time is read as the instant it is', () {
      final instant = DateTime.utc(2026, 9, 28, 21, 30);
      expect(newYorkHour(instant.toLocal()), 17);
    });
  });

  group('stake rules', () {
    final wil = strategyById('wil-bot')!.stake;

    test('the Wil Bot ladder is the one the Deriv Bot file climbs', () {
      final ladder = wil.ladder();
      expect(
        [for (final s in ladder) s.stake],
        [0.35, 0.88, 2.20, 5.50, 13.75, 34.38, 85.95, 214.88, 537.20, 1343.00],
      );
      // Ten losses in a row cost 2,238.09, and the tenth puts the stake back.
      expect(ladder.last.lostSoFar, closeTo(2238.09, 1e-9));
      expect(wil.next(1343, -1343), 0.35);
    });

    test('a win goes back to the first stake; a loss adds 1.5x the loss', () {
      expect(wil.next(5.50, 5.23), 0.35);
      expect(wil.next(0.35, -0.35), 0.88);
      expect(wil.next(2.20, -2.20), 5.50);
      // A loss of 1,000 or more resets, whatever the stake was.
      expect(wil.next(1000, -1000), 0.35);
      expect(wil.next(999, -999), cents(999 + 1.5 * 999));
    });

    test('a tie is a loss, as Deriv settles Rise when nothing moved', () {
      // Rise pays only if the exit is above the entry; level loses the stake.
      expect(wil.next(0.35, -0.35), 0.88);
    });

    test('an even stake never changes', () {
      const even = StakeRule(base: 1);
      expect(even.next(1, -1), 1);
      expect(even.next(1, 0.95), 1);
      expect(even.ladder(), hasLength(1));
      expect(even.raisesAfterLoss, isFalse);
    });

    test('cents round half up, as Deriv charges', () {
      expect(cents(0.875), 0.88);
      expect(cents(0.35 * 2.5), 0.88);
      expect(cents(13.75 * 2.5), 34.38);
      expect(cents(-0.35), -0.35);
    });

    test('a rule survives being saved and read back', () {
      final back = StakeRule.fromJson(wil.toJson(), const StakeRule(base: 9));
      expect(back.base, 0.35);
      expect(back.addOnLoss, 1.5);
      expect(back.resetAtLoss, 1000);
      expect(back.target, 1000);
      // A key that is missing keeps the strategy's own value.
      final partial = StakeRule.fromJson(const {'base': 2}, wil);
      expect(partial.base, 2);
      expect(partial.addOnLoss, 1.5);
      expect(partial.target, 1000);
    });
  });

  group('the ladder against the limits', () {
    final wil = strategyById('wil-bot')!.stake;
    LimitedStep? stop(RiskLimits limits) => ladderAgainst(
      wil,
      limits,
      balance: 10000,
    ).where((s) => s.refusedBy != null).firstOrNull;

    test('the default limits stop the Wil Bot at its fourth stake', () {
      final at = stop(const RiskLimits())!;
      expect(at.step.losses, 4);
      expect(at.step.stake, 5.50);
      expect(at.refusedBy, 'the pause after 3 losses in a row');
    });

    test('without the pause, the largest position stops it at 13.75', () {
      final at = stop(const RiskLimits(lossStreak: 0))!;
      expect(at.step.stake, 13.75);
      expect(at.refusedBy, contains('largest position'));
    });

    test('then the share of the balance, at 214.88', () {
      // 2% of what is left once 143.01 has been lost.
      final at = stop(const RiskLimits(lossStreak: 0, maxPositionSize: 1e6))!;
      expect(at.step.stake, 214.88);
      expect(at.refusedBy, contains('2% of the balance, 197.14'));
    });

    test('then the day\'s loss cap, with 143.01 lost', () {
      final at = stop(
        const RiskLimits(lossStreak: 0, maxPositionSize: 1e6, maxStakePct: 0),
      )!;
      expect(at.step.losses, 8);
      expect(at.refusedBy, contains('loss cap of 100.00'));
    });

    test('limits wide enough let all ten stakes through', () {
      expect(stop(_wideOpen), isNull);
    });
  });

  group('the catalog', () {
    test('every id is unique and every rule can run', () {
      final ids = {for (final s in strategyCatalog) s.id};
      expect(ids, hasLength(strategyCatalog.length));
      for (final s in strategyCatalog) {
        expect(s.durations, isNotEmpty, reason: s.id);
        expect(s.symbols, isNotEmpty, reason: s.id);
        expect(s.evidence, isNotEmpty, reason: s.id);
        expect(s.verdict, isNotEmpty, reason: s.id);
        switch (s.cadence) {
          case Cadence.backToBack:
            expect(s.alwaysSide, isNotNull, reason: s.id);
          case Cadence.onBarClose:
            expect(s.signal, isNotNull, reason: s.id);
        }
      }
    });

    test('the uploaded bot is in it, as the file describes it', () {
      final wil = strategyById('wil-bot')!;
      expect(wil.cadence, Cadence.backToBack);
      expect(wil.alwaysSide, Side.buy);
      expect(wil.symbols, ['1HZ25V']);
      expect(wil.durations, [const ContractDuration.ticks(5)]);
      expect(wil.standing, Standing.behind);
    });

    test('no strategy is called ahead that testing has not shown ahead', () {
      // Two standard errors over break-even, on contracts it was not chosen
      // on. Nothing has done that yet; when something does, this changes
      // with the evidence beside it.
      expect(
        strategyCatalog.where((s) => s.standing == Standing.ahead),
        isEmpty,
      );
    });
  });

  group('settings', () {
    final rsi = strategyById('rsi14-20-80')!;

    test('what was saved is what is read back', () {
      final chosen = StrategySettings.defaults(rsi).copyWith(
        duration: const ContractDuration.minutes(5),
        stake: const StakeRule(base: 2, target: 50),
        symbols: ['frxEURUSD', 'frxXAUUSD'],
      );
      final back = StrategySettings.decode(chosen.encode(), rsi);
      expect(back.duration, const ContractDuration.minutes(5));
      expect(back.stake.base, 2);
      expect(back.stake.target, 50);
      expect(back.symbols, ['frxEURUSD', 'frxXAUUSD']);
    });

    test('a length or instrument it was not tested on falls back', () {
      const raw =
          '{"duration":"1m","stake":{"base":1},"symbols":["frxUSDCHF"]}';
      final back = StrategySettings.decode(raw, rsi);
      expect(back.duration, rsi.durations.first);
      expect(back.symbols, rsi.symbols);
    });

    test('anything unreadable is the strategy as tested', () {
      for (final raw in [null, '', 'not json', '[1,2]', '{"stake":7}']) {
        final back = StrategySettings.decode(raw, rsi);
        expect(back.duration, rsi.durations.first, reason: '$raw');
        expect(back.symbols, rsi.symbols, reason: '$raw');
      }
    });
  });

  group('running a strategy', () {
    late _ScriptedBroker broker;
    late TradingDesk desk;
    late StrategyRunner runner;
    var now = DateTime.utc(2026, 10, 8, 14, 0, 2);

    Future<void> attach(_ScriptedBroker b, {RiskLimits? limits}) async {
      broker = b;
      desk = TradingDesk(broker: b);
      TradingDesk.use(desk);
      await desk.connect(const BrokerCredentials(appId: 'test', token: 'x'));
      if (limits != null) {
        await ForexDatabase.instance.saveLimits(limits, operator: 'manager');
      }
      runner = StrategyRunner(desk: desk, clock: () => now);
      addTearDown(runner.dispose);
    }

    setUp(() async {
      await _freshDatabase();
      now = DateTime.utc(2026, 10, 8, 14, 0, 2);
    });

    // A contract still on its way to the broker when a test ends would
    // otherwise be mirrored into the next test's database as it closes.
    tearDown(() async {
      await desk.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    final wil = strategyById('wil-bot')!;

    test('the Wil Bot stakes exactly as the Deriv Bot file does', () async {
      await attach(
        _ScriptedBroker([false, false, true, false, false, false, true]),
        limits: _wideOpen,
      );

      expect(await runner.start(wil, StrategySettings.defaults(wil)), isNull);
      await runner.ended.timeout(const Duration(seconds: 10));

      expect(
        [for (final o in broker.orders) o.size],
        [0.35, 0.88, 2.20, 0.35, 0.88, 2.20, 5.50],
      );
      for (final o in broker.orders) {
        expect(o.symbol, '1HZ25V');
        expect(o.side, Side.buy);
        expect(o.duration, const ContractDuration.ticks(5));
        expect(o.strategy, 'wil-bot');
      }
      // The eighth order, at 0.35 again, was the one the script refused.
      expect(runner.endedBecause, contains('The script has ended'));

      final stats = runner.stats!;
      expect(stats.trades, 7);
      expect(stats.wins, 2);
      expect(stats.longest, 3);
      expect(stats.net, closeTo(2.66, 1e-9));
      expect(stats.deepest, closeTo(-3.43, 1e-9));
      expect(stats.nextStake, 0.35);
      // Ahead in money and behind on the calls: two wins in seven, at a
      // payout that needs more than half. The profit is the stake sizes.
      expect(stats.perStakeAverage!, lessThan(0));

      final d = await ForexDatabase.instance.db;
      final trades = await d.query(
        'trades',
        where: 'strategy = ?',
        whereArgs: ['wil-bot'],
      );
      expect(trades, hasLength(7));
      final orders = await d.query(
        'orders',
        where: 'strategy = ?',
        whereArgs: ['wil-bot'],
      );
      expect(orders, hasLength(8));
      expect({for (final o in orders) o['duration']}, {'5t'});

      // Why it began and why it ended, beside the orders themselves.
      Future<List<String>> audit() async => [
        for (final r in await d.query('audit_log')) r['action'] as String,
      ];
      expect(await audit(), contains('strategy-started'));
      await _until(() async => (await audit()).contains('strategy-stopped'));
    });

    test('it stops when the session reaches its target', () async {
      await attach(
        _ScriptedBroker([false, false, false, true, true]),
        limits: _wideOpen,
      );
      final settings = StrategySettings.defaults(wil).copyWith(
        stake: const StakeRule(
          base: 0.35,
          addOnLoss: 1.5,
          resetAtLoss: 1000,
          target: 1,
        ),
      );

      await runner.start(wil, settings);
      await runner.ended.timeout(const Duration(seconds: 10));

      // -0.35 -0.88 -2.20 +5.23
      expect(broker.orders, hasLength(4));
      expect(runner.stats!.net, closeTo(1.80, 1e-9));
      expect(runner.endedBecause, contains('Reached the target'));
    });

    test('the desk\'s limits stop it, as they would stop a person', () async {
      // The defaults pause trading for 30 minutes after 3 losses in a row.
      await attach(_ScriptedBroker([false, false, false, true]));

      await runner.start(wil, StrategySettings.defaults(wil));
      await runner.ended.timeout(const Duration(seconds: 10));

      expect(broker.orders, hasLength(3));
      expect(runner.endedBecause, contains('3 losing trades in a row'));
      expect(runner.isIdle, isTrue);
    });

    test('a stake over the size limit is refused, not shrunk', () async {
      await attach(
        _ScriptedBroker([false, false, false, false, false, true]),
        limits: const RiskLimits(
          maxPositionSize: 10,
          maxStakePct: 0,
          dailyLossCap: 1e9,
          dailyLossPct: 0,
          lossStreak: 0,
        ),
      );

      await runner.start(wil, StrategySettings.defaults(wil));
      await runner.ended.timeout(const Duration(seconds: 10));

      // 0.35, 0.88, 2.20, 5.50 lost; 13.75 is over the limit of 10.
      expect(broker.orders, hasLength(4));
      expect(runner.endedBecause, contains('13.75'));
    });

    test('the panic key stops it before anything more is bought', () async {
      await attach(_ScriptedBroker([true, true, true], hold: true));
      await ForexDatabase.instance.saveLimits(_wideOpen, operator: 'manager');

      await runner.start(wil, StrategySettings.defaults(wil));
      await _until(() async => broker.orders.length == 1);

      await desk.closeEverything();
      expect(runner.isIdle, isTrue);
      expect(runner.endedBecause, contains('panic key'));

      broker.release();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(broker.orders, hasLength(1));
    });

    test(
      'Stop lets the contract already bought finish, and counts it',
      () async {
        await attach(
          _ScriptedBroker([true, true], hold: true),
          limits: _wideOpen,
        );

        await runner.start(wil, StrategySettings.defaults(wil));
        await _until(() async => broker.orders.length == 1);

        runner.stop();
        expect(runner.state, RunState.stopping);
        broker.release();
        await runner.ended.timeout(const Duration(seconds: 10));

        expect(runner.stats!.trades, 1);
        expect(runner.stats!.wins, 1);
        expect(runner.endedBecause, 'Stopped by hand.');
        expect(broker.orders, hasLength(1));
      },
    );

    test('a contract sold by hand is its result', () async {
      // Selling one from Positions must not leave the strategy waiting for an
      // expiry that is never coming.
      await attach(
        _ScriptedBroker([true, true], hold: true),
        limits: _wideOpen,
      );
      await runner.start(wil, StrategySettings.defaults(wil));
      await _until(() async => broker.orders.length == 1);
      await _until(
        () async => await ForexDatabase.instance.openPositionCount() == 1,
      );

      runner.stop();
      final sold = await desk.close('C1');
      expect(sold.accepted, isTrue, reason: sold.error);
      await runner.ended.timeout(const Duration(seconds: 10));

      expect(runner.stats!.trades, 1);
      expect(runner.events.any((e) => e.text.contains('sold early')), isTrue);
    });

    test('it will not start without an account, or twice', () async {
      final idle = StrategyRunner(desk: TradingDesk(broker: ReplayBroker()));
      addTearDown(idle.dispose);
      expect(
        await idle.start(wil, StrategySettings.defaults(wil)),
        contains('Connect'),
      );

      await attach(_ScriptedBroker([true], hold: true), limits: _wideOpen);
      expect(await runner.start(wil, StrategySettings.defaults(wil)), isNull);
      expect(
        await runner.start(wil, StrategySettings.defaults(wil)),
        contains('Stop it first'),
      );
      await _until(() async => broker.orders.length == 1);

      // The first Stop waits for the contract; the second stops waiting, and
      // says the contract is still open and will be filed.
      runner.stop();
      expect(runner.state, RunState.stopping);
      runner.stop();
      expect(runner.isIdle, isTrue);
      expect(runner.endedBecause, contains('1 contract still open'));
    });

    test('a bar-close rule acts once per fresh bar, one contract per '
        'instrument', () async {
      await attach(
        _ScriptedBroker([true, false, true], hold: true),
        limits: _wideOpen,
      );
      final spec = strategyById('rsi7-15-85')!;
      final settings = StrategySettings.defaults(spec).copyWith(
        duration: const ContractDuration.minutes(5),
        symbols: ['frxEURUSD', 'frxGBPUSD'],
      );
      // EUR/USD's last closed bar has RSI7 at 85.8, which is a Fall; GBP/USD's
      // has it at 20.2, which is nothing.
      void bars(DateTime closedAt) {
        broker.bars['frxEURUSD'] = _bars(_closes.sublist(0, 56), closedAt);
        broker.bars['frxGBPUSD'] = _bars(_closes, closedAt);
      }

      bars(DateTime.utc(2026, 10, 8, 14));
      expect(await runner.start(spec, settings), isNull);

      await runner.scanNow();
      expect(broker.orders, hasLength(1));
      final first = broker.orders.single;
      expect(first.symbol, 'frxEURUSD');
      // A Fall: the forming bar, whose wild close would have made it a Rise,
      // was left out.
      expect(first.side, Side.sell);
      expect(first.size, 1);
      expect(first.duration, const ContractDuration.minutes(5));
      expect(first.strategy, 'rsi7-15-85');

      // The same bar again: nothing new.
      await runner.scanNow();
      expect(broker.orders, hasLength(1));

      // The next minute calls Fall again, but that contract is still open.
      now = now.add(const Duration(minutes: 1));
      bars(DateTime.utc(2026, 10, 8, 14, 1));
      await runner.scanNow();
      expect(broker.orders, hasLength(1));

      // Once it has ended, the next fresh bar buys.
      broker.release();
      await _until(() async => runner.stats!.trades == 1);
      now = now.add(const Duration(minutes: 1));
      bars(DateTime.utc(2026, 10, 8, 14, 2));
      await runner.scanNow();
      expect(broker.orders, hasLength(2));

      // A bar that closed over thirty seconds ago is not acted on: the
      // market is shut, or the feed is behind.
      broker.release();
      await _until(() async => runner.stats!.trades == 2);
      now = now.add(const Duration(minutes: 1));
      bars(DateTime.utc(2026, 10, 8, 14, 2, 30));
      await runner.scanNow();
      expect(broker.orders, hasLength(2));

      expect(runner.stats!.wins, 1);
      runner.stop();
      expect(runner.isIdle, isTrue);
    });
  });

  test(
    'a version 2 desk gains the strategy columns, and keeps its trades',
    () async {
      final dir = await Directory.systemTemp.createTemp('forex-v2');
      final path = '${dir.path}/forex.db';
      try {
        // Today's file with version 3 taken back out of it, and one trade on
        // record from before strategies existed.
        ForexDatabase.debugDatabasePath = path;
        await ForexDatabase.instance.close();
        await ForexDatabase.instance.recordTrade(
          brokerId: 'OLD-1',
          symbol: 'frxEURUSD',
          side: Side.buy,
          size: 10,
          entry: 10,
          exit: 19,
          net: 9,
          isDemo: true,
          openedAt: DateTime.now(),
          operator: 'trader',
        );
        final d = await ForexDatabase.instance.db;
        await d.execute('DROP INDEX idx_orders_position');
        await d.execute('DROP INDEX idx_trades_strategy');
        await d.execute('ALTER TABLE orders DROP COLUMN strategy');
        await d.execute('ALTER TABLE orders DROP COLUMN duration');
        await d.execute('ALTER TABLE orders DROP COLUMN position_id');
        await d.execute('ALTER TABLE trades DROP COLUMN strategy');
        await d.execute('DROP TABLE strategy_settings');
        await d.setVersion(2);
        await ForexDatabase.instance.close();

        // The old trade is a person's, and counts as one.
        final mine = await ForexDatabase.instance.trackRecord(
          demo: true,
          strategy: '',
        );
        expect(mine.trades, 1);
        expect(mine.net, 9);
        await ForexDatabase.instance.saveStrategy(
          'wil-bot',
          '{}',
          active: true,
          operator: 'manager',
        );
        expect(
          (await ForexDatabase.instance.strategySettings()).active,
          'wil-bot',
        );
      } finally {
        await ForexDatabase.instance.close();
        ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
        await dir.delete(recursive: true);
      }
    },
  );

  group('the live gate', () {
    late TradingDesk desk;

    setUp(() async {
      await _freshDatabase();
      desk = TradingDesk(broker: _ScriptedBroker([true, true], live: true));
      TradingDesk.use(desk);
      await desk.connect(const BrokerCredentials(appId: 'test', token: 'x'));
      await ForexDatabase.instance.saveLimits(
        const RiskLimits(
          liveArmed: true,
          minDemoTrades: 200,
          maxPositionSize: 100,
          maxStakePct: 0,
        ),
        operator: 'manager',
      );
    });

    Future<void> practice(
      String strategy,
      List<({double size, double net})> trades,
    ) async {
      for (var i = 0; i < trades.length; i++) {
        final t = trades[i];
        await ForexDatabase.instance.recordTrade(
          brokerId: 'P-$strategy-$i',
          symbol: '1HZ25V',
          side: Side.buy,
          size: t.size,
          entry: t.size,
          exit: t.size + t.net,
          net: t.net,
          isDemo: true,
          openedAt: DateTime.now(),
          operator: 'trader',
          strategy: strategy,
        );
      }
    }

    final evenWinner = [
      for (var i = 0; i < 200; i++)
        i < 110 ? (size: 1.0, net: 0.95) : (size: 1.0, net: -1.0),
    ];

    OrderRequest by(String? strategy) => OrderRequest(
      symbol: '1HZ25V',
      side: Side.buy,
      size: 1,
      duration: const ContractDuration.ticks(5),
      strategy: strategy,
    );

    test('a strategy is judged on its own practice, not a person\'s', () async {
      await practice('', evenWinner);

      final bot = await desk.place(by('wil-bot'));
      expect(bot.accepted, isFalse);
      expect(bot.error, contains('200 practice trades of this strategy'));
      expect(bot.error, contains('0 are on record'));

      // The person's own record is good, so their order goes.
      final person = await desk.place(by(null));
      expect(person.accepted, isTrue, reason: person.error);
    });

    test(
      'a profit made by the stake sizes does not open live trading',
      () async {
        // A hundred rounds of: lose 1, then win 2.375 on a stake of 2.5. It
        // nets +137.50, and at one even stake each the same calls lose 2.5%.
        await practice('wil-bot', [
          for (var i = 0; i < 100; i++) ...[
            (size: 1.0, net: -1.0),
            (size: 2.5, net: 2.375),
          ],
        ]);

        final ack = await desk.place(by('wil-bot'));
        expect(ack.accepted, isFalse);
        expect(ack.error, contains('how the stakes were sized'));
        expect(ack.error, contains('2.5% of every stake'));
      },
    );

    test('calls that beat the payout at an even stake do open it', () async {
      await practice('rsi14-20-80', evenWinner);
      final ack = await desk.place(by('rsi14-20-80'));
      expect(ack.accepted, isTrue, reason: ack.error);
    });

    test('a manager can still switch the gate off', () async {
      await ForexDatabase.instance.saveLimits(
        const RiskLimits(
          liveArmed: true,
          minDemoTrades: 0,
          maxPositionSize: 100,
          maxStakePct: 0,
        ),
        operator: 'manager',
      );
      final ack = await desk.place(by('wil-bot'));
      expect(ack.accepted, isTrue, reason: ack.error);
    });
  });
}

/// Every limit out of the way, for the tests that are about the strategy
/// rather than the limits.
const _wideOpen = RiskLimits(
  maxPositionSize: 1e6,
  maxOpenPositions: 50,
  dailyLossCap: 1e9,
  maxStakePct: 0,
  dailyLossPct: 0,
  lossStreak: 0,
  cooldownMinutes: 0,
);

final _afternoon = DateTime.utc(2026, 10, 8, 14);

Future<void> _freshDatabase() async {
  ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
  await ForexDatabase.instance.close();
  Session.instance
    ..staffId = 1
    ..username = 'trader'
    ..role = 'manager';
}

Future<void> _until(Future<bool> Function() done) async {
  for (var i = 0; i < 300; i++) {
    if (await done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out');
}

/// One-minute bars on [closes], the last of them closing at [closedAt], and
/// after it the bar still forming -- with a close far below everything, so a
/// rule that read it by mistake would call the opposite way.
List<Candle> _bars(List<double> closes, DateTime closedAt) {
  final n = closes.length;
  return [
    for (var i = 0; i < n; i++)
      Candle(
        at: closedAt.subtract(Duration(minutes: n - i)),
        open: closes[i],
        high: closes[i],
        low: closes[i],
        close: closes[i],
      ),
    Candle(at: closedAt, open: 1.0, high: 1.0, low: 0.5, close: 0.5),
  ];
}

/// Contracts that end as scripted, a moment after they are bought -- or,
/// with [hold], when [release] says so. The order after the script runs out
/// is refused.
class _ScriptedBroker extends ReplayBroker {
  _ScriptedBroker(this.script, {this.hold = false, this.live = false});

  final List<bool> script;
  final bool hold;
  final bool live;
  final double payout = 1.95;
  final orders = <OrderRequest>[];
  final bars = <String, List<Candle>>{};
  final _ended = StreamController<Settlement>.broadcast();
  final _positions = StreamController<List<Position>>.broadcast();
  final _held = <String, OrderRequest>{};

  @override
  bool get sizeIsStake => true;

  @override
  Stream<Settlement> settlements() => _ended.stream;

  @override
  Stream<List<Position>> positions() => _positions.stream;

  @override
  Future<AccountSnapshot> connect(BrokerCredentials credentials) async {
    await super.connect(credentials);
    return AccountSnapshot(
      accountId: live ? 'CR900001' : 'VRTC900001',
      currency: 'USD',
      balance: 10000,
      equity: 10000,
      isDemo: !live,
    );
  }

  @override
  Future<List<Candle>> candles(
    String symbol,
    Granularity granularity, {
    int count = 200,
  }) async {
    final all = bars[symbol] ?? const <Candle>[];
    return all.length > count ? all.sublist(all.length - count) : all;
  }

  @override
  Future<OrderAck> place(OrderRequest request) async {
    if (orders.length >= script.length) {
      return const OrderAck.refused('The script has ended.');
    }
    orders.add(request);
    final id = 'C${orders.length}';
    if (hold) {
      _held[id] = request;
      _publishOpen();
    } else {
      final won = script[orders.length - 1];
      Timer(const Duration(milliseconds: 1), () => _end(id, request, won));
    }
    return OrderAck.filled(
      brokerOrderId: id,
      positionId: id,
      price: request.size,
    );
  }

  @override
  Future<OrderAck> close(String positionId) async {
    final r = _held.remove(positionId);
    if (r == null) return const OrderAck.refused('No such contract.');
    _publishOpen();
    return OrderAck.filled(
      brokerOrderId: positionId,
      positionId: positionId,
      price: r.size / 2,
      realised: -r.size / 2,
    );
  }

  /// End every contract still open, as the script says.
  void release() {
    final open = Map.of(_held);
    _held.clear();
    _publishOpen();
    open.forEach(
      (id, r) => _end(id, r, script[int.parse(id.substring(1)) - 1]),
    );
  }

  void _publishOpen() => _positions.add([
    for (final e in _held.entries)
      Position(
        brokerId: e.key,
        symbol: e.value.symbol,
        side: e.value.side,
        size: e.value.size,
        entry: e.value.size,
        openedAt: DateTime.now(),
      ),
  ]);

  void _end(String id, OrderRequest r, bool won) {
    final back = won ? cents(r.size * payout) : 0.0;
    final now = DateTime.now();
    _ended.add(
      Settlement(
        brokerId: id,
        symbol: r.symbol,
        side: r.side,
        size: r.size,
        entry: r.size,
        exit: back,
        realised: cents(back - r.size),
        openedAt: now,
        closedAt: now,
      ),
    );
  }
}

/// The closes the Python figures above were computed on.
const _closes = [
  1.1007, 1.10091, 1.100749, 1.101283, 1.10232, 1.102606, 1.101631, //
  1.100385, 1.099969, 1.100079, 1.099576, 1.098285, 1.097378, 1.097751,
  1.098772, 1.099219, 1.09903, 1.099318, 1.100623, 1.101994, 1.10225,
  1.1016, 1.101256, 1.101623, 1.10172, 1.100675, 1.099103, 1.098329,
  1.098578, 1.09877, 1.098198, 1.097621, 1.098164, 1.099631, 1.100711,
  1.100786, 1.100705, 1.101411, 1.102448, 1.10255, 1.101462, 1.100329,
  1.100076, 1.100156, 1.099474, 1.098122, 1.097371, 1.0979, 1.098863,
  1.099134, 1.098921, 1.099378, 1.1008, 1.102062, 1.102136, 1.105486,
  1.105312, 1.105757, 1.105713, 1.104507, 1.102985, 1.102399, 1.102704,
  1.102746, 1.10205, 1.10157, 1.102301, 1.103782, 1.104689, 1.104659,
  1.098692, 1.099557, 1.100554, 1.100463, 1.099299, 1.098306, 1.098196,
  1.098208, 1.097346, 1.095972,
];
