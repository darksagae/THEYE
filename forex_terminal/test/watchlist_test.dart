import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/instruments.dart';
import 'package:forex_terminal/widgets/watchlist_panel.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The watchlist, which for the whole life of the product showed five pairs
/// no matter what the account offered.
///
/// The screen rendered a hardcoded map while `ForexDatabase.watchlist()` sat
/// there with no caller in `lib/` at all. Nothing caught it because nothing
/// could be mounted smaller than the entire terminal, so these tests exist as
/// much for the shape of the code as for the behaviour.
void main() {
  group('naming', () {
    test('one instrument has one name, whatever the broker calls it', () {
      // Deriv prefixes; cTrader does not. Both are EUR/USD to a trader, and a
      // window showing both spellings is the bug this fixes.
      expect(symbolLabel('frxEURUSD'), 'EUR/USD');
      expect(symbolLabel('EURUSD'), 'EUR/USD');
      expect(symbolLabel('frxXAUUSD'), 'XAU/USD');
    });

    test('what is not a pair keeps the broker\'s own words', () {
      expect(
        symbolLabel('R_75', brokerName: 'Volatility 75 Index'),
        'Volatility 75 Index',
      );
      // And with nothing better to go on, the raw symbol rather than a guess.
      expect(symbolLabel('R_75'), 'R_75');
    });

    test('grouping is derived from the symbol, not the broker taxonomy', () {
      expect(groupOf('frxEURUSD'), InstrumentGroup.majors);
      expect(groupOf('frxUSDJPY'), InstrumentGroup.majors);
      expect(groupOf('frxEURGBP'), InstrumentGroup.crosses);
      expect(groupOf('frxGBPJPY'), InstrumentGroup.crosses);
      expect(groupOf('frxXAUUSD'), InstrumentGroup.metals);
      // A simulated instrument is not an index: no NFP moves Volatility 75, so
      // it must not be filed with the S&P.
      expect(
        groupOf('R_75', market: 'synthetic_index'),
        InstrumentGroup.synthetics,
      );
      expect(groupOf('US500', market: 'indices'), InstrumentGroup.indices);
      expect(
        groupOf('BTCUSD', market: 'cryptocurrency'),
        InstrumentGroup.crypto,
      );
    });

    test('gold is quoted to two places, not five', () {
      // The old rule was `JPY ? 3 : 5`, which drew gold as 3184.50000 and made
      // a two-cent move look like a rounding error.
      expect(digitsFor('frxXAUUSD'), 2);
      expect(digitsFor('frxUSDJPY'), 3);
      expect(digitsFor('frxEURUSD'), 5);
      // The broker's own figure wins where there is one.
      expect(
        digitsFor(
          'anything',
          info: const InstrumentInfo(
            symbol: 'anything',
            displayName: 'x',
            market: 'forex',
            digits: 4,
          ),
        ),
        4,
      );
    });
  });

  group('the offering', () {
    setUpAll(ForexDatabase.initialiseFactory);

    setUp(() async {
      ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
      await ForexDatabase.instance.close();
    });

    test('the replay broker offers a desk, not a sample', () async {
      final offered = await ReplayBroker().instruments();
      // The number matters less than the shape: majors, crosses and gold, so
      // the demo and the screenshots stop implying a five-pair product.
      expect(offered.length, greaterThanOrEqualTo(12));
      final groups = offered.map((i) => groupOf(i.symbol)).toSet();
      expect(groups, contains(InstrumentGroup.majors));
      expect(groups, contains(InstrumentGroup.crosses));
      expect(groups, contains(InstrumentGroup.metals));
      expect(offered.map((i) => i.symbol), contains('frxXAUUSD'));
    });

    test('everything saved comes back, watched or not', () async {
      final db = ForexDatabase.instance;
      final offered = await ReplayBroker().instruments();
      await db.saveInstruments(offered);
      for (final i in offered.take(4)) {
        await db.watch(i.symbol);
      }

      // This is the assertion that would have caught the bug: the table holds
      // the whole offering even though only four are watched, and both reads
      // are available to the screen.
      expect((await db.allInstruments()).length, offered.length);
      expect((await db.watchlist()).length, 4);
    });
  });

  group('where it opens', () {
    // The terminal used to open on whatever came first alphabetically, which
    // with a real offering meant AUD/JPY. This is about the opening pick only
    // -- everything the account offers is still in the list beside it.
    test('a desk opens on its benchmark, not on the alphabet', () async {
      final offered = await ReplayBroker().instruments();
      final bySymbol = [...offered]
        ..sort((a, b) => a.symbol.compareTo(b.symbol));
      expect(
        bySymbol.first.symbol,
        'frxAUDJPY',
        reason: 'the ordering that caused the bug',
      );
      expect(pickOpening(bySymbol, {}).symbol, 'frxEURUSD');
    });

    test('it opens on something watched where anything is', () async {
      final offered = await ReplayBroker().instruments();
      // EUR/USD is not being watched, so it must not be chosen: opening on an
      // instrument the desk deliberately removed would be ignoring the desk.
      expect(
        pickOpening(offered, {'frxGBPJPY', 'frxXAUUSD'}).symbol,
        anyOf('frxGBPJPY', 'frxXAUUSD'),
      );
      // GBP/USD is the second preference when EUR/USD is not watched.
      expect(
        pickOpening(offered, {'frxGBPUSD', 'frxXAUUSD'}).symbol,
        'frxGBPUSD',
      );
    });

    test('with no majors at all it still opens on something', () async {
      final only = [
        for (final i in await ReplayBroker().instruments())
          if (i.symbol == 'frxXAUUSD') i,
      ];
      expect(pickOpening(only, {}).symbol, 'frxXAUUSD');
    });
  });

  group('the panel', () {
    Future<void> show(
      WidgetTester tester,
      List<InstrumentInfo> instruments, {
      Set<String> watched = const {},
    }) async {
      // A tall surface, not a tall SizedBox: the box is clamped by the
      // incoming constraints, so on the default 800x600 test screen the list
      // only ever built its first dozen rows and the rest looked missing.
      await tester.binding.setSurfaceSize(const Size(400, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 260,
              height: 1400,
              child: WatchlistPanel(
                instruments: instruments,
                watched: watched,
                selected: instruments.isEmpty ? null : instruments.first.symbol,
                onPick: (_) {},
                onStar: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows every watched instrument, not the first five', (
      tester,
    ) async {
      final offered = await ReplayBroker().instruments();
      await show(
        tester,
        offered,
        watched: offered.map((i) => i.symbol).toSet(),
      );

      // Fourteen offered, fourteen watched, fourteen on screen. Under the old
      // screen this said five whatever it was given.
      for (final i in offered) {
        expect(
          find.text(symbolLabel(i.symbol)),
          findsOneWidget,
          reason: '${i.symbol} is watched and should be listed',
        );
      }
      expect(find.text('Majors'.toUpperCase()), findsOneWidget);
      expect(find.text('Metals'.toUpperCase()), findsOneWidget);
    });

    testWidgets('an unwatched instrument is hidden until it is searched for', (
      tester,
    ) async {
      final offered = await ReplayBroker().instruments();
      await show(tester, offered, watched: {'frxEURUSD'});

      expect(find.text('EUR/USD'), findsOneWidget);
      expect(find.text('XAU/USD'), findsNothing);

      await tester.enterText(find.byType(TextField), 'xau');
      await tester.pump();

      // Searching reaches the whole offering, which is the only way to add
      // something the account offers but the desk is not yet watching.
      expect(find.text('XAU/USD'), findsOneWidget);
      expect(find.text('EUR/USD'), findsNothing);
    });

    testWidgets('with no account it says so instead of showing nothing', (
      tester,
    ) async {
      await show(tester, const []);
      expect(find.text('No instruments'), findsOneWidget);
      expect(find.textContaining('Attach a broker account'), findsOneWidget);
    });
  });
}
